import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:qianjiang_510k/local/session.dart';
import 'package:qianjiang_510k/network/room.dart';
import 'package:qianjiang_510k/network/wire.dart';
import 'package:qianjiang_510k/players/computer.dart';
import 'package:qianjiang_510k/qianjiang_510k.dart';
import 'package:qianjiang_510k/ui/kit.dart';

import 'ui_test.dart' show mount, press;

void main() {
  late LanRoom r;
  void send(String player, String op, [Json fields = const {}]) {
    r.command(player, {
      'op': op,
      'revision': r.revision,
      'epoch': r.epoch,
      ...fields,
    });
  }

  Json bots(List<String?> levels) => {
    'levels': levels,
    'fast': true,
    'allowJoin': false,
  };
  setUp(() {
    r = LanRoom('房主', random: Random(12));
  });

  test('换座申请只允许本人撤回、对方确认，离线及过期回复不生效', () {
    r.join('乙');
    r.join('丙');
    void ask() => send('房主', 'seat', {'seat': 1, 'target': '乙'});
    ask();
    final original = r.swapRequest!.id;
    final yes = {'id': original, 'accept': true};
    for (final id in ['房主', '丙']) {
      expect(() => send(id, 'replySeat', yes), throwsA(isA<LanError>()));
    }
    send('房主', 'replySeat', {'id': original, 'accept': false});
    ask();
    expect(() => send('乙', 'replySeat', yes), throwsA(isA<LanError>()));
    r.disconnected('乙');
    expect(r.swapRequest, isNull);
    expect(r.seats.first, '房主');
  });
  test('默认无 AI，只有房主能分配空位，禁止替换真人和冒充 AI', () {
    expect(r.computers.levels, isEmpty);
    r.join('小河');
    final plan = bots([null, null, 'normal', 'hard']);
    expect(() => send('小河', 'admin', plan), throwsA(isA<LanError>()));
    expect(
      () => send('房主', 'admin', {...plan, 'revision': -1}),
      throwsA(isA<LanError>()),
    );
    r.disconnected('小河');
    expect(
      () => send('房主', 'admin', bots([null, 'easy', null, null])),
      throwsFormatException,
    );
    expect(r.seats, ['房主', '小河', null, null]);
    send('房主', 'admin', plan);
    expect(r.ready, hasLength(2));
    expect(r.offline, {'小河'});
    expect(
      () => send(r.seats.last!, 'ready', {'value': false}),
      throwsA(isA<LanError>()),
    );
    send('房主', 'admin', bots([null, null, null, null]));
    expect(() => r.join('新玩家'), throwsA(isA<LanError>()));
    r.synced('小河');
    expect(r.offline, isEmpty);
    send('房主', 'admin', {
      ...bots([null, null, null, null]),
      'allowJoin': true,
    });
    r.join('新玩家');
    expect(r.seats[2], '新玩家');
  });
  for (final mode in TeamMode.values) {
    test('三档 AI · ${mode.name} · 两局，暂停不出牌且同局次仅执行一次', () {
      send('房主', 'config', {
        'config': Wire.config(RuleConfig(teamMode: mode, targetGames: 2)),
      });
      final plan = bots([null, 'easy', 'normal', 'hard']);
      send('房主', 'admin', plan);
      final roster = Map.of(r.computers.levels);
      for (var game = 1; game <= 2; game++) {
        expect(r.ready, roster.keys.toSet());
        send('房主', 'ready', {'value': true});
        send('房主', 'start');
        expect(() => send('房主', 'admin', plan), throwsA(isA<LanError>()));
        expect(r.computers.levels, roster);
        var steps = 0, paused = false;
        while (r.stage == 'table') {
          expect(++steps, lessThan(433));
          if (r.computerTurn) {
            if (!paused) {
              final prev = r.revision, state = r.snapshot('房主')['view'];
              r.disconnected('房主');
              expect(r.actComputer(r.revision), isFalse);
              r.synced('房主');
              expect(r.actComputer(prev), isFalse);
              expect(r.snapshot('房主')['view'], state);
              paused = true;
            }
            final rev = r.revision;
            expect(r.actComputer(rev), isTrue);
            expect(r.actComputer(rev), isFalse);
          } else {
            final m = r.snapshot('房主');
            final v = Wire.view(m, r.rules);
            expect(v.turn, '房主');
            final play = chooseMove(v, Difficulty.normal);
            send('房主', play == null ? 'pass' : 'play', {'ids': play});
          }
        }
        expect(paused, isTrue);
        expect(r.stage, 'result');
        final state = r.snapshot('房主');
        expect(state['view']['game'], game);
        expect(state['view']['matchResult'] == null, game == 1);
        send('房主', 'next');
      }
      expect(r.locked, isFalse);
      send('房主', 'admin', bots([null, null, null, null]));
      expect(r.seats.whereType<String>(), ['房主']);
    });
  }
  testWidgets('Windows 大厅随窗口放大，鼠标可打开单人练习和管理面板', (t) async {
    final s = LocalSession();
    await mount(t, s, const Size(1280, 720));
    expect(t.getCenter(find.text('设置')).dx, greaterThan(1150));
    expect(t.getCenter(find.text('编辑资料')).dx, lessThan(220));
    await press(t, '单人练习');
    await press(t, '管理员');
    expect(find.text('保存管理员设置'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('单人练习管理 3 席，进入牌桌仅看到房主手牌并完整结算', (t) async {
    final s = LocalSession(random: Random(5));
    await mount(t, s, const Size(844, 390));
    await press(t, '单人练习');
    expect(s.ready, hasLength(3));
    final start = find.widgetWithText(Command, '开始游戏');
    final startRect = t.getRect(start);
    expect(t.widget<Command>(start).onTap, isNull);
    await press(t, '开始游戏');
    expect(s.scene, Scene.room);
    expect(find.text('坐对面的是队友'), findsNothing);
    expect(find.textContaining('三名 AI 已准备'), findsNothing);
    expect(find.text('30 秒'), findsOneWidget);
    expect(find.text('标准'), findsNWidgets(3));
    for (var i = 1; i <= 3; i++) {
      final status = find.descendant(
        of: find.byKey(ValueKey('seat$i')),
        matching: find.text('已准备'),
      );
      expect(status, findsOneWidget);
      expect(t.widget<Text>(status).style?.fontFamily, isNot('QJDifficulty'));
    }
    expect(find.textContaining('标准 ·'), findsNothing);
    await press(t, '管理员');
    await press(t, '清空 AI');
    await press(t, '填满空位');
    await press(t, '进阶');
    await press(t, 'AI 快速出牌');
    await press(t, '保存管理员设置');
    expect(s.computers.levels.values, contains(Difficulty.hard));
    expect(s.computers.fast, isTrue);
    await press(t, '我准备好了');
    expect(t.widget<Command>(start).onTap, isNotNull);
    expect(t.getRect(start), startRect);
    await press(t, '取消准备');
    expect(t.widget<Command>(start).onTap, isNull);
    expect(t.getRect(start), startRect);
    await press(t, '我准备好了');
    await press(t, '开始游戏');
    var i = 0;
    while (s.scene == Scene.table) {
      final count = s.view.finishOrder.length;
      expect(++i, lessThan(433));
      expect(s.view.player, s.host);
      if (s.botTurn) {
        expect(s.myMove, isFalse);
        final id = s.turn;
        s.act(null);
        expect(s.turn, id);
        await t.pump(const Duration(milliseconds: 360));
      } else {
        expect(s.covered, isFalse);
        s.act(chooseMove(s.view, Difficulty.normal));
        await t.pump();
      }
      final v = s.view;
      if (v.finishOrder.length > count) {
        final id = v.finishOrder.last;
        final side = (v.seats.indexOf(id) - v.seats.indexOf(v.player)) % 4;
        await t.pump();
        if (s.scene == Scene.result) {
          expect(find.text('最后一手'), findsOneWidget);
        }
        expect(find.byKey(ValueKey('play-direction-$side')), findsOneWidget);
        await t.pump(const Duration(milliseconds: 1550));
        await t.pump();
        if (s.winFlash) {
          await t.pump(const Duration(milliseconds: 1650));
          await t.pump();
        }
        expect(find.text('$id 已走完'), findsOneWidget);
        expect(find.byKey(ValueKey('finish-direction-$side')), findsOneWidget);
      }
    }
    await t.pumpAndSettle();
    expect(s.scene, Scene.result);
    expect(s.records, hasLength(1));
    await press(t, '返回房间');
    expect(s.ready, hasLength(3));
    expect(t.widget<Command>(start).onTap, isNull);
    expect(find.text('标准'), findsNWidgets(2));
    expect(find.text('进阶'), findsOneWidget);
    await press(t, '管理员');
    await press(t, '清空 AI');
    await press(t, '保存管理员设置');
    expect(s.ready, isEmpty);
    expect(s.seats.whereType<String>(), [s.host]);
  });
}
