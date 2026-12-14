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
