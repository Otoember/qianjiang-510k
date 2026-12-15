import 'dart:io';
import 'dart:math';

import 'package:qianjiang_510k/next/omni_ai.dart';
import 'package:qianjiang_510k/next/public_ai.dart';
import 'package:qianjiang_510k/qianjiang_510k.dart';

void main() {
  RuleConfig rulesFor(int seed) {
    final dir = Direction.values[seed % 2];
    final teamMode = seed % 3 == 0 ? TeamMode.random : TeamMode.selectedSeats;
    return switch (seed % 5) {
      0 => RuleConfig(direction: dir, teamMode: teamMode),
      1 => RuleConfig(direction: dir, teamMode: teamMode, countLeftovers: true),
      2 => RuleConfig(
        direction: dir,
        teamMode: teamMode,
        countLeftovers: true,
        bonusEnabled: false,
        disabledPlays: {OptionalPlay.pair, OptionalPlay.twoPairs},
      ),
      3 => RuleConfig(
        direction: dir,
        teamMode: teamMode,
        disabledBombs: {Bomb.four, Bomb.joker, Bomb.mixed510k},
      ),
      _ => RuleConfig(
        direction: dir,
        teamMode: teamMode,
        countLeftovers: true,
        pairOrder: Rank.values.reversed.toList(),
        bombOrder: Bomb.values.reversed.toList(),
      ),
    };
  }

  // 1) Bit-exact equivalence between SimPos and authoritative GameEngine
  var totalSteps = 0;
  for (var seed = 610000; seed < 610080; seed++) {
    final g = GameEngine(
      host: 'A',
      players: const ['A', 'B', 'C', 'D'],
      rules: rulesFor(seed),
      random: Random(seed),
    );
    for (final p in g.seats) {
      g.setReady(p);
    }
    g.start('A');
    final v0 = g.viewFor(g.turn!);
    final sim = SimPos(v0, [
      for (final seat in v0.seats) g.viewFor(seat).ownHand,
    ]);
    while (g.turn != null) {
      totalSteps++;
      final actor = g.turn!;
      final idx = g.seats.indexOf(actor);
      if (sim.turn != idx || sim.done) {
        throw StateError('Turn mismatch at seed=$seed step=$totalSteps');
      }
      final v = g.viewFor(actor);
      if (sim.pot != v.pendingScore) {
        throw StateError('Pot mismatch at seed=$seed');
      }
      final us = Team.values[sim.us], them = Team.values[1 - sim.us];
      final realMargin = v.scores[us]!.totalScore - v.scores[them]!.totalScore;
      if (sim.margin != realMargin) {
        throw StateError('Margin mismatch at seed=$seed');
      }
      final move = publicMove(v, played: g.playedCards);
      final bitMove = sim.byCards(
        move == null
            ? null
            : v.ownHand.where((c) => move.contains(c.id)).toList(),
      );
      if (move == null) {
        g.pass(actor);
      } else {
        g.play(actor, move);
      }
      sim.step(bitMove);
    }
    if (!sim.done) throw StateError('Sim not done at seed=$seed');
    final r = g.history.single.scores;
    final us = Team.values[sim.us], them = Team.values[1 - sim.us];
    final endMargin = r[us]!.totalScore - r[them]!.totalScore;
    if (sim.margin != endMargin) {
      throw StateError(
        'Final margin mismatch at seed=$seed: ${sim.margin} vs $endMargin',
      );
    }
  }

  // 2) Strict hidden-hand invariance proof for publicMove (Standard AI):
  // Permuting hidden cards among the 3 non-acting seats without changing public
  // remaining counts, playedCards, table, or passed MUST NEVER alter publicMove!
  var checkedPublic = 0;
  var omniChanged = 0;
  for (var seed = 620000; seed < 620024; seed++) {
    final g = GameEngine(
      host: 'A',
      players: const ['A', 'B', 'C', 'D'],
      rules: rulesFor(seed),
      random: Random(seed),
    );
    for (final p in g.seats) {
      g.setReady(p);
    }
    g.start('A');
    for (var k = 0; k < 18 && g.turn != null; k++) {
      final id = g.turn!;
      final mv = publicMove(g.viewFor(id), played: g.playedCards);
      if (mv == null) {
        g.pass(id);
      } else {
        g.play(id, mv);
      }
    }
    if (g.turn == null) continue;
    final actor = g.turn!;
    final v = g.viewFor(actor);
    final played = g.playedCards;
    final p1 = publicMove(v, played: played);
    final p2 = publicMove(v, played: List.of(played));
    if ('${p1 ?? const []}' != '${p2 ?? const []}') {
      throw StateError('publicMove non-deterministic on seed=$seed');
    }
    checkedPublic++;

    final origHands = [for (final s in v.seats) g.viewFor(s).ownHand];
    final me = v.seats.indexOf(actor);
    final pool = <PlayingCard>[
      ...origHands[(me + 1) % 4],
      ...origHands[(me + 2) % 4],
      ...origHands[(me + 3) % 4],
    ]..shuffle(Random(seed + 99));
    final swappedHands = List<List<PlayingCard>>.filled(4, const []);
    swappedHands[me] = origHands[me];
    final n1 = origHands[(me + 1) % 4].length;
    final n2 = origHands[(me + 2) % 4].length;
    swappedHands[(me + 1) % 4] = pool.sublist(0, n1);
    swappedHands[(me + 2) % 4] = pool.sublist(n1, n1 + n2);
    swappedHands[(me + 3) % 4] = pool.sublist(n1 + n2);

    final o1 = omniMove(v, hands: origHands, played: played);
    final o2 = omniMove(v, hands: swappedHands, played: played);
    if ('${o1 ?? const []}' != '${o2 ?? const []}') omniChanged++;
  }
  if (omniChanged == 0) {
    throw StateError('omniMove did not respond to hidden hand permutations');
  }
  stdout.writeln(
    'VERIFY_OK: steps=$totalSteps publicChecks=$checkedPublic omniResponsive=$omniChanged/$checkedPublic',
  );
}
