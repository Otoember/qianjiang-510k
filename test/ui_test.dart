import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:qianjiang_510k/local/session.dart';
import 'package:qianjiang_510k/main.dart';
import 'package:qianjiang_510k/network/wire.dart';
import 'package:qianjiang_510k/qianjiang_510k.dart';
import 'package:qianjiang_510k/ui/cards.dart';
import 'package:qianjiang_510k/ui/kit.dart';

import 'deal_fixture.dart';

Future<void> tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.tap(f);
  await t.pumpAndSettle();
}

Future<void> press(WidgetTester t, String name) => tap(t, find.text(name).last);
Future<void> mount(WidgetTester t, LocalSession s, Size size) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = size;
  addTearDown(t.view.reset);
  await t.pumpWidget(QianjiangApp(s));
  await t.pumpAndSettle();
}

void fill(LocalSession s) {
  s.create();
  for (var i = 1; i < 4; i++) {
    s.join(i, '测试玩家长名$i');
    s.toggleReady();
  }
  s.switchTo(s.host);
  s.toggleReady();
}

class _Preferences extends Fake implements SharedPreferencesAsync {
  final values = <String, String>{};
  @override
  Future<void> setString(String key, String value) async {
    values[key] = value;
  }

  @override
  Future<String?> getString(String key) async => values[key];
}

void main() {
  testWidgets('共用设备换座需另一人同意，拒绝保留准备，换队后重新准备', (t) async {
    final s = LocalSession();
    fill(s);
    await mount(t, s, const Size(667, 375));
    final before = List.of(s.seats);
    await press(t, '换座');
    await tap(t, find.textContaining('第 2 席 ·'));
    expect(s.seats, before);
    await press(t, '拒绝');
    expect(s.ready, hasLength(4));
    s.swap(1);
    await t.pumpAndSettle();
    await press(t, '同意换座');
    expect(s.seats, [before[1], before[0], before[2], before[3]]);
    expect(s.ready, isEmpty);
    expect(s.actor, s.host);
  });
  testWidgets('设置、规则、交换座位、离座与解散', (t) async {
    final s = LocalSession();
    await mount(t, s, const Size(667, 375));
    await press(t, '规则');
    expect(find.text('潜江玩法'), findsOneWidget);
    await tap(t, find.byTooltip('关闭'));
    await press(t, '设置');
    await t.enterText(find.byType(TextFormField), '青衫');
    await press(t, '双排大字手牌');
    await press(t, '保存设置');
    expect(s.largeCards, isTrue);
    await press(t, '创建房间');
    await press(t, '共用设备');
    await press(t, '立即开房');
    expect(s.host, '青衫');
    await press(t, '我准备好了');
    await press(t, '换座');
    await tap(t, find.textContaining('第 3 席 · 空位'));
    expect(s.seats[2], '青衫');
    expect(s.ready, isEmpty);
    await tap(t, find.byKey(const ValueKey('seat0')));
    await t.enterText(find.byType(TextFormField), '青衫');
    await press(t, '确认入座');
    expect(find.text('该昵称已被使用'), findsOneWidget);
    await t.enterText(find.byType(TextFormField), '小雨');
    await press(t, '确认入座');
    await press(t, '离座');
    await press(t, '确认离座');
    expect(s.actor, s.host);
    await press(t, '解散');
    await press(t, '确认解散');
    expect(s.code, isNull);
  });
  test('已结算记录与偏好可重新加载，未保存私牌和房间进度', () async {
    final store = _Preferences();
    final s = LocalSession(random: Random(83), store: store);
    s.settings('春水', true, true);
    fill(s);
    s.start();
    while (s.scene == Scene.table) {
      s.cover(false);
      final v = s.view;
      s.act(v.freeLead ? [v.ownHand.first.id] : null);
    }
    final loaded = LocalSession(store: store);
    await loaded.load();
    expect(loaded.nick, '春水');
    expect(loaded.largeCards, isTrue);
    expect(loaded.ascending, isTrue);
    expect(loaded.records, s.records);
    expect(
      loaded.records.single.keys,
      unorderedEquals([
        'game',
        'code',
        'time',
        'order',
        'seats',
        'scores',
        'totals',
        'mode',
        'target',
        'rules',
        'ended',
        'bots',
        'icons',
        'parts',
        'credits',
        if (Platform.isWindows) 'moves',
      ]),
    );
    expect(loaded.code, isNull);
    final record = loaded.records.single;
    expect(record['rules'], Wire.config(s.rules));
    final credits = record['credits'] as List;
    expect(credits, isNotEmpty);
    for (final side in [0, 1]) {
      final actual = credits
          .where((e) => e['seat'] % 2 == side)
          .fold<int>(0, (sum, e) => sum + (e['points'] as int));
      expect(actual, record['scores'][side]);
      expect(
        (record['parts'][side] as List).cast<int>().reduce((a, b) => a + b),
        actual,
      );
    }
  });
  test('手动多局锁定玩法设置，普通座位不能解散比赛或覆盖喜钱', () {
    final s = LocalSession(random: Random(44));
    s.create();
    s.configure(RuleConfig(targetGames: null, sixBonus: 33));
    s.join(1, '乙');
    s.configure(RuleConfig(sixBonus: 77));
    expect(s.rules.sixBonus, 33);
    s.toggleReady();
    s.join(2, '丙');
    s.toggleReady();
    s.join(3, '丁');
    s.toggleReady();
    s.switchTo(s.host);
    s.toggleReady();
    s.start();
    while (s.scene == Scene.table) {
      s.cover(false);
      final v = s.view;
      s.act(v.freeLead ? [v.ownHand.first.id] : null);
    }
    s.returnRoom();
    s.configure(RuleConfig());
    expect(s.rules.sixBonus, 33);
    s.switchTo('乙');
    s.endMatch();
    expect(s.finished, isFalse);
    s.switchTo(s.host);
    s.endMatch();
    expect(s.finished, isTrue);
    expect(s.records.single['ended'], isTrue);
    s.returnRoom();
    expect(s.canEdit, isTrue);
  });
  testWidgets('大厅、房间号、四人入座、准备、显牌与交接均可点击', (t) async {
    final s = LocalSession(random: Random(9));
    await mount(t, s, const Size(844, 390));
    await press(t, '创建房间');
    await press(t, '共用设备');
    await press(t, '立即开房');
    expect(find.text('添加玩家'), findsOneWidget);
    expect(find.text('邀请'), findsNothing);
    await tap(t, find.byTooltip('返回'));
    await press(t, '添加玩家');
    for (var i = 1; i <= 3; i++) {
      if (i != 1) await tap(t, find.byKey(ValueKey('seat$i')));
      await t.enterText(find.byType(TextFormField), '队员$i');
      await press(t, '确认入座');
      await press(t, '我准备好了');
    }
    expect(s.ready.length, 3);
    await press(t, '玩法设置');
    expect(find.text('保存规则'), findsNothing);
    await tap(t, find.byTooltip('关闭'));
    await tap(t, find.byKey(const ValueKey('seat0')));
    await press(t, '我准备好了');
    await press(t, '开始游戏');
    expect(find.byType(Face), findsNothing);
    await press(t, '查看手牌');
    expect(find.byType(Face), findsNWidgets(27));
    expect(t.widget<Command>(find.widgetWithText(Command, '过牌')).onTap, isNull);
    final face = find.byType(Face).first;
    final point = t.getTopLeft(face) + const Offset(7, 20);
    await t.tapAt(point);
    await t.pumpAndSettle();
    expect(t.widget<Face>(face).selected, isTrue);
    await t.tapAt(point);
    await t.pumpAndSettle();
    expect(t.widget<Face>(face).selected, isFalse);
    expect(t.widget<Command>(find.widgetWithText(Command, '出牌')).onTap, isNull);
    final before = s.view;
    await press(t, '提示');
    await press(t, '出牌');
    expect(s.covered, isTrue);
    expect(s.turn, isNot(before.player));
    expect(find.byType(Face), findsNWidgets(s.view.table.last.cards.length));
    await press(t, '查看手牌');
    await press(t, '过牌');
    expect(s.view.passed, hasLength(1));
    await tap(t, find.byTooltip('查看规则'));
    expect(find.text('本场规则 · 已锁定'), findsOneWidget);
    expect(find.text('保存规则'), findsNothing);
    await tap(t, find.byTooltip('关闭'));
    await press(t, '查看手牌');
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await t.pumpAndSettle();
    expect(find.text('查看手牌'), findsOneWidget);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    s.lobby(dissolve: true);
  });

  testWidgets('房主修改方向、选座方式、局数、喜钱并清除准备状态', (t) async {
    final s = LocalSession(random: Random(1));
    fill(s);
    await mount(t, s, const Size(740, 360));
    await press(t, '玩法设置');
    await press(t, '逆时针');
    await press(t, '随机组队');
    await press(t, '累计');
    for (var i = 0; i < 5; i++) {
      await t.enterText(
        find.byKey(ValueKey('number$i')),
        ['0', '202', '404', '501', '3'][i],
      );
    }
    final limit = find.byKey(const ValueKey('number5'));
    expect(t.widget<TextField>(limit).controller!.text, '30');
    await t.enterText(limit, '301');
    await press(t, '保存规则');
    expect(find.textContaining('出牌限时请填'), findsOneWidget);
    await t.enterText(limit, '15');
    await press(t, '保存规则');
    expect(s.rules.turnSeconds, 15);
    expect(s.ready, isEmpty);
    expect(s.rules.direction, Direction.counterclockwise);
    expect(s.rules.teamMode, TeamMode.random);
    expect(s.rules.targetGames, 3);
    expect(
      [Bomb.six, Bomb.seven, Bomb.eight, Bomb.fourJokers].map(s.rules.bonus),
      [0, 202, 404, 501],
    );
  });

  for (final size in [
    const Size(568, 320),
    const Size(667, 375),
    const Size(915, 412),
    const Size(1024, 768),
  ]) {
    testWidgets('横屏 $size 长昵称、双排、两局接续与终局', (t) async {
      final s = LocalSession(random: Random(71))
        ..configure(RuleConfig(targetGames: 2));
      s.settings('潜江本地牌友', true, true);
      fill(s);
      await mount(t, s, size);
      await press(t, '开始游戏');
      for (var round = 1; round <= 2; round++) {
        await press(t, '查看手牌');
        expect(find.byType(Spread), findsNWidgets(2));
        expect(find.byType(Face), findsNWidgets(27));
        await tap(t, find.byTooltip('切换单双排'));
        expect(find.byType(Spread), findsOneWidget);
        await tap(t, find.byTooltip('隐藏手牌'));
        expect(find.byType(Face), findsNothing);
        while (s.scene == Scene.table) {
          s.cover(false);
          final v = s.view;
          s.act(v.freeLead ? [v.ownHand.first.id] : null);
        }
        await t.pumpAndSettle();
        expect(s.records, hasLength(round));
        await press(t, '积分明细');
        await tap(t, find.byTooltip('关闭'));
        if (round == 1) {
          await press(t, '准备下一局');
          expect(s.canEdit, isFalse);
          for (final id in s.seats) {
            s.switchTo(id!);
            s.toggleReady();
          }
          await t.pumpAndSettle();
          await press(t, '开始游戏');
        }
      }
      await press(t, '回大厅');
      await press(t, '战绩');
      expect(find.text('历史战绩'), findsOneWidget);
      await tap(t, find.text('查看详情').first);
      expect(find.text('出完牌顺序'), findsOneWidget);
      expect(find.text('本局总分'), findsOneWidget);
      await press(t, '得分明细');
      await press(t, '返回概览');
      await tap(t, find.byTooltip('返回战绩'));
      expect(find.text('历史战绩'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
  testWidgets('老战绩按实际队伍显示胜负和平局，不伪造分项', (t) async {
    final s = LocalSession();
    for (final scores in [
      [99, 123],
      [20, 20],
      [120, 60],
    ]) {
      s.records.add({
        'time': '5月6日  11:00',
        'code': '666666',
        'game': 2,
        'seats': ['东湖', '西湖', '南湖', '北湖'],
        'order': ['东湖', '南湖'],
        'scores': scores,
        'totals': [320, 250],
      });
    }
    await mount(t, s, const Size(568, 320));
    await press(t, '战绩');
    expect(find.text('乙队胜'), findsOneWidget);
    expect(find.text('平局'), findsOneWidget);
    await tap(t, find.text('乙队胜'));
    expect(find.text('旧版未记录分项得分'), findsOneWidget);
    expect(find.text('得分明细'), findsNothing);
    expect(find.text('本局规则'), findsNothing);
    expect(find.text('未出完'), findsNWidgets(2));
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('历史战绩'), findsOneWidget);
    await tap(t, find.text('平局'));
    expect(find.text('平局'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  test('提示覆盖拆炸、510K、四王和逐级连对，只选本人持有的实体', () {
    final e = startGame(
      random: ArrangedRandom(['3344', '4455665TKxxXX88888888', '', '']),
    );
    expect(suggestions(e.viewFor('B')), isEmpty);
    e.leadFirst(4);
    final v = e.viewFor('B');
    final options = suggestions(v);
    expect(options.expand((l) => l).every(v.ownHand.contains), isTrue);
    final plays = options.map((l) => Play.recognize(l)!).toList();
    expect(plays.every((p) => p.beats(v.table.last.play, v.rules)), isTrue);
    expect(
      plays.where((p) => p.pattern == Pattern.pairRun).single.rank,
      Rank.four,
    );
    expect(
      plays.map((p) => p.bomb),
      containsAll([Bomb.fourJokers, Bomb.joker, Bomb.four, Bomb.eight]),
    );
    expect(options.any((l) => l.length == 3), isTrue);
  });
}
