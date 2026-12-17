import 'dart:math';

import '../edition.dart';
import '../qianjiang_510k.dart';
import 'wire.dart';
import '../players/computer.dart';
import '../players/turn_clock.dart';
import '../players/avatar.dart';
import '../players/seat_swap.dart';

class LanError implements Exception {
  const LanError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The only writer of match state. Player identity is supplied by the transport.
class LanRoom {
  LanRoom(this.host, {Random? random})
    : _rng = random ?? Random.secure(),
      seats = [host, null, null, null] {
    validateName(host);
    avatars[host] = '0';
  }
  final String host;
  Future<bool> Function()? checkAccess;
  final avatars = <String, String>{};
  int rosterRevision = 0;
  void refreshAvatars() {
    Avatar.update(avatars, seats);
    rosterRevision++;
  }

  final computers = ComputerSeats();
  bool allowJoin = true;
  final Random _rng;
  List<String?> seats;
  final ready = <String>{}, offline = <String>{};
  RuleConfig rules = RuleConfig();
  GameEngine? _game;
  int revision = 0, epoch = 0, match = 0;
  String stage = 'room', notice = '';
  bool flash = false;
  TablePlay? last;
  SeatSwap? swapRequest;
  String swapNote = '';

  void clearSwap([String message = '']) {
    swapRequest = null;
    swapNote = message;
  }

  bool get locked => _game != null;

  static void validateName(String name) {
    if (name.trim() != name ||
        name.isEmpty ||
        name.runes.length > 12 ||
        RegExp(r'[\x00-\x1f\x7f]').hasMatch(name)) {
      throw const LanError('昵称无效');
    }
  }

  void join(String name, {String? avatar}) {
    final chosen = Avatar.checked(avatar);
    validateName(name);
    if (locked) throw const LanError('比赛进行中，需使用原设备重连');
    if (!allowJoin) throw const LanError('管理员已关闭新玩家加入');
    if (seats.contains(name)) throw const LanError('昵称已占用，请换一个昵称');
    final i = seats.indexOf(null);
    if (i < 0) throw const LanError('房间已满');
    seats[i] = name;
    if (chosen != null) avatars[name] = chosen;
    refreshAvatars();
    revision++;
  }

  void disconnected(String name) {
    if (!seats.contains(name) || !offline.add(name)) return;
    if (swapRequest?.involves(name) == true) clearSwap('玩家已离线，换座申请已取消');
    ready.remove(name);
    if (_game != null && _game!.phase != Phase.ended) _game!.disconnect(name);
    revision++;
  }

  void synced(String name) {
    if (!offline.remove(name)) return;
    _game?.confirmResynced(name);
    revision++;
  }

  void remove(String name) {
    if (locked ||
        name == host ||
        computers.contains(name) ||
        !seats.contains(name)) {
      throw const LanError('不能移除该座位');
    }
    if (swapRequest?.involves(name) == true) clearSwap('玩家已离座，换座申请已取消');
    seats[seats.indexOf(name)] = null;
    refreshAvatars();
    offline.remove(name);
    ready.remove(name);
    revision++;
  }

  void _resetReady() {
    clearSwap();
    ready.clear();
    if (stage == 'room') ready.addAll(computers.levels.keys);
    epoch++;
  }

  // Disconnects and resyncs change revision but must not grant another turn.
  int turnNumber = 0;
  bool get playing =>
      stage == 'table' && offline.isEmpty && _game?.phase == Phase.playing;
  bool get computerTurn => playing && computers.contains(_game?.turn);

  String? get autoPassPlayer {
    if (!playing || computerTurn) return null;
    final id = _game!.turn!;
    return hasNoReply(_game!.viewFor(id)) ? id : null;
  }

  Duration get computerWaitTime => computerWait(
    _game!.viewFor(_game!.turn!),
    computers.delay,
    bonus: flash,
    lastPlay: last,
  );

  bool actTimeout(int expectedTurn) {
    if (!playing || turnNumber != expectedTurn) return false;
    final id = _game!.turn!;
    final autoPass = autoPassPlayer == id;
    _move(id, timeoutMove(_game!.viewFor(id)), timedOut: !autoPass);
    if (!autoPass) notice = '超时 · $notice';
    revision++;
    return true;
  }

  bool actComputer(int expected) {
    if (revision != expected || !computerTurn) return false;
    final id = _game!.turn!;
    final ids = computers.decide(_game!);
    _move(id, ids);
    revision++;
    return true;
  }

  void command(String player, Json cmd) {
    if (!seats.contains(player) ||
        computers.contains(player) ||
        offline.contains(player)) {
      throw const LanError('玩家尚未连接');
    }
    final op = cmd['op'];
    if (const [
          'admin',
          'config',
          'start',
          'pause',
          'resume',
          'next',
          'finish',
          'remove',
        ].contains(op) &&
        player != host) {
      throw const LanError('仅房主可操作');
    }
    if (cmd['epoch'] != epoch) throw const LanError('房间设置已更新，请重试');
    switch (op) {
      case 'admin':
        if (locked || stage != 'room' || cmd['revision'] != revision) {
          throw const LanError('座位已更新或比赛已锁定');
        }
        final choices = [
          for (final x in cmd['levels'] as List)
            x == null ? null : Difficulty.values.byName(x),
        ];
        final allow = cmd['allowJoin'] as bool;
        computers.assign(seats, choices, cmd['fast'] as bool);
        allowJoin = allow;
        refreshAvatars();
        _resetReady();
      case 'ready':
        if (stage != 'room') throw const LanError('当前不能准备');
        if (cmd['value'] as bool) {
          ready.add(player);
        } else {
          ready.remove(player);
        }
      case 'seat':
        if (locked ||
            stage != 'room' ||
            rules.teamMode == TeamMode.random ||
            swapRequest != null) {
          throw const LanError('当前不能换座');
        }
        final dest = cmd['seat'] as int;
        if (dest < 0 ||
            dest >= 4 ||
            seats[dest] != cmd['target'] ||
            seats[dest] == player ||
            offline.contains(seats[dest])) {
          throw const LanError('座位已变化，请重新选择');
        }
        final target = seats[dest];
        if (target == null || computers.contains(target)) {
          _exchange(player, dest);
        } else {
          swapRequest = SeatSwap(player, target, revision + 1);
          swapNote = '';
        }
      case 'replySeat':
        final request = swapRequest;
        if (request == null ||
            request.id != cmd['id'] ||
            locked ||
            !request.involves(player) ||
            (player == request.from && cmd['accept'] != false)) {
          throw const LanError('换座申请已失效');
        }
        if (cmd['accept'] as bool) {
          _exchange(request.from, seats.indexOf(request.to));
        } else {
          clearSwap(player == request.from ? '换座申请已撤回' : '$player 拒绝了换座');
        }
      case 'config':
        if (locked) throw const LanError('比赛中已锁定');
        rules = Wire.rules(cmd['config']);
        _resetReady();
      case 'start':
        if (stage != 'room' || ready.length != 4 || offline.isNotEmpty) {
          throw const LanError('请等待四位玩家在线并准备');
        }
        if (_game == null) {
          _game = GameEngine(
            host: host,
            players: seats.cast<String>(),
            rules: rules,
            random: _rng,
            recordMoves: desktopTable,
            computers: computers.levels.keys,
          );
          match++;
        }
        final g = _game!;
        for (final id in ready) {
          g.setReady(id);
        }
        g.start(host);
        seats = List.of(g.seats);
        stage = 'table';
        turnNumber++;
        _resetReady();
        last = null;
        flash = false;
        notice = '${g.turn} 先出';
      case 'surrender':
        // The epoch binds votes to this deal. Unlike a play, two votes can
        // legitimately arrive against the same revision, from distinct peers.
        if (!desktopTable || !playing) throw const LanError('当前不能投降');
        final action = Surrender.values.byName(cmd['action']);
        _game!.surrender(player, action, decline: cmd['decline'] == true);
        if (_game!.phase == Phase.ended) {
          stage = 'result';
          notice = '投降结算';
          flash = false;
          _resetReady();
        }
      case 'pause':
      case 'resume':
        if (computers.levels.isEmpty ||
            stage != 'table' ||
            offline.isNotEmpty ||
            _game!.phase != (op == 'pause' ? Phase.playing : Phase.paused)) {
          throw const LanError('当前不能暂停或继续');
        }
        if (cmd['revision'] != revision) throw const LanError('牌桌已变化，请重试');
        _game!.setPaused(player, op == 'pause');
      case 'play':
      case 'pass':
        if (!playing) throw const LanError('当前不能操作');
        if (cmd['revision'] != revision) throw const LanError('牌桌已变化，请重新选择');
        _move(player, op == 'play' ? List<int>.from(cmd['ids']) : null);
      case 'next':
        if (stage != 'result') throw const LanError('本局未结束');
        if (_game!.phase == Phase.ended) _game = null;
        stage = 'room';
        _resetReady();
        last = null;
        notice = '';
      case 'finish':
        if (offline.isNotEmpty || _game?.phase != Phase.betweenGames) {
          throw const LanError('当前不能结算');
        }
        _game!.endMatch(player);
        stage = 'result';
        _resetReady();
      default:
        throw const LanError('不支持的指令');
    }
    revision++;
  }

  void _exchange(String player, int dest) {
    moveSeat(seats, player, dest);
    _resetReady();
    swapNote = '换座成功，请重新准备';
  }

  void _move(String id, List<int>? ids, {bool timedOut = false}) {
    final g = _game!;
    final before = g.viewFor(id);
    if (ids == null) {
      g.pass(id, timedOut: timedOut);
    } else {
      last = g.play(id, ids, timedOut: timedOut);
    }
    turnNumber++;
    final after = g.viewFor(id);
    final events = [ids == null ? '$id 过牌' : '$id 出了 ${ids.length} 张'];
    flash = false;
    for (final team in Team.values) {
      final a = before.scores[team]!, b = after.scores[team]!;
      final label = team == Team.a ? '甲队' : '乙队';
      if (b.bombBonus > a.bombBonus) {
        events.add('$label 喜钱 +${b.bombBonus - a.bombBonus}');
        flash = true;
      }
      if (b.leftoverScore > a.leftoverScore) {
        events.add('$label 余牌 +${b.leftoverScore}');
      }
      if (b.capturedScore > a.capturedScore) {
        events.add('$label 抓分 +${b.capturedScore - a.capturedScore}');
      }
    }
    if (after.finishOrder.contains(id)) {
      events[0] = '$id 第 ${after.finishOrder.length} 名走完';
      if (after.turn != null) events.add('${after.turn} 接风');
    } else if (ids != null && after.callFor(id) != null) {
      events.add(after.callFor(id) == HandCall.single ? '报单' : '报双');
    }
    notice = events.join(' · ');
    if (g.turn == null) {
      stage = 'result';
      _resetReady();
    }
  }

  Json snapshot(String id) {
    final g = _game;
    final v = g?.viewFor(id);
    return {
      'type': 'state',
      'version': Wire.version,
      'revision': revision,
      'epoch': epoch,
      'match': match,
      'stage': stage,
      'you': id,
      'host': host,
      'seats': seats,
      'ready': ready.toList(),
      'offline': offline.toList(),
      'config': Wire.config(rules),
      if (swapRequest != null) 'swap': swapRequest!.toJson(),
      'swapNote': swapNote,
      'bots': computers.json,
      'fast': computers.fast,
      'allowJoin': allowJoin,
      'notice': notice,
      'flash': flash,
      'last': last == null ? null : Wire.play(last!),
      if (v != null) ...{
        'view': Wire.game(v, showResult: stage == 'result'),
        'ledger': g!.ledger.map(Wire.entry).toList(),
        if (stage == 'table' && v.turn == id && v.phase == Phase.playing)
          'hints': [
            for (final hand in suggestions(v))
              [for (final card in hand) card.id],
          ],
      },
    };
  }
}
