import 'dart:math';

enum Suit { diamonds, clubs, hearts, spades }

/// Natural play order. A run may use only three through ace.
enum Rank {
  three,
  four,
  five,
  six,
  seven,
  eight,
  nine,
  ten,
  jack,
  queen,
  king,
  ace,
  two,
  smallJoker,
  bigJoker;

  bool get isJoker => index >= smallJoker.index;
  bool get canRun => index <= ace.index;
}

final class PlayingCard {
  const PlayingCard._(this.id, this.rank, this.suit);

  /// Stable within a deal, including the two copies of the same face.
  final int id;
  final Rank rank;
  final Suit? suit;

  int get points => switch (rank) {
    Rank.five => 5,
    Rank.ten || Rank.king => 10,
    _ => 0,
  };
}

abstract final class Deck {
  static const playerCount = 4;
  static const copies = 2;
  static const handSize = 27;
  static final List<PlayingCard> cards = _build();

  static List<PlayingCard> _build() {
    final cards = <PlayingCard>[];
    for (var copy = 0; copy < copies; copy++) {
      for (final rank in Rank.values) {
        if (rank.isJoker) {
          cards.add(PlayingCard._(cards.length, rank, null));
        } else {
          for (final suit in Suit.values) {
            cards.add(PlayingCard._(cards.length, rank, suit));
          }
        }
      }
    }
    return List.unmodifiable(cards);
  }

  static List<List<PlayingCard>> deal({Random? random}) {
    final deck = cards.toList()..shuffle(random ?? Random.secure());
    return List.generate(playerCount, (seat) {
      final start = seat * handSize;
      return deck.sublist(start, start + handSize);
    });
  }
}
