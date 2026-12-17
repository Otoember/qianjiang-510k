import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart'
    show MethodCall, MethodChannel, StandardMethodCodec;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:qianjiang_510k/ui/cards.dart';
import 'package:qianjiang_510k/ui/table.dart';
import 'package:qianjiang_510k/local/session.dart';
import 'package:qianjiang_510k/mods/card_counter.dart';
import 'package:qianjiang_510k/qianjiang_510k.dart';
import 'package:qianjiang_510k/ui/card_counter.dart';
import 'package:qianjiang_510k/ui/kit.dart';

import 'deal_fixture.dart';
import 'ui_test.dart' show fill, mount, press;

Future<CardCounterMod> loadMod() async =>
    (await CardCounterMod.load(File('mods/card-counter.json')))!;

void main() {
  test('未安装、禁用、格式损坏和未知协议不启用，按配置选择行', () async {
    final folder = await Directory.systemTemp.createTemp('qj-counter-');
    addTearDown(() => folder.delete(recursive: true));
    final file = File('${folder.path}/counter.json');
    expect(await CardCounterMod.load(file), isNull);
    for (final raw in [
      '{',
      '{}',
      '[]',
      '{"schema":2,"enabled":true,"rows":["outside"]}',
      '{"schema":1,"enabled":false,"rows":["outside"]}',
    ]) {
      await file.writeAsString(raw);
      expect(await CardCounterMod.load(file), isNull);
    }
    await file.writeAsString(
      '{"schema":1,"enabled":true,"rows":["outside","outside","played"],"descending":false}',
    );
    final compact = (await CardCounterMod.load(file))!;
    expect(compact.rows, [CountRow.outside, CountRow.played]);
    expect(compact.descending, isFalse);
  });

  test('按实体牌去重，双副同花同点、过牌和收轮统计准确', () async {
    final mod = await loadMod();
    final fives = Deck.cards
        .where((c) => c.rank == Rank.five && c.suit == Suit.hearts)
        .toList();
    final g = startGame(random: ArrangedRandom.withCards([fives, [], [], []]));
    final counts = mod.count(g.current)!;
    expect(counts.total(CountRow.outside), 81);
    expect(counts.total(CountRow.hand), 27);
    expect(counts.total(CountRow.played), 0);
    g.leadFirst(2);
    g.passToLeader();
    for (final p in players) {
      final v = g.viewFor(p);
      final c = mod.count(v)!;
      expect(c.cards(CountRow.played, Rank.five), fives);
      expect(c.points(CountRow.played), 10);
      expect(c.total(CountRow.played), 2);
      expect(c.total(CountRow.hand), v.ownHand.length);
      expect(c.total(CountRow.outside), 106 - v.ownHand.length);
      for (final rank in Rank.values) {
        final cards = CountRow.values.expand((row) => c.cards(row, rank));
        expect(
          cards,
          unorderedEquals(Deck.cards.where((card) => card.rank == rank)),
        );
      }
    }
  });

  test('无历史的旧房主连续推送，重发不重复，缺失时不猜，新局重置', () async {
    final mod = await loadMod();
    final g = GameEngine(host: 'A', players: players, recordMoves: false);
    readyAndStart(g);
    g.leadFirst(1);
    final last = g.current.table.last;
    mod.observe(1, g.current, last);
    g.passToLeader();
    mod.observe(1, g.current, last);
    expect(mod.count(g.current)!.total(CountRow.played), 1);
    g.leadFirst(1);
    g.passToLeader();
    expect(mod.count(g.current), isNull);
    g.leadFirst(1);
    mod.observe(1, g.current, g.current.table.last);
    expect(mod.count(g.current), isNull);
    final next = startGame();
    mod.observe(2, next.current, null);
    expect(mod.count(next.current)!.total(CountRow.outside), 81);
    next.leadFirst(1);
    expect(mod.count(next.current)!.total(CountRow.played), 1);
  });

  test('连续两局按当前视图重建，四个座位逐张与实际发牌核对', () async {
    final mod = await loadMod();
    final g = startGame(
      rules: RuleConfig(
        targetGames: 2,
        teamMode: TeamMode.random,
        countLeftovers: true,
        disabledBombs: {Bomb.joker},
      ),
    );
    for (var game = 1; game <= 2; game++) {
      if (game == 2) readyAndStart(g);
      expect(mod.count(g.current)!.total(CountRow.played), 0);
      while (g.phase == Phase.playing) {
        final v = g.current;
        final c = mod.count(v)!;
        final outside = players
            .where((p) => p != v.player)
            .expand((p) => g.viewFor(p).ownHand);
        expect(
          Rank.values.expand((r) => c.cards(CountRow.outside, r)),
          unorderedEquals(outside),
        );
        expect(
          c.points(CountRow.outside),
          outside.fold<int>(0, (sum, card) => sum + card.points),
        );
        if (v.freeLead) {
          g.leadFirst(1);
        } else {
          g.pass(g.turn!);
        }
      }
      expect(mod.count(g.viewFor('B')), isNull);
    }
  });

  testWidgets('没有安装时牌桌没有记牌按钮', (t) async {
    final s = LocalSession();
    addTearDown(s.dispose);
    fill(s);
    s.start();
    s.cover(false);
    await mount(t, s, const Size(710, 385));
    expect(find.text('记牌'), findsNothing);
  });

  if (!Platform.isWindows) return;

  testWidgets('独立窗口只接收统计，遮牌隐藏，关闭后牌桌按钮可重开', (t) async {
    final s = LocalSession(counter: await t.runAsync(loadMod));
    addTearDown(s.dispose);
    const channel = MethodChannel('qianjiang/card-counter');
    final calls = <MethodCall>[];
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return call.method == 'prepare' ? true : null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    fill(s);
    s.start();
    s.cover(false);
    await mount(t, s, const Size(1280, 720));
    final before = t.getRect(find.byType(GameTable));
    expect(calls.single.method, 'prepare');
    await press(t, '记牌');
    expect(calls.last.method, 'show');
    final rows = calls.last.arguments as List;
    expect(rows.length, 6);
    expect(rows.every((row) => row.length == Rank.values.length + 4), isTrue);
    expect(rows[3][0], 'outside');
    expect(rows[3][17], '81');
    expect(rows[4][17], '27');
    expect(rows[5][17], '0');
    expect(find.byType(CardCounterPanel), findsNothing);
    expect(t.getRect(find.byType(GameTable)), before);
    s.cover();
    expect(calls.last.method, 'hide');
    s.cover(false);
    expect(calls.last.method, 'show');
    await messenger.handlePlatformMessage(
      channel.name,
      const StandardMethodCodec().encodeMethodCall(const MethodCall('closed')),
      (_) {},
    );
    await t.pumpAndSettle();
    expect(s.showCounter, isFalse);
    await press(t, '记牌');
    s.act([s.view.ownHand.first.id]);
    expect(calls.last.method, 'hide');
    s.cover(false);
    expect(calls.last.arguments[5][17], '1');
    expect(t.getRect(find.byType(GameTable)), before);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('悬浮记牌器鼠标拖动、精简和缩放不改变牌桌、手牌和操作区', (t) async {
    final s = LocalSession(counter: await t.runAsync(loadMod));
    addTearDown(s.dispose);
    fill(s);
    s.start();
    s.cover(false);
    await mount(t, s, const Size(1280, 720));

    final frame = find.byKey(const ValueKey('counter-window'));
    final hand = find.byType(Face);
    List<Rect> layout() => [
      t.getRect(find.byType(GameTable)),
      t.getRect(find.widgetWithText(Command, '出牌')),
      for (var i = 0; i < 27; i++) t.getRect(hand.at(i)),
    ];
    final before = layout();
    await press(t, '记牌');
    expect(layout(), before);
    final initial = t.getRect(frame);
    await t.drag(frame, const Offset(-190, 82), kind: PointerDeviceKind.mouse);
    await t.pumpAndSettle();
    final moved = t.getRect(frame);
    expect(moved.left, closeTo(initial.left - 190, 1));
    expect(moved.top, closeTo(initial.top + 82, 1));
    expect(layout(), before);
    expect(s.view.moves, isEmpty);
    await t.tap(find.byTooltip('只看其余三家'));
    await t.pumpAndSettle();
    expect(t.getRect(frame).height, lessThan(moved.height));
    expect(find.text('手中'), findsNothing);
    expect(layout(), before);
    await t.tap(find.byTooltip('展开全部统计'));
    await t.pumpAndSettle();
    expect(t.getRect(frame), moved);
    await t.tap(find.byTooltip('关闭记牌器'));
    await t.pumpAndSettle();
    expect(frame, findsNothing);
    expect(layout(), before);
    await press(t, '记牌');
    expect(t.getRect(frame), moved);
    await t.drag(
      frame,
      const Offset(3000, 2000),
      kind: PointerDeviceKind.mouse,
    );
    await t.pumpAndSettle();
    expect(t.getRect(frame).bottomRight, const Offset(1274, 714));
    expect(layout(), before);
    t.view.physicalSize = const Size(568, 320);
    await t.pumpAndSettle();
    expect(t.getRect(frame).bottomRight, const Offset(562, 314));
    await t.drag(
      frame,
      const Offset(-2000, -2000),
      kind: PointerDeviceKind.mouse,
    );
    await t.pumpAndSettle();
    expect(t.getRect(frame).topLeft, const Offset(6, 6));
    final small = layout();
    await press(t, '记牌');
    expect(layout(), small);
    await t.tap(find.byTooltip('切换单双排'));
    await t.pumpAndSettle();
    final split = layout();
    await press(t, '记牌');
    expect(layout(), split);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('已安装的记牌器可开关，遮牌立即隐藏，不影响选牌、牌权或出牌', (t) async {
    final mod = await t.runAsync(loadMod);
    final s = LocalSession(
      counter: mod,
      random: ArrangedRandom(['5', '6', '7', '8']),
    );
    addTearDown(s.dispose);
    fill(s);
    s.start();
    await mount(t, s, const Size(568, 320));
    expect(find.text('记牌'), findsNothing);
    s.cover(false);
    await t.pumpAndSettle();
    final turn = s.turn;
    await press(t, '提示');
    await press(t, '记牌');
    expect(find.byType(CardCounterPanel), findsOneWidget);
    expect(find.text('其余三家'), findsOneWidget);
    expect(find.text('81'), findsOneWidget);
    expect(s.turn, turn);
    expect(s.view.moves, isEmpty);
    await press(t, '出牌');
    expect(s.view.moves, hasLength(1));
    expect(find.byType(CardCounterPanel), findsNothing);
    s.cover(false);
    await t.pumpAndSettle();
    expect(find.byType(CardCounterPanel), findsOneWidget);
    s.cover();
    await t.pumpAndSettle();
    expect(find.byType(CardCounterPanel), findsNothing);
    s.cover(false);
    await t.pumpAndSettle();
    await press(t, '记牌');
    expect(find.byType(CardCounterPanel), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}
