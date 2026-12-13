import 'package:qianjiang_510k/core/cards/deck.dart';
import 'package:qianjiang_510k/core/rules/play.dart';

/// T = 10, x = 小王, X = 大王.
List<PlayingCard> cards(String faces, {Suit? suit}) {
  final selected = <PlayingCard>[];
  for (final face in faces.split('')) {
    final rank = Rank.values['3456789TJQKA2xX'.indexOf(face)];
    selected.add(
      Deck.cards.firstWhere(
        (c) =>
            c.rank == rank &&
            (suit == null || c.suit == suit) &&
            !selected.contains(c),
      ),
    );
  }
  return selected;
}

Play play(String faces, {Suit? suit}) =>
    Play.recognize(cards(faces, suit: suit))!;

List<PlayingCard> get mixed => [
  ...cards('5T', suit: Suit.spades),
  ...cards('K', suit: Suit.clubs),
];
