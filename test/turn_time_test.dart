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

import 'deal_fixture.dart';
import 'ui_test.dart' show fill, mount;

class _HostPipe implements GamePipe {
  _HostPipe(GameHub hub) {
    hub.accept(this, local: true);
    send({
      'op': 'join',
      'name': hub.room.host,
      'version': Wire.version,
      'token': hub.hostKey,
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
    final a = _HostPipe(hub);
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
    final b = _HostPipe(hub);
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
