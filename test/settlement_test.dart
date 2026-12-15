import 'package:flutter_test/flutter_test.dart';
import 'package:qianjiang_510k/local/session.dart';
import 'package:qianjiang_510k/network/wire.dart';
import 'package:qianjiang_510k/qianjiang_510k.dart';
import 'package:qianjiang_510k/ui/cards.dart';
import 'package:qianjiang_510k/ui/kit.dart';
import 'package:qianjiang_510k/ui/result.dart';

import 'deal_fixture.dart';
import 'ui_test.dart' show fill, mount, press, tap;

void main() {
  test('余牌只在本局结束后发给各座，不计分、不带入下一局', () {
    final g = startGame(rules: RuleConfig(targetGames: 2));
    final before = {for (final id in players) id: g.viewFor(id).ownHand};
    final winner = g.turn!;
    final partner = players[(players.indexOf(winner) + 2) % 4];
    final expected = Map.of(before)
      ..remove(winner)
      ..remove(partner);
    g.shed();
    g.disconnect(winner);
    expect(Wire.game(g.viewFor(winner)), isNot(contains('leftovers')));
    g.confirmResynced(winner);
    expect(g.current.leftovers, isEmpty);
    g.shed();
    final v = g.viewFor(winner);
    expect(v.leftovers, expected);
    expect(v.ownHand, isEmpty);
    expect(v.remaining.values, everyElement(0));
    expect(g.history.single.leftovers, expected);
    expect(() => v.leftovers.clear(), throwsUnsupportedError);
    expect(
      () => g.history.single.leftovers.values.first.clear(),
      throwsUnsupportedError,
    );
    final capture = g.playedCards.fold<int>(0, (n, c) => n + c.points);
    expect(
      v.scores.values.fold<int>(0, (n, s) => n + s.capturedScore),
      capture,
    );
    expect(Wire.game(v, showResult: false), isNot(contains('leftovers')));
    for (final id in players) {
      final game = Wire.game(g.viewFor(id));
      GameView read(String stage) => Wire.view({
        'stage': stage,
        'view': game,
        'seats': players,
        'you': id,
        'ready': [],
        'offline': [],
      }, g.rules);
      expect(read('result').leftovers, expected);
      expect(read('room').leftovers, isEmpty);
      game.remove('leftovers');
      expect(read('result').leftovers, isEmpty);
    }
    readyAndStart(g);
    expect(g.current.leftovers, isEmpty);
    expect(Wire.game(g.current), isNot(contains('leftovers')));
    expect(g.history.single.leftovers, expected);
  });

  testWidgets('终局余牌在各自座位摊开，最后出牌和计分不被遮挡，比分页不再重复', (t) async {
    final s = LocalSession(random: ArrangedRandom(['', 'xxXX55', '', '']));
    fill(s);
    s.start();
    void play() {
      s.cover(false);
      final v = s.view;
      s.act(v.freeLead ? [v.ownHand.last.id] : null);
    }

    while (s.view.finishOrder.isEmpty ||
        !s.view.freeLead ||
        s.view.ownHand.length > 1) {
      play();
    }
    await mount(t, s, const Size(568, 320));
    expect(find.text('余牌 27 张'), findsNothing);
    play();
    await t.pump();
    await t.pump();
    expect(find.text('最后一手'), findsOneWidget);
    expect(find.text('余牌 27 张'), findsNWidgets(2));
    expect(s.view.leftovers, hasLength(2));
    for (final entry in s.view.leftovers.entries) {
      final faces = find.descendant(
        of: find.byKey(ValueKey('leftovers-${entry.key}')),
        matching: find.byType(Face),
      );
      expect(
        t.widgetList<Face>(faces).map((w) => w.card),
        unorderedEquals(entry.value),
      );
    }
    expect(find.byType(Settlement), findsNothing);
    for (var i = 0; i < 9 && find.text('查看结算').evaluate().isEmpty; i++) {
      await t.pump(const Duration(seconds: 1));
      await t.pump();
    }
    await press(t, '查看结算');
    expect(find.byType(Settlement), findsOneWidget);
    expect(find.byType(Face), findsNothing);
    s.dispose();
  });

  testWidgets('房主快捷切换方向、局数和自定义限时，保留其他玩法，改动才重置准备', (t) async {
    final s = LocalSession()..create(practice: true);
    s.configure(
      RuleConfig(
        targetGames: 5,
        sixBonus: 66,
        pairOrder: Rank.values.reversed.toList(),
      ),
    );
    s.toggleReady();
    await mount(t, s, const Size(568, 320));
    Future<void> quick(String field) =>
        tap(t, find.byKey(ValueKey('quick-$field')));
    await quick('games');
    await press(t, '5 局');
    expect(s.ready, hasLength(4));
    await quick('direction');
    expect(s.rules.direction, Direction.counterclockwise);
    expect(s.ready, hasLength(3));
    await quick('games');
    await press(t, '手动结束');
    expect(s.rules.targetGames, isNull);
    await quick('seconds');
    final input = find.byKey(const ValueKey('quick-number'));
    await t.enterText(input, '4');
    await press(t, '确定');
    expect(s.rules.turnSeconds, 30);
    expect(find.text('请输入 5 至 300 秒'), findsOneWidget);
    await t.enterText(input, '47');
    await press(t, '确定');
    expect(s.rules.turnSeconds, 47);
    expect(s.rules.targetGames, isNull);
    expect(s.rules.direction, Direction.counterclockwise);
    expect(s.rules.sixBonus, 66);
    expect(s.rules.pairOrder, Rank.values.reversed.toList());
    s.dispose();
  });

  testWidgets('开启同队余牌计分时，摊牌高亮分牌并显示加分，结算可往返查看余牌与明细战绩', (t) async {
    final s = LocalSession(random: ArrangedRandom(['', 'xxXX55K', '', 'T']));
    fill(s);
    s.configure(RuleConfig(countLeftovers: true));
    expect(s.ready, isEmpty);
    for (final id in s.seats) {
      s.switchTo(id!);
      s.toggleReady();
    }
    expect(s.canStart, isTrue);
    s.start();
    void play() {
      s.cover(false);
      final v = s.view;
      s.act(v.freeLead ? [v.ownHand.last.id] : null);
    }

    while (s.view.finishOrder.isEmpty ||
        !s.view.freeLead ||
        s.view.ownHand.length > 1) {
      play();
    }
    await mount(t, s, const Size(568, 320));
    play();
    await t.pump();
    await t.pump();

    expect(s.view.leftovers, hasLength(2));
    for (final entry in s.view.leftovers.entries) {
      final pts = entry.value.fold<int>(0, (a, c) => a + c.points);
      expect(
        find.text(
          '余牌 ${entry.value.length} 张 · ${pts > 0 ? '+$pts 分' : '0 分'}',
        ),
        findsWidgets,
      );
      final faces = t.widgetList<Face>(
        find.descendant(
          of: find.byKey(ValueKey('leftovers-${entry.key}')),
          matching: find.byType(Face),
        ),
      );
      for (final f in faces) {
        expect(f.selected, f.card.points > 0);
      }
    }

    for (var i = 0; i < 9 && find.text('查看结算').evaluate().isEmpty; i++) {
      await t.pump(const Duration(seconds: 1));
      await t.pump();
    }
    await press(t, '查看结算');
    expect(find.byType(Settlement), findsOneWidget);
    expect(find.text('余牌分'), findsNWidgets(2));
    expect(find.text('查看余牌'), findsOneWidget);

    // 结算页点击「查看余牌」返回牌桌摊牌且不会在 2.5 秒后自动跳回结算
    await press(t, '查看余牌');
    expect(find.byType(Settlement), findsNothing);
    expect(find.byType(Face), findsWidgets);
    await t.pump(const Duration(seconds: 4));
    await t.pump();
    expect(find.byType(Settlement), findsNothing);
    await press(t, '查看结算');
    expect(find.byType(Settlement), findsOneWidget);

    await press(t, '积分明细');
    expect(find.text('终局'), findsWidgets);
    expect(find.text('余牌分'), findsWidgets);
    await tap(t, find.byTooltip('关闭'));

    await press(t, '回大厅');
    await press(t, '战绩');
    await press(t, '查看详情');
    expect(find.text('余牌分'), findsOneWidget);
    await press(t, '本局规则');
    expect(find.textContaining('余牌计分，剩一人或两人'), findsOneWidget);
    await tap(t, find.byTooltip('关闭').last);
    await press(t, '得分明细');
    expect(find.text('余牌分').first.hitTestable(), findsOneWidget);
    expect(find.text('终局'), findsWidgets);
    expect(find.text('余牌分'), findsWidgets);
    s.dispose();
  });
}
