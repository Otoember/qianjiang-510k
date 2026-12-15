import '../cards/deck.dart';

enum Direction {
  clockwise(1),
  counterclockwise(-1);

  const Direction(this.step);
  final int step;
}

enum TeamMode { selectedSeats, random }

/// Identifiers only. Strength comes exclusively from RuleConfig.bombOrder.
enum Bomb {
  mixed510k,
  four,
  joker,
  diamonds510k,
  clubs510k,
  hearts510k,
  five,
  spades510k,
  six,
  seven,
  eight,
  fourJokers,
}

/// Singles are always available so a player can finish any hand.
enum OptionalPlay {
  pair,
  triple,
  twoPairs,
  threePairs,
  twoTriples,
  threeTriples,
}

final class RuleConfig {
  RuleConfig({
    this.direction = Direction.clockwise,
    this.teamMode = TeamMode.selectedSeats,
    this.targetGames = 1,
    this.turnSeconds = defaultTurnSeconds,
    this.countLeftovers = false,
    this.bonusEnabled = true,
    Set<Bomb> disabledBombs = const {},
    Set<OptionalPlay> disabledPlays = const {},
    this.sixBonus = 100,
    this.sevenBonus = 200,
    this.eightBonus = 400,
    this.fourJokersBonus = 400,
    List<Bomb> bombOrder = defaultBombOrder,
    List<Rank> pairOrder = Rank.values,
  }) : disabledBombs = Set.unmodifiable(disabledBombs),
       disabledPlays = Set.unmodifiable(disabledPlays),
       bombOrder = _order(bombOrder, Bomb.values),
       pairOrder = _order(pairOrder, Rank.values) {
    RangeError.checkValueInInterval(
      turnSeconds,
      minTurnSeconds,
      maxTurnSeconds,
      'turnSeconds',
    );
    if (targetGames != null && targetGames! < 1) {
      throw ArgumentError.value(targetGames, 'targetGames');
    }
    for (final value in [sixBonus, sevenBonus, eightBonus, fourJokersBonus]) {
      if (value < 0) throw ArgumentError.value(value, 'bonus');
    }
  }

  static const version = 'qianjiang-510k/4';
  static const defaultTurnSeconds = 30,
      minTurnSeconds = 5,
      maxTurnSeconds = 300;
  final int turnSeconds;
  static const defaultBombOrder = [
    Bomb.mixed510k,
    Bomb.four,
    Bomb.joker,
    Bomb.diamonds510k,
    Bomb.clubs510k,
    Bomb.hearts510k,
    Bomb.five,
    Bomb.spades510k,
    Bomb.six,
    Bomb.seven,
    Bomb.eight,
    Bomb.fourJokers,
  ];

  static List<T> _order<T>(List<T> order, List<T> allowed) {
    if (order.length != allowed.length || !order.toSet().containsAll(allowed)) {
      throw ArgumentError('Expected a permutation of $allowed');
    }
    return List.unmodifiable(order);
  }

  final Direction direction;
  final TeamMode teamMode;

  /// One for single game, null for manual match end.
  final int? targetGames;
  final List<Bomb> bombOrder;
  final List<Rank> pairOrder;
  final bool countLeftovers, bonusEnabled;
  final Set<Bomb> disabledBombs;
  final Set<OptionalPlay> disabledPlays;
  final int sixBonus, sevenBonus, eightBonus, fourJokersBonus;

  int bonus(Bomb? bomb) => !bonusEnabled || disabledBombs.contains(bomb)
      ? 0
      : switch (bomb) {
          Bomb.six => sixBonus,
          Bomb.seven => sevenBonus,
          Bomb.eight => eightBonus,
          Bomb.fourJokers => fourJokersBonus,
          _ => 0,
        };
}
