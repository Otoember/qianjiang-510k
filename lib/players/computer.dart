import '../qianjiang_510k.dart';

enum Difficulty {
  easy('入门'),
  normal('标准'),
  hard('进阶');

  const Difficulty(this.label);
  final String label;
}

/// Keys are player identities, not seat numbers. They survive random seating.
class ComputerSeats {
  final levels = <String, Difficulty>{};
  bool fast = false;
  Duration get delay => Duration(milliseconds: fast ? 350 : 1050);
  bool contains(String? player) => levels.containsKey(player);
  void clear() {
    levels.clear();
    fast = false;
  }

  /// Commit atomically. Never evict a human, including an offline human.
  void assign(List<String?> seats, List<Difficulty?> choices, bool quick) {
    if (choices.length != 4 || choices.whereType<Difficulty>().length > 3) {
      throw const FormatException();
    }
    final next = List<String?>.of(seats);
    final updated = <String, Difficulty>{};
    const names = ['小荷', '青竹', '秋月', '春风'];
    for (var i = 0; i < 4; i++) {
      final current = seats[i], level = choices[i];
      if (current != null && !contains(current)) {
        if (level != null) throw const FormatException();
        continue;
      }
      if (level == null) {
        next[i] = null;
        continue;
      }
      var name = current ?? 'AI·${names[i]}';
      var suffix = 0;
      while (current == null &&
          (seats.contains(name) || updated.containsKey(name))) {
        name = 'AI·${++suffix}号';
      }
      updated[name] = level;
      next[i] = name;
    }
    seats.setAll(0, next);
    levels
      ..clear()
      ..addAll(updated);
    fast = quick;
  }

  Map<String, dynamic> get json => {
    for (final e in levels.entries) e.key: e.value.name,
  };
  void sync(Map<String, dynamic> bots, bool quick) {
    levels
      ..clear()
      ..addAll(bots.map((k, v) => MapEntry(k, Difficulty.values.byName(v))));
    fast = quick;
  }
}

/// A deterministic opponent. The only information source is its own GameView.
List<int>? chooseMove(GameView v, Difficulty difficulty) {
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
