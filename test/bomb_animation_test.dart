import 'package:flutter_test/flutter_test.dart';
import 'package:qianjiang_510k/local/session.dart';
import 'package:qianjiang_510k/players/turn_clock.dart';
import 'package:qianjiang_510k/ui/bomb_effect.dart';
import 'package:qianjiang_510k/ui/cards.dart';
import 'package:qianjiang_510k/qianjiang_510k.dart';
import 'package:qianjiang_510k/ui/kit.dart';

import 'deal_fixture.dart';
import 'ui_test.dart' show fill, mount;

void main() {
  final hands = <String, List<PlayingCard>>{
    for (final faces in [
      '3',
      '33',
      '333',
      '3344',
      '334455',
      '333444',
      '333444555',
      '4444',
      '44444',
      '555555',
      '7777777',
      '77777777',
      'xX',
      'xxXX',
    ])
      faces: Deck.deal(random: ArrangedRandom([faces, '', '', ''])).first
          .take(faces.length)
          .toList(),
    for (final suit in [...Suit.values, null])
      '510K $suit': [
        for (final rank in [Rank.five, Rank.ten, Rank.king])
          Deck.cards.firstWhere(
            (c) =>
                c.rank == rank &&
                c.suit ==
                    (suit ?? (rank == Rank.five ? Suit.spades : Suit.hearts)),
          ),
      ],
  };
  test('涵盖全部炸弹', () {
    expect(
      hands.values
          .map((cards) => Play.recognize(cards)!.bomb)
          .whereType<Bomb>(),
      unorderedEquals(Bomb.values),
    );
  });
  for (final MapEntry(key: faces, value: hand) in hands.entries) {
    testWidgets('$faces 横幅消失不重播出牌', (t) async {
      final s = LocalSession(
        random: ArrangedRandom.withCards([hand, [], [], []]),
      );
      fill(s);
      s.start();
      await mount(t, s, const Size(1024, 576));
      s.cover(false);
      s.act(hand.map((c) => c.id).toList());
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      final cards = find.byType(Spread);
      final settled = t.getCenter(cards);
      final entry = t.element(cards);
      final bomb = Play.recognize(hand)!.bomb;
      if (bomb != null) {
        expect(t.widget<BombEffect>(find.byType(BombEffect)).bomb, bomb);
      } else {
        expect(find.byType(BombEffect), findsNothing);
      }
      await t.pump(const Duration(milliseconds: 1250));
      await t.pump();
      expect(find.byType(BombEffect), findsNothing);
      expect(t.getCenter(cards), settled);
      expect(t.element(cards), same(entry));
      s.cover(false);
      s.act(null);
      await t.pump();
      expect(t.element(cards), same(entry));
      expect(find.byType(BombEffect), findsNothing);
      s.dispose();
    });
  }
  testWidgets('连续压炸只播放最新一手，快速过牌和收桌不触发旧特效', (t) async {
    final s = LocalSession(
      random: ArrangedRandom(['555555', '6666666', '77777777', 'xxXX']),
    );
    fill(s);
    s.start();
    await mount(t, s, const Size(710, 385));
    Element? old;
    for (final (n, bomb) in [
      (6, Bomb.six),
      (7, Bomb.seven),
      (8, Bomb.eight),
      (4, Bomb.fourJokers),
    ]) {
      s.cover(false);
      s.act(s.view.ownHand.take(n).map((c) => c.id).toList());
      await t.pump();
      await t.pump(const Duration(milliseconds: 350));
      final fx = find.byType(BombEffect);
      expect(t.widget<BombEffect>(fx).bomb, bomb);
      if (old != null) expect(t.element(fx), isNot(same(old)));
      old = t.element(fx);
    }
    for (var i = 0; i < 3; i++) {
      s.cover(false);
      s.act(null);
      await t.pump();
      expect(t.element(find.byType(BombEffect)), same(old));
    }
    await t.pumpAndSettle();
    expect(find.byType(BombEffect), findsNothing);
    expect(s.view.freeLead, isTrue);
    expect(find.text('上轮'), findsOneWidget);
    final cards = find.byType(Spread);
    final position = t.getCenter(cards);
    await t.pump(const Duration(milliseconds: 150));
    expect(t.getCenter(cards), position);
    s.dispose();
  });

  testWidgets('最后一手出六炸，喜钱不再重复报牌型', (t) async {
    final s = LocalSession(random: ArrangedRandom(['', '', '555555', '']));
    fill(s);
    s.start();
    void act(List<int>? ids) {
      s.cover(false);
      s.act(ids);
    }

    for (final keep in [0, 6]) {
      final id = s.turn;
      while (s.turn == id && s.view.ownHand.length > keep) {
        act([s.view.ownHand.last.id]);
        while (!s.view.freeLead) {
          act(null);
        }
      }
    }
    await mount(t, s, const Size(1024, 576));
    act(s.view.ownHand.map((c) => c.id).toList());
    await t.pump();
    expect(find.text('六炸'), findsOneWidget);
    expect(find.byType(BombEffect), findsOneWidget);
    await t.pump();
    await t.pump(lastPlayDuration + const Duration(milliseconds: 30));
    await t.pump();
    expect(find.text('喜钱 +100 分'), findsOneWidget);
    expect(find.text('六炸'), findsNothing);
    expect(find.byType(BombEffect), findsNothing);
    await t.pumpAndSettle();
    s.dispose();
  });
}
