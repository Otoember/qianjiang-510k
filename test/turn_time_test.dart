import 'dart:async';
import 'dart:convert';
import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:qianjiang_510k/local/session.dart';
import 'package:qianjiang_510k/network/hub.dart';
import 'package:qianjiang_510k/network/pipe.dart';
import 'package:qianjiang_510k/network/room.dart';
import 'package:qianjiang_510k/network/wire.dart';
import 'package:qianjiang_510k/qianjiang_510k.dart';
import 'package:qianjiang_510k/players/computer.dart';
import 'package:qianjiang_510k/players/turn_clock.dart';
import 'package:qianjiang_510k/ui/kit.dart' show Command;

import 'deal_fixture.dart';
import 'ui_test.dart' show fill, mount;

class _TestPipe implements GamePipe {
  _TestPipe(GameHub hub, {String? guest}) {
    hub.accept(this, local: guest == null);
    send({
      'op': 'join',
      'name': guest ?? hub.room.host,
      'version': Wire.version,
      if (guest == null) 'token': hub.hostKey,
      'code': hub.code,
    });
  }
  final incoming = StreamController<String>(sync: true);
  late Json state;
  void send(Json data) => incoming.add(jsonEncode(data));
  @override
  bool get open => !incoming.isClosed;
  @override
  int? get closeCode => null;
  @override
  Stream<String> get messages => incoming.stream;
  @override
  void add(String data) {
    final m = jsonDecode(data) as Json;
    if (m['type'] == 'state') state = m;
  }

  @override
  Future<void> close([int? code, String? reason]) async {
    await incoming.close();
  }
}

void main() {
  testWidgets('小屏练习暂停保留选牌、余时，切后台不自动继续', (t) async {
    final s = LocalSession(random: ArrangedRandom(['3', '', '', '']));
    s.create(practice: true);
    s.toggleReady();
    s.start();
    await mount(t, s, const Size(568, 320));
    await t.tap(find.text('提示'));
    await t.pump(const Duration(seconds: 2));
    final clear = find.widgetWithText(Command, '清除');
    expect(t.widget<Command>(clear).onTap, isNotNull);
    await t.tap(find.byTooltip('暂停游戏'));
    await t.pump();
    expect(find.text('对局已暂停'), findsOneWidget);
    expect(find.text('出牌').hitTestable(), findsNothing);
    final left = s.remainingMs;
    expect(left, lessThan(30000));
    s.act([s.view.ownHand.first.id]);
    s.background(true);
    s.background(false);
    await t.pump(const Duration(minutes: 2));
    expect(s.view.phase, Phase.paused);
    expect(s.remainingMs, left);
    expect(s.view.ownHand, hasLength(27));
    expect(s.lastPlay, isNull);
    await t.tap(find.text('继续游戏'));
    await t.pump();
    expect(s.view.phase, Phase.playing);
    expect(t.widget<Command>(clear).onTap, isNotNull);
    await t.pump(Duration(milliseconds: left - 1));
    expect(s.lastPlay, isNull);
    await t.pump(const Duration(milliseconds: 1));
    expect(s.lastPlay!.player, s.host);
    s.lobby(dissolve: true);
    await t.pump();
  });

  testWidgets('AI 思考中反复暂停只用剩余等待，退出再开局清除暂停', (t) async {
    final s = LocalSession(
      random: ArrangedRandom(['', '3', '', ''], starter: 1),
    );
    s.create(practice: true);
    s.toggleReady();
    s.start();
    final ai = s.turn;
    expect(s.botTurn, isTrue);
    for (var i = 0; i < 2; i++) {
      await t.pump(const Duration(milliseconds: 400));
      s.setPaused(true);
      await t.pump(const Duration(minutes: 1));
      expect(s.turn, ai);
      expect(s.lastPlay, isNull);
      s.setPaused(false);
    }
    await t.pump(s.computers.delay - const Duration(milliseconds: 801));
    expect(s.lastPlay, isNull);
    await t.pump(const Duration(milliseconds: 1));
    expect(s.lastPlay!.player, ai);
    s.setPaused(true);
    s.lobby(dissolve: true);
    s.create(practice: true);
    expect(s.paused, isFalse);
    expect(s.canPause, isFalse);
    s.dispose();
  });

  testWidgets('人机混合房主暂停冻结自动过牌，重连后仍需房主继续', (t) async {
    final room = LanRoom('A', random: ArrangedRandom(['xxXX', '', '', '']));
    final hub = GameHub(room);
    var a = _TestPipe(hub);
    final b = _TestPipe(hub, guest: 'B');
    var seq = 0;
    void send(String op, [Json fields = const {}]) => a.send({
      'op': op,
      'seq': ++seq,
      'epoch': room.epoch,
      'revision': room.revision,
      ...fields,
    });
    send('admin', {
      'levels': [null, null, 'easy', 'easy'],
      'allowJoin': true,
      'fast': false,
    });
    for (final p in ['A', 'B']) {
      room.command(p, {'op': 'ready', 'value': true, 'epoch': room.epoch});
    }
    send('start');
    send('play', {
      'ids': [52, 53, 106, 107],
    });
    await t.pump(const Duration(seconds: 2));
    send('pause');
    expect(b.state['view']['phase'], 'paused');
    expect(b.state['turnMs'], 3000);
    expect(a.state['turnMs'], 28000);
    expect(a.state.containsKey('autoPass'), isFalse);
    expect(room.actTimeout(room.turnNumber), isFalse);
    for (final op in ['pass', 'resume']) {
      expect(
        () => room.command('B', {
          'op': op,
          'epoch': room.epoch,
          'revision': room.revision,
        }),
        throwsA(isA<LanError>()),
      );
    }
    unawaited(a.close());
    await t.pump(const Duration(minutes: 1));
    a = _TestPipe(hub);
    seq = 0;
    a.send({'op': 'sync', 'revision': room.revision});
    await t.pump(const Duration(minutes: 1));
    expect(room.offline, isEmpty);
    expect(b.state['view']['phase'], 'paused');
    expect(b.state['turnMs'], 3000);
    send('resume');
    await t.pump(const Duration(milliseconds: 2999));
    expect(b.state['view']['passed'], isEmpty);
    await t.pump(const Duration(milliseconds: 1));
    expect(b.state['view']['passed'], ['B']);
    expect(room.computerTurn, isTrue);
    send('pause');
    final n = room.turnNumber;
    expect(room.actComputer(room.revision), isFalse);
    await t.pump(const Duration(minutes: 1));
    expect(room.turnNumber, n);
    send('resume');
    await t.pump(room.computerWaitTime);
    expect(room.turnNumber, n + 1);
    unawaited(hub.close());
    await t.pump();
  });

  testWidgets('纯真人对局不允许手动暂停', (t) async {
    final s = LocalSession();
    fill(s);
    s.start();
    s.setPaused(true);
    expect(s.paused, isFalse);
    expect(s.canPause, isFalse);
    s.dispose();
    final r = LanRoom('A');
    for (final p in players.skip(1)) {
      r.join(p);
    }
    for (final p in players) {
      r.command(p, {'op': 'ready', 'value': true, 'epoch': r.epoch});
    }
    r.command('A', {'op': 'start', 'epoch': r.epoch});
    expect(
      () => r.command('A', {
        'op': 'pause',
        'revision': r.revision,
        'epoch': r.epoch,
      }),
      throwsA(isA<LanError>()),
    );
    expect(r.playing, isTrue);
  });

  testWidgets('快速 AI 收分后完整展示得分，再按快速档领出', (t) async {
    final s = LocalSession(
      // Give the bot a single five. The old implicit fill could make a
      // bomb of fives, which the opening policy now keeps intact.
      random: ArrangedRandom([
        '',
        '566778899TTJJQQKKAA22xxXX67',
        '33333333',
        '44444444',
      ], starter: 1),
    );
    s.create();
    s.manage([null, Difficulty.easy, null, null], fast: true, allow: true);
    for (final seat in [2, 3]) {
      s.join(seat, '玩家$seat');
      s.toggleReady();
    }
    s.switchTo(s.host);
    s.toggleReady();
    s.start();
    await t.pump(s.computers.delay);
    expect(s.view.pendingScore, 5);
    for (var i = 0; i < 3; i++) {
      s.cover(false);
      s.act(null);
    }
    expect(s.botTurn, isTrue);
    await t.pump(scoreNoticeDuration);
    expect(s.view.freeLead, isTrue);
    await t.pump(s.computers.delay);
    expect(s.view.table, hasLength(1));
    s.dispose();
  });

  testWidgets('无牌可接在显牌后倒数 5 秒，提前过牌取消旧计时', (t) async {
    final s = LocalSession(random: ArrangedRandom(['xxXX', '', '', '']));
    fill(s);
    s.start();
    s.cover(false);
    s.act([52, 53, 106, 107]);
    await mount(t, s, const Size(710, 385));
    await t.pump(const Duration(seconds: 7));
    expect(s.remainingMs, 30000);
    s.cover(false);
    await t.pump();
    expect(find.text('无牌可接 · 5 秒后自动过牌'), findsOneWidget);
    await t.pump(const Duration(seconds: 4));
    expect(find.text('无牌可接 · 1 秒后自动过牌'), findsOneWidget);
    await t.tap(find.text('过牌'));
    s.cover(false);
    await t.pump();
    await t.pump(const Duration(milliseconds: 4999));
    expect(s.view.passed, hasLength(1));
    await t.pump(const Duration(milliseconds: 1));
    expect(s.view.passed, hasLength(2));
    expect(s.notice, isNot(contains('超时')));
    s.lobby(dissolve: true);
    await t.pump();
  });

  testWidgets('联机无牌提示仅本人可见，房主计时并自动过牌', (t) async {
    final room = LanRoom('A', random: ArrangedRandom(['xxXX', '', '', '']));
    final hub = GameHub(room);
    final a = _TestPipe(hub);
    final b = _TestPipe(hub, guest: 'B');
    room.join('C');
    room.join('D');
    for (final id in players) {
      room.command(id, {'op': 'ready', 'epoch': room.epoch, 'value': true});
    }
    a.send({'op': 'start', 'seq': 1, 'epoch': room.epoch});
    a.send({
      'op': 'play',
      'seq': 2,
      'epoch': room.epoch,
      'revision': room.revision,
      'ids': [52, 53, 106, 107],
    });
    expect(a.state.containsKey('autoPass'), isFalse);
    expect(a.state['turnMs'], 30000);
    expect(b.state['autoPass'], isTrue);
    expect(b.state['turnMs'], 5000);
    await t.pump(const Duration(seconds: 5));
    expect(a.state['view']['passed'], ['B']);
    expect(b.state.containsKey('autoPass'), isFalse);
    unawaited(hub.close());
    await t.pump();
  });

  test('旧配置默认 30 秒，仅允许 5 至 300 秒', () {
    final old = Wire.config(RuleConfig())..remove('turnSeconds');
    expect(Wire.rules(old).turnSeconds, 30);
    for (final bad in [4, 301]) {
      expect(() => Wire.rules({...old, 'turnSeconds': bad}), throwsRangeError);
    }
  });

  testWidgets('共用设备首次翻牌起计，隐藏不能重置，切后台保留余时', (t) async {
    final s = LocalSession(random: ArrangedRandom(['K3', '', '', '']));
    s.configure(RuleConfig(turnSeconds: 7));
    fill(s);
    s.start();
    await mount(t, s, const Size(740, 360));
    await t.pump(const Duration(seconds: 10));
    expect(s.remainingMs, 7000);
    s.cover(false);
    await t.pump();
    await t.pump(const Duration(seconds: 2));
    expect(find.text('5 秒'), findsOneWidget);
    s.cover();
    s.cover(false);
    s.background(true);
    await t.pump(const Duration(seconds: 9));
    expect(s.remainingMs, 5000);
    s.background(false);
    await t.pump(const Duration(seconds: 5));
    expect(s.lastPlay!.cards.single.rank, Rank.three);
    expect(s.awaitingReveal, isTrue);
    expect(s.notice, contains('超时'));
    s.cover(false);
    await t.pump(const Duration(seconds: 6));
    s.act(null);
    s.cover(false);
    await t.pump(const Duration(seconds: 1));
    expect(s.view.passed, hasLength(1));
    expect(s.remainingMs, 6000);
    await t.pump(const Duration(seconds: 6));
    expect(s.view.passed, hasLength(2));
    s.lobby(dissolve: true);
    await t.pump();
  });

  testWidgets('房主统一计时，断线停表，同步后用完余时才行动，过期操作无效', (t) async {
    final room = LanRoom('A', random: ArrangedRandom(['A3', '', '', '']));
    final hub = GameHub(room);
    final a = _TestPipe(hub);
    for (final name in players.skip(1)) {
      room.join(name);
    }
    void command(String name, String op, [Json args = const {}]) {
      room.command(name, {
        'epoch': room.epoch,
        'revision': room.revision,
        'op': op,
        ...args,
      });
    }

    final config = {'config': Wire.config(RuleConfig(turnSeconds: 5))};
    expect(() => command('B', 'config', config), throwsA(isA<LanError>()));
    command('A', 'config', config);
    for (final id in players) {
      command(id, 'ready', {'value': true});
    }
    a.send({'op': 'start', 'epoch': room.epoch, 'seq': 1});
    expect(a.state['turnMs'], 5000);
    expect(() => command('A', 'config', config), throwsA(isA<LanError>()));
    await t.pump(const Duration(milliseconds: 2400));
    a.send({'op': 'snapshot'});
    expect(a.state['turnMs'], 2600);
    unawaited(a.close());
    await t.pump(const Duration(seconds: 10));
    final b = _TestPipe(hub);
    expect(b.state['sync'], isTrue);
    expect(b.state['turnMs'], 2600);
    await t.pump(const Duration(seconds: 4));
    expect(room.last, isNull);
    b.send({'op': 'sync', 'revision': room.revision});
    final old = room.turnNumber;
    await t.pump(const Duration(milliseconds: 2599));
    expect(room.last, isNull);
    await t.pump(const Duration(milliseconds: 1));
    expect(room.last!.cards.single.rank, Rank.three);
    expect(room.actTimeout(old), isFalse);
    expect(b.state['turnMs'], 5000);
    await t.pump(const Duration(seconds: 5));
    expect(b.state['view']['passed'], ['B']);
    unawaited(hub.close());
    await t.pump(const Duration(seconds: 6));
    expect(room.turnNumber, old + 2);
  });
}
