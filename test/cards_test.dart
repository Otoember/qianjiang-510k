import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:qianjiang_510k/core/cards/deck.dart';

void main() {
  test('两副牌的实体、花色、点数、计分完整', () {
    expect(Deck.cards, hasLength(108));
    expect(Deck.cards.map((c) => c.id).toSet(), hasLength(108));
    for (final rank in Rank.values) {
      final cards = Deck.cards.where((c) => c.rank == rank);
      expect(cards, hasLength(rank.isJoker ? 2 : 8));
      for (final suit in rank.isJoker ? [null] : Suit.values) {
        expect(cards.where((c) => c.suit == suit), hasLength(2));
      }
      const points = {Rank.five: 5, Rank.ten: 10, Rank.king: 10};
      expect(cards.map((c) => c.points), everyElement(points[rank] ?? 0));
    }
    expect(Deck.cards.fold<int>(0, (n, c) => n + c.points), 200);
  });
  test('洗牌可复现，每人27张，实体不丢不重', () {
    for (var seed = 0; seed < 100; seed++) {
      final hands = Deck.deal(random: Random(seed));
      expect(hands, hasLength(4));
      expect(hands, everyElement(hasLength(27)));
      final cards = hands.expand((hand) => hand);
      expect(cards, unorderedEquals(Deck.cards));
      expect(cards, isNot(orderedEquals(Deck.cards)));
      expect(hands, Deck.deal(random: Random(seed)));
    }
  });
}
