import '../cards/deck.dart';
import '../config/rule_config.dart';

enum Pattern { single, pair, triple, pairRun, tripleRun, bomb }

final class Play {
  const Play._(this.pattern, {this.rank, this.groups = 1, this.bomb});

  final Pattern pattern;

  /// Lowest rank in a run, or the rank of a uniform play.
  final Rank? rank;
  final int groups;
  final Bomb? bomb;

  static const _uniform = {
    1: Pattern.single,
    2: Pattern.pair,
    3: Pattern.triple,
  };
  static const _ordinaryBombs = {
    4: Bomb.four,
    5: Bomb.five,
    6: Bomb.six,
    7: Bomb.seven,
    8: Bomb.eight,
  };
  static const _suited = {
    Suit.diamonds: Bomb.diamonds510k,
    Suit.clubs: Bomb.clubs510k,
    Suit.hearts: Bomb.hearts510k,
    Suit.spades: Bomb.spades510k,
  };

  /// The caller selects physical cards, even when splitting a larger bomb.
  static Play? recognize(List<PlayingCard> cards) {
    if (cards.isEmpty || cards.length > 9) return null;
    final ids = <int>{};
    final counts = <Rank, int>{};
    for (final card in cards) {
      if (!ids.add(card.id)) return null;
      counts.update(card.rank, (n) => n + 1, ifAbsent: () => 1);
    }
    final ranks = counts.keys.toList()
      ..sort((a, b) => a.index.compareTo(b.index));
    final first = ranks.first;
    if (ranks.length == 1) {
      final simple = _uniform[cards.length];
      if (simple != null) return Play._(simple, rank: first);
      final bomb = _ordinaryBombs[cards.length];
      return bomb == null
          ? null
          : Play._(Pattern.bomb, rank: first, bomb: bomb);
    }
    if (first.isJoker) {
      return switch (cards.length) {
        2 => const Play._(Pattern.bomb, bomb: Bomb.joker),
        4 => const Play._(Pattern.bomb, bomb: Bomb.fourJokers),
        _ => null,
      };
    }
    if (cards.length == 3 &&
        counts.keys.toSet().containsAll([Rank.five, Rank.ten, Rank.king])) {
      final suit = cards.first.suit;
      final same = cards.every((card) => card.suit == suit);
      return Play._(Pattern.bomb, bomb: same ? _suited[suit]! : Bomb.mixed510k);
    }
    final groups = ranks.length;
    if (groups > 3 ||
        !ranks.last.canRun ||
        ranks.last.index - first.index != groups - 1 ||
        counts.values.any((n) => n != counts[first])) {
      return null;
    }
    return switch (counts[first]) {
      2 => Play._(Pattern.pairRun, rank: first, groups: groups),
      3 => Play._(Pattern.tripleRun, rank: first, groups: groups),
      _ => null,
    };
  }

  bool allowed(RuleConfig rules) => switch (pattern) {
    Pattern.single => true,
    Pattern.bomb => !rules.disabledBombs.contains(bomb),
    Pattern.pair => !rules.disabledPlays.contains(OptionalPlay.pair),
    Pattern.triple => !rules.disabledPlays.contains(OptionalPlay.triple),
    Pattern.pairRun => !rules.disabledPlays.contains(
      groups == 2 ? OptionalPlay.twoPairs : OptionalPlay.threePairs,
    ),
    Pattern.tripleRun => !rules.disabledPlays.contains(
      groups == 2 ? OptionalPlay.twoTriples : OptionalPlay.threeTriples,
    ),
  };

  static Play? legal(List<PlayingCard> cards, RuleConfig rules) {
    final play = recognize(cards);
    return play != null && play.allowed(rules) ? play : null;
  }

  bool beats(Play previous, RuleConfig rules) {
    if (!allowed(rules)) return false;
    if (bomb != previous.bomb) {
      // Ordinary plays have index -1, below every bomb.
      final order = rules.bombOrder;
      int strength(Bomb? value) => value == null ? -1 : order.indexOf(value);
      return strength(bomb) > strength(previous.bomb);
    }
    if (pattern != previous.pattern || groups != previous.groups) return false;
    if (rank == null) return false; // Equal special bombs.
    if (pattern == Pattern.pair) {
      return rules.pairOrder.indexOf(rank!) >
          rules.pairOrder.indexOf(previous.rank!);
    }
    final difference = rank!.index - previous.rank!.index;
    return pattern == Pattern.pairRun && groups == 2
        ? difference == 1
        : difference > 0;
  }
}
