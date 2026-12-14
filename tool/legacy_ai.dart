// Frozen 0.4.10 opponent for paired benchmarks. Not imported by the app.
import 'package:qianjiang_510k/qianjiang_510k.dart';
import 'package:qianjiang_510k/players/computer.dart' show Difficulty;

List<int>? legacyMove(GameView v, Difficulty difficulty) {
  if (v.turn != v.player || v.phase != Phase.playing) {
    throw StateError('Not the acting player');
  }
  final options = suggestions(v);
  if (options.isEmpty) return null;
  List<int> ids(List<PlayingCard> cards) => [for (final c in cards) c.id];
  final first = options.first;
  if (first.length == v.ownHand.length) return ids(first);
  if (difficulty == Difficulty.easy) {
    if (v.freeLead) return ids(options.firstWhere((x) => x.length == 1));
    return ids(first);
  }
  final me = v.seats.indexOf(v.player);
  final partner = v.seats[(me + 2) % 4];
  if (v.table.lastOrNull?.player == partner) return null;
  if (difficulty == Difficulty.normal) return ids(first);
  final groups = <Rank, int>{};
  for (final c in v.ownHand) {
    groups[c.rank] = (groups[c.rank] ?? 0) + 1;
  }
  final danger = [
    1,
    3,
  ].any((i) => [1, 2].contains(v.remaining[v.seats[(me + i) % 4]]));
  int cost(List<PlayingCard> cards) {
    final p = Play.recognize(cards)!;
    final strength = p.rank?.index ?? 0;
    final points = cards.fold(0, (n, c) => n + c.points);
    final used = <Rank, int>{};
    for (final c in cards) {
      used[c.rank] = (used[c.rank] ?? 0) + 1;
    }
    var value = -cards.length * 18 + strength + points;
    for (final e in used.entries) {
      if (groups[e.key]! > e.value) value += groups[e.key]! >= 4 ? 92 : 14;
    }
    if (p.bomb != null) {
      value += 110 + v.rules.bombOrder.indexOf(p.bomb!) * 6;
      if (v.pendingScore >= 25 && !v.freeLead) value -= 75;
      if (cards.length >= 6 || p.bomb == Bomb.fourJokers) value -= 85;
    }
    if (danger && cards.length <= 2) {
      value += v.freeLead ? 70 : 12 - strength * 3;
    }
    return value;
  }

  final best = options.reduce((a, b) => cost(b) < cost(a) ? b : a);
  if (!v.freeLead &&
      !danger &&
      v.pendingScore < 10 &&
      v.ownHand.length > 6 &&
      Play.recognize(best)!.bomb != null &&
      best.length < 6) {
    return null;
  }
  return ids(best);
}
