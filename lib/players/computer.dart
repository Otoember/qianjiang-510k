import '../next/omni_ai.dart';
import '../next/public_ai.dart';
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
  final _plans = <(String, String), TeamPlan>{};
  bool fast = false;
  Duration get delay => Duration(milliseconds: fast ? 350 : 1050);
  bool contains(String? player) => levels.containsKey(player);

  /// Only the host may plan a hard bot's turn using the live seat order.
  /// The four hands stay in this call and never enter a player snapshot.
  List<int>? decide(GameEngine game) {
    final id = game.turn!;
    final level = levels[id];
    if (level == null) throw StateError('Not a computer seat');
    final view = game.viewFor(id);
    if (level == Difficulty.easy) return chooseMove(view, level);
    if (level == Difficulty.normal) {
      return publicMove(view, played: game.playedCards);
    }
    final team = view.seats.indexOf(id) % 2;
    final a = view.seats[team], b = view.seats[team + 2];
    final paired = levels[a] == Difficulty.hard && levels[b] == Difficulty.hard;
    return omniMove(
      view,
      played: game.playedCards,
      teamPlan: paired
          ? _plans.putIfAbsent((a, b), () => TeamPlan(a, b))
          : null,
      hands: [
        for (final seat in view.seats)
          seat == id ? view.ownHand : game.viewFor(seat).ownHand,
      ],
    );
  }

  void clear() {
    _plans.clear();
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
    _plans.clear();
    levels
      ..clear()
      ..addAll(updated);
    fast = quick;
  }

  Map<String, dynamic> get json => {
    for (final e in levels.entries) e.key: e.value.name,
  };
  void sync(Map<String, dynamic> bots, bool quick) {
    _plans.clear();
    levels
      ..clear()
      ..addAll(bots.map((k, v) => MapEntry(k, Difficulty.values.byName(v))));
    fast = quick;
  }
}

/// Single-seat decisions also work without the host's public play history.
List<int>? chooseMove(GameView v, Difficulty difficulty) {
  if (v.turn != v.player || v.phase != Phase.playing) {
    throw StateError('Not the acting player');
  }
  if (difficulty != Difficulty.easy) return publicMove(v);
  final options = suggestions(v);
  if (options.isEmpty) return null;
  List<int> ids(List<PlayingCard> cards) => [for (final c in cards) c.id];
  final first = options.first;
  if (first.length == v.ownHand.length) return ids(first);
  final rp = RuleProfile(v.rules);
  bool intact(PlayingCard card) {
    final c = v.ownHand.where((x) => x.rank == card.rank).length;
    return c < 4 || !rp.hasOrdinaryBombUpTo(c);
  }

  // Beginners lead small, avoid covering a partner and take simple replies.
  if (v.freeLead) {
    final singles = options.where((x) => x.length == 1).toList();
    if (v.rules.countLeftovers) {
      final safeZeroPt = singles.where(
        (x) => x.first.points == 0 && intact(x.first),
      );
      if (safeZeroPt.isNotEmpty) return ids(safeZeroPt.first);
    }
    return ids(
      singles.firstWhere((x) => intact(x.first), orElse: () => singles.first),
    );
  }
  final me = v.seats.indexOf(v.player);
  final partner = v.seats[(me + 2) % 4];
  if (v.table.lastOrNull?.player == partner) return null;
  final enemiesSafe = [1, 3].every((step) {
    final n = v.remaining[v.seats[(me + step) % 4]]!;
    return n == 0 || n > 4;
  });
  final firstPlay = Play.legal(first, v.rules);
  if (v.pendingScore < 10 &&
      v.ownHand.length > 8 &&
      firstPlay?.bomb != null &&
      enemiesSafe) {
    return null;
  }
  if (v.rules.countLeftovers &&
      v.pendingScore == 0 &&
      enemiesSafe &&
      firstPlay?.bomb == null &&
      first.fold<int>(0, (a, c) => a + c.points) >= 10 &&
      (firstPlay?.rank?.index ?? 12) < Rank.ace.index) {
    // Try a zero-point non-bomb reply if available instead of gifting a 10/K.
    final zeroPt = options.where(
      (x) =>
          Play.legal(x, v.rules)?.bomb == null &&
          x.every((c) => c.points == 0 && intact(c)),
    );
    return zeroPt.isEmpty ? null : ids(zeroPt.first);
  }
  return ids(first);
}
