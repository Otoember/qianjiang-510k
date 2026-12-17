import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:io';

import 'package:flutter_webrtc/flutter_webrtc.dart' show createPeerConnection;

import '../edition.dart';
import '../mods/card_counter.dart';
import '../access/grant.dart';
import '../access/host_access.dart';
import '../players/computer.dart';
import '../players/turn_clock.dart';
import '../players/avatar.dart';
import '../players/seat_swap.dart';
import 'presets.dart';
import '../network/broker.dart';
import '../network/p2p.dart';
import '../network/signaling.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../network/server.dart';
import '../network/peer.dart';
import '../network/room.dart';
import '../network/wire.dart';

import 'package:shared_preferences/shared_preferences.dart';

import '../qianjiang_510k.dart';

enum Scene { hall, room, table, result }

class LocalSession extends ChangeNotifier {
  LocalSession({
    Random? random,
    this.store,
    this.access,
    this.issuer,
    this.counter,
  }) : _random = random ?? Random.secure() {
    access?.addListener(notifyListeners);
  }
  final CardCounterMod? counter;
  bool _counterOpen = false;
  bool get showCounter =>
      _counterOpen &&
      counter != null &&
      scene == Scene.table &&
      !covered &&
      !paused &&
      (solo || !botTurn);

  void toggleCounter() {
    if (counter == null || scene != Scene.table || covered || paused) return;
    _counterOpen = !_counterOpen;
    notifyListeners();
  }

  final HostAccess? access;
  final Issuer? issuer;
  bool get canHost => !memberOnly || access?.active == true;
  Future<void> _requireHost() async {
    if (memberOnly && await access?.refresh() != true) {
      throw const LanError('请先申请开房权限');
    }
  }

  final Random _random;
  final SharedPreferencesAsync? store;
  Scene scene = Scene.hall;
  String nick = '江上客';
  bool hasProfile = false;
  String? avatar;
  final avatars = <String, String>{};
  String face(String name) =>
      avatars[name] ?? (name == nick ? avatar : null) ?? '0';
  RuleConfig _homeRules = RuleConfig();
  SeatPreset _friends = SeatPreset(),
      _practice = SeatPreset(
        levels: [null, ...List.filled(3, Difficulty.normal)],
      );
  bool _training = false;
  bool get discoverable => _server?.discoverable ?? false;

  void _prepare(LanRoom room) {
    room.rules = _homeRules;
    room.allowJoin = _friends.allow;
    room.computers.assign(room.seats, _friends.levels, _friends.fast);
    room.ready.addAll(room.computers.levels.keys);
    room.avatars[room.host] = avatar ?? '0';
    room.refreshAvatars();
  }

  void _rememberSetup() {
    final current = SeatPreset.fromRoom(seats, host, computers, allowJoin);
    if (_training) {
      _practice = current;
    } else {
      _friends = current;
    }
    _homeRules = rules;
    unawaited(_save());
  }

  bool ascending = false, largeCards = false, storageError = false;
  final records = <Map<String, dynamic>>[];
  String? code;
  String host = '', actor = '';
  List<String?> seats = List.filled(4, null);
  final ready = <String>{};
  final computers = ComputerSeats();
  bool allowJoin = true;
  Timer? _botTimer;
  bool _background = false;
  bool get solo => !online && computers.levels.length == 3;
  bool get botTurn =>
      !online && scene == Scene.table && computers.contains(_match?.turn);
  SeatSwap? swapRequest;
  int _swapSerial = 0;
  String swapNote = '';
  bool get canSwap =>
      scene == Scene.room &&
      !locked &&
      rules.teamMode == TeamMode.selectedSeats &&
      swapRequest == null;
  void _clearSwap() {
    swapRequest = null;
    swapNote = '';
  }

  void _resetReady() {
    _clearSwap();
    ready
      ..clear()
      ..addAll(computers.levels.keys);
  }

  void manage(
    List<Difficulty?> levels, {
    required bool fast,
    required bool allow,
  }) {
    if (!canEdit || scene != Scene.room) return;
    if (online) {
      _peer!.send('admin', {
        'levels': [for (final d in levels) d?.name],
        'fast': fast,
        'allowJoin': allow,
      });
      return;
    }
    computers.assign(seats, levels, fast);
    allowJoin = allow;
    Avatar.update(avatars, seats);
    _rememberSetup();
    _resetReady();
    notifyListeners();
  }

  final _clock = TurnClock();
  bool _awaitingReveal = false;
  bool _autoPass = false;
  bool get autoPassing =>
      scene == Scene.table && _autoPass && myMove && !covered;
  bool get awaitingReveal => !online && _awaitingReveal;
  int get remainingMs =>
      (!online && covered && _autoPass
              ? _clock.remainingFor(Duration(seconds: rules.turnSeconds))
              : _clock.remaining)
          .inMilliseconds;

  void _newTurn() {
    _awaitingReveal = scene == Scene.table && !solo && !botTurn;
    _autoPass = scene == Scene.table && !botTurn && hasNoReply(view);
    _clock.reset(
      _autoPass ? autoPassDuration : Duration(seconds: rules.turnSeconds),
      onTimeout: () {
        if (_background || online || paused || scene != Scene.table) return;
        _applyLocal(timeoutMove(_match!.viewFor(turn)), timedOut: !_autoPass);
      },
    );
    _schedule();
  }

  void _schedule() {
    if (online) return;
    _botTimer?.cancel();
    if (scene != Scene.table || paused || _background || _awaitingReveal) {
      _clock.pause();
      return;
    }
    _clock.resume();
    if (!botTurn) return;
    final id = turn;
    final wait = computerWait(
      view,
      computers.delay,
      bonus: winFlash,
      lastPlay: lastPlay,
    );
    _botTimer = Timer(_clock.remainingFor(wait), () {
      if (_background || paused || !botTurn || turn != id) return;
      final decision = computers.decide(_match!);
      _applyLocal(decision);
    });
  }

  @override
  void dispose() {
    access?.removeListener(notifyListeners);
    access?.dispose();
    _clock.pause();
    _botTimer?.cancel();
    _peer?.close();
    unawaited(_server?.close());
    _p2pHost?.close();
    _p2pGuest?.close();
    super.dispose();
  }

  RuleConfig rules = RuleConfig();
  GameEngine? _match;
  LanServer? _server;
  LanPeer? _peer;
  P2pHost? _p2pHost;
  P2pDialer? _p2pGuest;
  bool get p2p => _p2pHost != null || _p2pGuest != null;
  final networkLog = <String>[];
  String get status => networkLog.lastOrNull ?? '';
  void _report(String message) {
    networkLog.add(message);
    if (networkLog.length > 16) networkLog.removeAt(0);
    if (scene != Scene.hall) notifyListeners();
  }

  Future<void> openP2p(
    String name, {
    String? invitation,
    required Progress progress,
  }) async {
    if (memberOnly && invitation == null) await _requireHost();
    if (code != null || online) throw const LanError('请先退出当前房间');
    LanRoom.validateName(name);
    networkLog.clear();
    void report(String text) {
      _report(text);
      progress(text);
    }

    try {
      if (invitation == null) {
        report('正在创建房间…');
        final server = _server = await LanServer.open(
          name,
          html: '',
          address: InternetAddress.loopbackIPv4,
          prepare: _prepare,
          checkAccess: access?.refresh,
        );
        final r = await Rendezvous.host(server.code);
        final h = _p2pHost = P2pHost(
          r,
          publicBroker,
          createPeerConnection,
          server.accept,
          report,
        );
        await h.start();
        await joinLan(
          '127.0.0.1',
          server.port,
          server.code,
          name,
          hostKey: server.hostKey,
        );
      } else {
        final r = await Rendezvous.guest(invitation);
        _p2pGuest = P2pDialer(
          invitation,
          publicBroker,
          createPeerConnection,
          report,
        );
        await joinLan('', 0, r.code, name);
      }
    } catch (e) {
      _report(e.toString());
      leaveLan();
      rethrow;
    }
  }

  int get port => _peer!.port;
  String address = '';
  String get inviteUrl =>
      _p2pHost?.room.invitation ?? 'http://$address:${_peer!.port}/#$code';
  String connectionError = '';
  final offline = <String>{};
  GameView? _remote;
  List<ScoreEntry> _entries = const [];
  String? _recorded;
  bool get online => _peer != null;
  bool get isHost => actor == host && (!memberOnly || _server != null);
  bool get locked => online ? _remote != null : _match != null;
  bool get myMove => !online
      ? !botTurn && !paused
      : (_remote?.turn == actor &&
            _remote?.phase == Phase.playing &&
            connectionError.isEmpty);
  bool get paused => online
      ? connectionError.isNotEmpty || _remote?.phase == Phase.paused
      : _match?.phase == Phase.paused;
  bool get waitingForNetwork =>
      online && (connectionError.isNotEmpty || offline.isNotEmpty);
  bool get canPause =>
      scene == Scene.table &&
      computers.levels.isNotEmpty &&
      (!online || isHost) &&
      !waitingForNetwork;

  Surrender? get surrenderOption {
    if (!desktopTable || scene != Scene.table || paused || waitingForNetwork) {
      return null;
    }
    // On a shared device only the revealed human seat can vote.
    if (!online && !solo && (covered || botTurn)) return null;
    return view.surrenderOption;
  }

  void surrender(Surrender action, {bool decline = false}) {
    final current = surrenderOption;
    if (current != action &&
        !(current == Surrender.accept && action == Surrender.vote)) {
      return;
    }
    if (online) {
      _peer!.send('surrender', {'action': action.name, 'decline': decline});
      return;
    }
    _match!.surrender(view.player, action, decline: decline);
    if (finished) {
      winFlash = false;
      notice = '投降结算';
      scene = Scene.result;
      actor = host;
      _remember(view);
      _newTurn();
    }
    notifyListeners();
  }

  void setPaused(bool value) {
    if (!canPause || paused == value) return;
    if (online) {
      _peer!.send(value ? 'pause' : 'resume');
      return;
    }
    _match!.setPaused(host, value);
    _schedule();
    notifyListeners();
  }

  Future<void> hostLan(String ip, String name) async {
    if (memberOnly) await _requireHost();
    if (code != null) throw const LanError('请先退出当前房间');
    final html = await rootBundle.loadString('assets/guest.html');
    final art = await rootBundle.load('assets/images/lake.png');
    final server = await LanServer.open(
      name,
      html: html.replaceAll('@VERSION@', Wire.version),
      art: art.buffer.asUint8List(art.offsetInBytes, art.lengthInBytes),
      prepare: _prepare,
      checkAccess: access?.refresh,
      avatars: await Future.wait([
        for (var i = 0; i < Avatar.names.length; i++)
          rootBundle
              .load('assets/avatars/$i.png')
              .then(
                (data) => data.buffer.asUint8List(
                  data.offsetInBytes,
                  data.lengthInBytes,
                ),
              ),
      ]),
    );
    _server = server;
    try {
      await joinLan(
        ip,
        server.port,
        server.code,
        name,
        hostKey: server.hostKey,
      );
    } catch (_) {
      await server.close();
      _server = null;
      rethrow;
    }
  }

  Future<void> joinLan(
    String ip,
    int port,
    String number,
    String name, {
    String? hostKey,
  }) async {
    if (code != null) throw const LanError('请先退出当前房间');
    if (memberOnly && hostKey != null) {
      if (_server == null ||
          hostKey != _server!.hostKey ||
          port != _server!.port) {
        throw const LanError('请从创建房间入口开房');
      }
      await _requireHost();
    }
    address = ip;
    final peer = LanPeer(
      address: hostKey == null ? ip : '127.0.0.1',
      port: port,
      code: number,
      name: name,
      token: hostKey,
      avatar: avatar,
      dial: _p2pGuest?.dial,
      onStatus: (msg) {
        if (_peer == null) return;
        if (!_peer!.connected || msg.contains('解散')) {
          connectionError = msg;
        } else {
          notice = msg;
        }
        notifyListeners();
      },
      onState: (m) {
        code = number;
        _receive(m);
      },
    );
    _peer = peer;
    try {
      await peer.connect();
    } catch (_) {
      peer.close();
      _peer = null;
      code = null;
      rethrow;
    }
  }

  void _receive(Json m) {
    final r = Wire.rules(m['config']);
    final state = m['view'] == null ? null : Wire.view(m, r);
    final previous = scene;
    final oldConfig = rules, oldFast = computers.fast, oldAllow = allowJoin;
    final oldBots = computers.json;
    if (m['avatars'] != null) {
      final incoming = m['avatars'] as Json;
      final checked = <String, String>{
        for (final id in List<String?>.from(m['seats']).whereType<String>())
          if (incoming[id] != null) id: Avatar.checked(incoming[id])!,
      };
      avatars
        ..clear()
        ..addAll(checked);
    } else if (previous == Scene.hall) {
      avatars.clear();
    }
    actor = m['you'];
    host = m['host'];
    rules = r;
    seats = List<String?>.from(m['seats']);
    Avatar.update(avatars, seats);
    computers.sync(m['bots'] ?? <String, dynamic>{}, m['fast'] ?? false);
    allowJoin = m['allowJoin'] ?? true;
    ready
      ..clear()
      ..addAll(List<String>.from(m['ready']));
    offline
      ..clear()
      ..addAll(List<String>.from(m['offline']));
    scene = Scene.values.byName(m['stage']);
    swapRequest = m['swap'] == null ? null : SeatSwap.read(m['swap']);
    swapNote = m['swapNote'] ?? '';
    notice = m['notice'];
    winFlash = m['flash'];
    lastPlay = m['last'] == null ? null : Wire.readPlay(m['last']);
    _remote = state;
    counter?.observe(m['match'] ?? 0, state, lastPlay);
    _autoPass = m['autoPass'] == true;
    _clock.reset(Duration(milliseconds: m['turnMs'] ?? 0));
    if (scene == Scene.table && state?.phase == Phase.playing) _clock.resume();
    _entries = [for (final e in m['ledger'] ?? []) Wire.readEntry(e)];
    connectionError = '';
    if (previous == Scene.hall) {
      _training = false;
      if (nick != actor || !hasProfile) {
        hasProfile = true;
        nick = actor;
        unawaited(_save());
      }
    } else if (isHost &&
        scene == Scene.room &&
        !locked &&
        previous == Scene.room &&
        (!mapEquals(oldBots, computers.json) ||
            oldAllow != allowJoin ||
            oldFast != computers.fast ||
            jsonEncode(Wire.config(oldConfig)) != jsonEncode(Wire.config(r)))) {
      _rememberSetup();
    }
    if (previous != Scene.table && scene == Scene.table) covered = false;
    if (scene == Scene.result && state != null) {
      final key = '${m['match']}/${state.game}';
      if (key != _recorded) {
        _recorded = key;
        _remember(state);
      } else if (state.matchOutcome != null) {
        _markMatchOver();
      }
    }
    notifyListeners();
  }

  void background(bool value) {
    _background = value;
    if (!value) unawaited(access?.refresh());
    _peer?.background(value);
    _schedule();
  }

  void clearSeat(String name) {
    if (isHost) _peer?.send('remove', {'name': name});
  }

  void leaveLan() {
    _clearSwap();
    _clock.pause();
    if (!isHost && !locked) _peer?.send('leave');
    _peer?.close();
    _peer = null;
    unawaited(_server?.close());
    _p2pHost?.close();
    _p2pHost = null;
    _p2pGuest?.close();
    _p2pGuest = null;
    _server = null;
    _remote = null;
    counter?.reset();
    _recorded = null;
    _entries = const [];
    offline.clear();
    computers.clear();
    allowJoin = true;
    connectionError = '';
    code = null;
    scene = Scene.hall;
    seats = List.filled(4, null);
    ready.clear();
    rules = _homeRules;
    avatars.clear();
    covered = true;
    notifyListeners();
  }

  bool get canEdit => isHost && !locked;
  bool get canStart =>
      isHost &&
      canHost &&
      ready.length == 4 &&
      offline.isEmpty &&
      connectionError.isEmpty;
  bool get manual => rules.targetGames == null;
  bool get finished => (online ? _remote?.phase : _match?.phase) == Phase.ended;
  String get mode => switch (rules.targetGames) {
    1 => '单局',
    null => '手动结束',
    final n => '$n 局累计',
  };
  String get direction =>
      rules.direction == Direction.clockwise ? '顺时针' : '逆时针';
  bool covered = true;
  String notice = '';
  bool winFlash = false;
  TablePlay? lastPlay;
  GameView get view =>
      _remote ?? _match!.viewFor(botTurn ? host : (_match!.turn ?? host));
  List<ScoreEntry> get ledger => online ? _entries : _match!.ledger;
  String get turn => online ? _remote!.turn! : _match!.turn!;
  int get gameNumber => _remote?.game ?? _match?.history.length ?? 0;

  Future<void> load() async {
    try {
      final raw = await store?.getString('local.v1');
      if (raw == null) return;
      final data = jsonDecode(raw) as Map<String, dynamic>;
      nick = data['nick'];
      hasProfile = true;
      ascending = data['ascending'];
      largeCards = data['large'];
      records.addAll((data['games'] as List).cast<Map<String, dynamic>>());
      avatar = Avatar.checked(data['avatar']);
      if (data['rules'] != null) rules = _homeRules = Wire.rules(data['rules']);
      if (data['friends'] != null) _friends = SeatPreset.read(data['friends']);
      if (data['practice'] != null) {
        _practice = SeatPreset.read(data['practice']);
      }
    } catch (_) {
      storageError = true;
    }
  }

  Future<void> _save() async {
    try {
      await store?.setString(
        'local.v1',
        jsonEncode({
          'nick': nick,
          'avatar': avatar,
          'rules': Wire.config(_homeRules),
          'friends': _friends.toJson(),
          'practice': _practice.toJson(),
          'ascending': ascending,
          'large': largeCards,
          'games': records,
        }),
      );
    } catch (_) {
      storageError = true;
      notifyListeners();
    }
  }

  void settings(String name, bool asc, bool large, {String? portrait}) {
    if (portrait != null) {
      avatar = Avatar.checked(portrait);
      if (!online && code != null) avatars[host] = avatar!;
    }
    hasProfile = true;
    nick = name;
    ascending = asc;
    largeCards = large;
    unawaited(_save());
    notifyListeners();
  }

  void create({bool practice = false}) {
    if (memberOnly) return;
    if (code == null) {
      _training = practice;
      rules = _homeRules;
      code = (100000 + Random.secure().nextInt(900000)).toString();
      host = actor = nick;
      seats = [host, null, null, null];
      final preset = practice ? _practice : _friends;
      allowJoin = preset.allow;
      final levels = practice
          ? [
              null,
              for (final level in preset.levels.skip(1))
                level ?? Difficulty.normal,
            ]
          : preset.levels;
      computers.assign(seats, levels, preset.fast);
      avatars
        ..clear()
        ..[host] = avatar ?? '0';
      Avatar.update(avatars, seats);
      _resetReady();
    }
    scene = Scene.room;
    notifyListeners();
  }

  void lobby({bool dissolve = false}) {
    if (online) {
      if (dissolve) leaveLan();
      return;
    }
    _clearSwap();
    // A practice room has no other players to keep seated before a match.
    if (dissolve || (solo && !locked)) {
      _clock.reset(Duration.zero);
      _botTimer?.cancel();
      _awaitingReveal = false;
      lastPlay = null;
      computers.clear();
      allowJoin = true;
      _match = null;
      avatars.clear();
      code = null;
      seats = List.filled(4, null);
      ready.clear();
      covered = true;
    }
    scene = Scene.hall;
    notifyListeners();
  }

  void join(int seat, String name, {String? portrait}) {
    if (memberOnly) return;
    if (online ||
        locked ||
        !allowJoin ||
        seats[seat] != null ||
        name.trim().isEmpty ||
        seats.contains(name)) {
      return;
    }
    seats[seat] = name;
    avatars[name] =
        Avatar.checked(portrait) ?? Avatar.available(avatars.values, seat);
    actor = name;
    scene = Scene.room;
    notifyListeners();
  }

  void remove(String id) {
    if (locked || id == host || computers.contains(id) || !seats.contains(id)) {
      return;
    }
    if (online) {
      if (isHost) clearSeat(id);
      return;
    }
    _clearSwap();
    seats[seats.indexOf(id)] = null;
    avatars.remove(id);
    ready.remove(id);
    actor = host;
    notifyListeners();
  }

  void switchTo(String id) {
    if (online) return;
    if (!seats.contains(id) || computers.contains(id)) return;
    actor = id;
    notifyListeners();
  }

  void swap(int index) {
    if (!canSwap || index < 0 || index >= seats.length) return;
    final target = seats[index];
    if (target == actor || offline.contains(target)) return;
    if (online) {
      _peer!.send('seat', {'seat': index, 'target': target});
      return;
    }
    if (target != null && !computers.contains(target)) {
      swapRequest = SeatSwap(actor, target, ++_swapSerial);
      swapNote = '';
      actor = target;
    } else {
      _exchange(actor, index);
    }
    notifyListeners();
  }

  void replySeat(int id, bool accept) {
    final r = swapRequest;
    if (r == null ||
        r.id != id ||
        !r.involves(actor) ||
        (accept && actor != r.to) ||
        locked) {
      return;
    }
    if (online) {
      _peer!.send('replySeat', {'id': id, 'accept': accept});
      return;
    }
    if (accept) {
      _exchange(r.from, seats.indexOf(r.to));
    } else {
      swapNote = actor == r.from ? '换座申请已撤回' : '$actor 拒绝了换座';
      swapRequest = null;
    }
    actor = r.from;
    notifyListeners();
  }

  void _exchange(String name, int index) {
    moveSeat(seats, name, index);
    _resetReady();
    swapNote = '换座成功，请重新准备';
  }

  String swapPreview(int dest) {
    final opposite = seats[(dest + 2) % 4];
    final partner = opposite == actor ? seats[dest] : opposite;
    return partner == null ? '换座后等待队友入座' : '换座后与 $partner 组队';
  }

  void configure(RuleConfig config) {
    if (!canEdit) return;
    if (online) {
      _peer!.send('config', {'config': Wire.config(config)});
      return;
    }
    rules = config;
    _homeRules = config;
    unawaited(_save());
    _resetReady();
    notifyListeners();
  }

  void toggleReady() {
    if (online) {
      _peer!.send('ready', {'value': !ready.contains(actor)});
      return;
    }
    if (!ready.remove(actor)) ready.add(actor);
    if (ready.length == 4) actor = host;
    notifyListeners();
  }

  void start() {
    if (!canStart) return;
    if (online) {
      _peer!.send('start');
      return;
    }
    _clearSwap();
    _match ??= GameEngine(
      host: host,
      players: seats.cast<String>(),
      rules: rules,
      random: _random,
      recordMoves: desktopTable,
      computers: computers.levels.keys,
    );
    seats = List<String?>.of(_match!.seats);
    for (final p in ready) {
      _match!.setReady(p);
    }
    _match!.start(host);
    lastPlay = null;
    ready.clear();
    notice = '第 ${view.game} 局开局 · ${view.turn} 先出';
    winFlash = false;
    covered = !solo;
    scene = Scene.table;
    _newTurn();
    notifyListeners();
  }

  void cover([bool value = true]) {
    if (scene != Scene.table || covered == value) return;
    covered = value;
    if (!value && awaitingReveal) {
      _awaitingReveal = false;
      _schedule();
    }
    notifyListeners();
  }

  void act(List<int>? ids) {
    if (paused || covered || scene != Scene.table || botTurn) return;
    if (online) {
      if (myMove) _peer!.send(ids == null ? 'pass' : 'play', {'ids': ids});
      return;
    }
    _applyLocal(ids);
  }

  void _applyLocal(List<int>? ids, {bool timedOut = false}) {
    final before = view;
    final id = turn;
    final team = Team.values[before.seats.indexOf(id) % 2];
    final notes = <String>[];
    if (ids == null) {
      _match!.pass(id, timedOut: timedOut);
      notes.add('$id 过牌');
      if (view.freeLead) notes.add('$turn 获得牌权');
    } else {
      lastPlay = _match!.play(id, ids, timedOut: timedOut);
      notes.add('$id 出了 ${ids.length} 张');
    }
    final after = view;
    winFlash = false;
    for (final side in Team.values) {
      final old = before.scores[side]!, now = after.scores[side]!;
      final bonus = now.bombBonus - old.bombBonus,
          grab = now.capturedScore - old.capturedScore;
      if (bonus > 0) {
        notes.add('${side.label}喜钱 +$bonus');
        winFlash = true;
      }
      if (now.leftoverScore > old.leftoverScore) {
        notes.add('${side.label}余牌 +${now.leftoverScore}');
      }
      if (grab > 0) notes.add('${side.label}抓分 +$grab');
    }
    if (after.finishOrder.contains(id)) {
      notes[0] = '$id 第 ${after.finishOrder.length} 名走完';
      if (after.turn != null) notes.add('${team.label}接风');
    } else if (after.callFor(id) != null && ids != null) {
      notes.add(after.callFor(id) == HandCall.single ? '报单' : '报双');
    }
    if (timedOut) notes.insert(0, '超时');
    notice = notes.join('  ·  ');
    if (!solo) covered = true;
    if (after.turn == null) {
      scene = Scene.result;
      actor = host;
      _remember(after);
    }
    _newTurn();
    notifyListeners();
  }

  void _remember(GameView after) {
    final now = DateTime.now();
    records.insert(0, {
      'time':
          '${now.year}年${now.month}月${now.day}日  ${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}',
      'code': code,
      'game': after.game,
      'seats': after.seats,
      'order': after.finishOrder,
      if (after.moves.isNotEmpty) 'moves': Wire.moves(after.moves),
      if (after.surrendered != null) 'surrendered': after.surrendered!.index,
      'mode': online ? (p2p ? '远程联机' : '同一 Wi-Fi') : (solo ? '单人练习' : '共用设备'),
      'target': after.rules.targetGames,
      'rules': Wire.config(after.rules),
      'ended': after.matchOutcome != null,
      if (online || solo) 'me': online ? actor : host,
      'bots': computers.levels.keys.toList(),
      // Only preset IDs can enter history, never photos or hand contents.
      'icons': [for (final id in after.seats) int.tryParse(face(id))],
      'parts': [
        for (final t in Team.values)
          [
            after.scores[t]!.capturedScore,
            after.scores[t]!.bombBonus,
            after.scores[t]!.finishBonus,
            if (after.rules.countLeftovers) after.scores[t]!.leftoverScore,
          ],
      ],
      'credits': [
        for (final e in ledger)
          if (e.game == after.game &&
              e.source != ScoreSource.pending &&
              e.points > 0)
            {
              'round': e.trick,
              'seat': after.seats.indexOf(e.player),
              'kind': e.source.name,
              if (e.bomb != null) 'bomb': e.bomb!.name,
              'points': e.points,
            },
      ],
      'scores': [for (final t in Team.values) after.scores[t]!.totalScore],
      'totals': [for (final t in Team.values) after.cumulativeScores[t]],
    });
    if (records.length > 100) records.removeLast();
    unawaited(_save());
  }

  void _markMatchOver() {
    if (records.isEmpty) return;
    final latest = records.first;
    if (latest['ended'] == false &&
        latest['code'] == code &&
        latest['game'] == gameNumber) {
      latest['ended'] = true;
      unawaited(_save());
    }
  }

  void endMatch() {
    if (!isHost || !manual || finished) return;
    if (online) {
      _peer!.send('finish');
      return;
    }
    _match!.endMatch(host);
    _markMatchOver();
    scene = Scene.result;
    notifyListeners();
  }

  void returnRoom() {
    if (!canHost) return;
    if (online) {
      if (isHost) _peer!.send('next');
      return;
    }
    if (finished) _match = null;
    actor = host;
    _resetReady();
    scene = Scene.room;
    notifyListeners();
  }
}

extension TeamLabel on Team {
  String get label => this == Team.a ? '甲队' : '乙队';
}
