import 'package:flutter_test/flutter_test.dart';
import 'package:qianjiang_510k/local/session.dart';
import 'package:qianjiang_510k/players/computer.dart';
import 'package:qianjiang_510k/qianjiang_510k.dart';
import 'package:qianjiang_510k/ui/cards.dart';
import 'package:qianjiang_510k/ui/kit.dart';

import 'deal_fixture.dart';
import 'ui_test.dart' show mount, press;

LocalSession practice(ArrangedRandom deal) {
  final s = LocalSession(random: deal)..create(practice: true);
  s.manage(
    [null, ...List.filled(3, Difficulty.easy)],
    fast: false,
    allow: false,
  );
  s.toggleReady();
  s.start();
  return s;
}

Set<int> selected(WidgetTester t) => {
  for (final face in t.widgetList<Face>(find.byType(Face)))
    if (face.selected) face.card.id,
};

Future<void> selectCard(WidgetTester t, int id) async {
  final face = find.byKey(ValueKey('card-$id'));
  await t.tapAt(t.getTopLeft(face) + const Offset(6, 16));
  await t.pumpAndSettle();
}

void main() {
  testWidgets('提前选中两张牌，其他玩家连续出牌直到轮到自己，保留原实体且重新判断牌型', (t) async {
    final s = practice(ArrangedRandom(['XX', '', '3', '4'], starter: 2));
    addTearDown(s.dispose);
    await mount(t, s, const Size(844, 390));
    expect(s.myMove, isFalse);
    await selectCard(t, 53);
    await selectCard(t, 107);
    expect(selected(t), {53, 107});
    await t.pump(s.computers.delay);
    expect(s.view.table, hasLength(1));
    expect(selected(t), {53, 107});
    await t.pump(s.computers.delay);
    await t.pumpAndSettle();
    expect(s.myMove, isTrue);
    expect(selected(t), {53, 107});
    expect(t.widget<Command>(find.widgetWithText(Command, '出牌')).onTap, isNull);
    await selectCard(t, 53);
    expect(selected(t), {107});
    await t.tap(find.text('出牌'));
    await t.pump();
    expect(s.lastPlay!.cards.single.id, 107);
    expect(selected(t), isEmpty);
  });

  testWidgets('他人过牌并收桌后预选仍在，提示按新一轮计算，清除可用', (t) async {
    final s = practice(ArrangedRandom(['xxXX5', '', '', '']));
    addTearDown(s.dispose);
    await mount(t, s, const Size(844, 390));
    s.act([52, 53, 106, 107]);
    await t.pump();
    expect(find.text('喜钱 +400 分'), findsOneWidget);
    await t.pump(s.computers.delay);
    expect(s.view.passed, isEmpty);
    await t.pumpAndSettle();
    expect(find.text('喜钱 +400 分'), findsNothing);
    final id = s.view.ownHand.first.id;
    await selectCard(t, id);
    expect(selected(t), {id});
    for (var i = 0; i < 3; i++) {
      await t.pump(s.computers.delay);
      expect(selected(t), {id});
    }
    expect(s.myMove && s.view.freeLead, isTrue);
    await press(t, '清除');
    expect(selected(t), isEmpty);
    await press(t, '提示');
    expect(selected(t), suggestions(s.view).first.map((c) => c.id).toSet());
    await press(t, '出牌');
    expect(selected(t), isEmpty);
  });

  testWidgets('本人确认过牌才清除预选，手牌提示对应最新的桌面', (t) async {
    final s = practice(ArrangedRandom(['X3', '', '', '4'], starter: 3));
    addTearDown(s.dispose);
    await mount(t, s, const Size(844, 390));
    await selectCard(t, 0);
    await t.pump(s.computers.delay);
    await t.pumpAndSettle();
    expect(selected(t), {0});
    expect(find.text('这手牌不够大'), findsOneWidget);
    await press(t, '提示');
    expect(selected(t), suggestions(s.view).first.map((c) => c.id).toSet());
    final original = selected(t);
    final pass = t.getRect(find.widgetWithText(Command, '过牌'));
    final play = t.getRect(find.widgetWithText(Command, '出牌'));
    expect(play.left - pass.right, greaterThan(120));
    await press(t, '过牌');
    expect(s.myMove, isTrue);
    await press(t, '继续选牌');
    expect(selected(t), original);
    await press(t, '过牌');
    await press(t, '确认过牌');
    expect(s.myMove, isFalse);
    expect(selected(t), isEmpty);
  });
}
