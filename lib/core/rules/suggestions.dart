import '../cards/deck.dart';
import '../config/rule_config.dart';
import '../state/game_view.dart';
import 'play.dart';

/// One representative per shape and strength. Only reads the recipient's hand.
List<List<PlayingCard>> suggestions(GameView view) {
  if (view.phase != Phase.playing || view.turn != view.player) return [];
  return legalShapes(
    view.ownHand,
    view.rules,
    view.table.lastOrNull?.play,
  ).values.toList();
}

/// Enumerate physical representatives without constructing another player's view.
Map<Play, List<PlayingCard>> legalShapes(
  List<PlayingCard> hand,
  RuleConfig rules, [
  Play? last,
]) {
  final groups = <Rank, List<PlayingCard>>{};
  for (final c in hand) {
    (groups[c.rank] ??= []).add(c);
  }
  List<PlayingCard> at(Rank rank) => groups[rank] ?? const [];
  final result = <Play, List<PlayingCard>>{};
  final seen = <Object>{};
  void add(List<PlayingCard> cards) {
    final p = Play.legal(cards, rules);
    if (p == null || (last != null && !p.beats(last, rules))) return;
    if (seen.add((p.pattern, p.rank, p.groups, p.bomb))) result[p] = cards;
  }

  for (final r in Rank.values) {
    final cards = at(r);
    for (var count = 1; count <= cards.length; count++) {
      add(cards.take(count).toList());
    }
    for (final size in [2, 3]) {
      if (cards.length < size || !r.canRun) continue;
      final run = cards.take(size).toList();
      for (var i = 1; i <= 2 && r.index + i <= Rank.ace.index; i++) {
        final next = at(Rank.values[r.index + i]);
        if (next.length < size) break;
        run.addAll(next.take(size));
        add(run.toList());
      }
    }
  }
  final small = at(Rank.smallJoker), big = at(Rank.bigJoker);
  if (small.isNotEmpty && big.isNotEmpty) {
    add([small.first, big.first]);
    if (small.length + big.length == 4) add([...small, ...big]);
  }
  for (final five in at(Rank.five)) {
    for (final ten in at(Rank.ten)) {
      for (final king in at(Rank.king)) {
        add([five, ten, king]);
      }
    }
  }
  final plays = result.keys.toList();
  int priority(Play p) {
    if (result[p]!.length == hand.length) return -1;
    if (p.bomb != null) return 100 + rules.bombOrder.indexOf(p.bomb!);
    return 10 - result[p]!.length;
  }

  plays.sort((a, b) {
    final byPriority = priority(a).compareTo(priority(b));
    if (byPriority != 0) return byPriority;
    if (a.pattern == Pattern.pair && b.pattern == Pattern.pair) {
      return rules.pairOrder
          .indexOf(a.rank!)
          .compareTo(rules.pairOrder.indexOf(b.rank!));
    }
    return (a.rank?.index ?? 0).compareTo(b.rank?.index ?? 0);
  });
  return {for (final p in plays) p: result[p]!};
}
