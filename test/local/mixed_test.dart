import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:qianjiang_510k/qianjiang_510k.dart';

import 'table.dart';

/// Generate selections from literal face templates, without asking the
/// production recognizer or comparator which requests should succeed.
typedef Move = ({String kind, int rank, int tier, List<PlayingCard> cards});
const faces = '3456789TJQKA2xX';

List<Move> choices(GameView self, Move? lead) {
  final hand = <String, List<PlayingCard>>{};
  for (final c in self.ownHand) {
    (hand[faces[c.rank.index]] ??= []).add(c);
  }
  final moves = <Move>[];
  void offer(String kind, int rank, int tier, List<PlayingCard> cards) {
    if (lead != null) {
      if (tier < lead.tier) return;
      if (tier == lead.tier) {
        if (kind != lead.kind || rank <= lead.rank) return;
        if (kind == 'pair2' && rank != lead.rank + 1) return;
      }
    }
    moves.add((kind: kind, rank: rank, tier: tier, cards: cards));
  }

  const bySize = {4: 2, 5: 7, 6: 9, 7: 10, 8: 11};
  for (final entry in hand.entries) {
    final start = faces.indexOf(entry.key);
    for (var size = 1; size <= entry.value.length; size++) {
      offer(
        'same$size',
        start,
        bySize[size] ?? 0,
        entry.value.take(size).toList(),
      );
    }
    for (final n in [2, 3]) {
      if (entry.value.length < n) continue;
      for (final length in [2, 3]) {
        if (start + length > 12) continue;
        final run = faces.substring(start, start + length).split('');
        if (!run.every((r) => (hand[r]?.length ?? 0) >= n)) continue;
        offer(n == 2 ? 'pair$length' : 'triple$length', start, 0, [
          for (final r in run) ...hand[r]!.take(n),
        ]);
      }
    }
  }
  if (hand.containsKey('x') && hand.containsKey('X')) {
    offer('joker', 0, 3, [hand['x']!.first, hand['X']!.first]);
    if (hand['x']!.length + hand['X']!.length == 4) {
      offer('fourJokers', 0, 12, [...hand['x']!, ...hand['X']!]);
    }
  }
  const suits = {
    Suit.diamonds: 4,
    Suit.clubs: 5,
    Suit.hearts: 6,
    Suit.spades: 8,
  };
  for (final a in hand['5'] ?? const <PlayingCard>[]) {
    for (final b in hand['T'] ?? const <PlayingCard>[]) {
      for (final c in hand['K'] ?? const <PlayingCard>[]) {
        final suited = a.suit == b.suit && b.suit == c.suit;
        offer('510K', 0, suited ? suits[a.suit]! : 1, [a, b, c]);
      }
    }
  }
  return moves;
}

void runDeal(int seed, Set<String> seen) {
  final rng = Random(seed + 5000);
  final reverse = seed.isOdd;
  final t = LocalTable(
    random: Random(seed),
    rules: RuleConfig(
      teamMode: TeamMode.random,
      direction: reverse ? Direction.counterclockwise : Direction.clockwise,
    ),
  )..open();
  final v = t.current.view;
  final seats = v.seats;
  final teams = {
    seats[0]: Team.a,
    seats[2]: Team.a,
    seats[1]: Team.b,
    seats[3]: Team.b,
  };
  final order = reverse ? seats.reversed.toList() : seats.toList();
  final left = {for (final id in seats) id: 27};
  final finish = <String>[];
  final captured = {Team.a: 0, Team.b: 0};
  final bonuses = {Team.a: 0, Team.b: 0};
  final rewards = {Team.a: 0, Team.b: 0};
  final passed = <String>{};
  var pot = 0;
  var trick = 1;
  var turn = v.turn!;
  Move? high;
  String? leader;
  var ended = false;
  var actions = 0;
  while (!ended) {
    if (++actions > 432) fail('seed=$seed exceeded four actions per card');
    final actor = t[turn];
    final options = choices(actor.view, high);
    final oldSeat = order.indexOf(turn);
    final team = teams[turn]!;
    if (high != null && (options.isEmpty || rng.nextInt(4) == 0)) {
      actor.pass();
      passed.add(turn);
    } else {
      final move = options[rng.nextInt(options.length)];
      final ids = move.cards.map((c) => c.id).toList()..shuffle(rng);
      actor.play(ids);
      seen.add(move.kind);
      high = move;
      leader = turn;
      passed.clear();
      left[turn] = left[turn]! - ids.length;
      for (final c in move.cards) {
        pot += const {'5': 5, 'T': 10, 'K': 10}[faces[c.rank.index]] ?? 0;
      }
      bonuses[team] =
          bonuses[team]! +
          (const {9: 100, 10: 200, 11: 400, 12: 400}[move.tier] ?? 0);
    }
    final gone = left[turn] == 0;
    if (gone) {
      finish.add(turn);
      final partner = order[(oldSeat + 2) % 4];
      ended = finish.contains(partner);
      if (ended) {
        rewards[team] = finish.length == 2
            ? 50
            : finish.first == partner
            ? 20
            : 0;
      }
      turn = partner;
    } else {
      turn = [
        for (var offset = 1; offset <= 4; offset++)
          order[(oldSeat + offset) % 4],
      ].firstWhere((id) => left[id]! > 0);
    }
    final responders = left.keys.where((p) => p != leader && left[p]! > 0);
    if (gone || responders.every(passed.contains)) {
      final winner = teams[leader]!;
      captured[winner] = captured[winner]! + pot;
      pot = 0;
      high = null;
      leader = null;
      passed.clear();
      if (!ended) trick++;
    }
    final after = actor.view;
    expect(after.turn, ended ? null : turn);
    expect(after.finishOrder, finish);
    expect(after.passed, passed);
    expect(after.pendingScore, pot);
    expect(after.trick, trick);
    expect(after.freeLead, !ended && high == null);
    if (!ended) expect(after.remaining, left);
    for (final team in Team.values) {
      final score = after.scores[team]!;
      expect(
        (score.capturedScore, score.bombBonus, score.finishBonus),
        (captured[team], bonuses[team], rewards[team]),
      );
    }
  }
  final end = t[seats.first].view;
  expect(end.phase, Phase.ended);
  final a = captured[Team.a]! + bonuses[Team.a]! + rewards[Team.a]!;
  final b = captured[Team.b]! + bonuses[Team.b]! + rewards[Team.b]!;
  expect(end.cumulativeScores, {Team.a: a, Team.b: b});
  expect(
    end.matchOutcome,
    a == b
        ? Outcome.draw
        : a > b
        ? Outcome.teamA
        : Outcome.teamB,
  );
}

void main() {
  for (var first = 0; first < 100; first += 10) {
    final base = first;
    test('随机混合牌型完整四人对局，种子 $base 到 ${base + 9}', () {
      final seen = <String>{};
      for (var seed = base; seed < base + 10; seed++) {
        try {
          runDeal(seed, seen);
        } catch (e, stack) {
          Error.throwWithStackTrace(StateError('seed=$seed\n$e'), stack);
        }
      }
      expect(seen, containsAll(['same1', 'same2', 'same3', 'pair2', '510K']));
    });
  }
}
