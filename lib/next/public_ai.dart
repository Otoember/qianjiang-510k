// Next-generation strictly fair public-information ("标准") AI engine.
// Uses ONLY GameView + public playedCards (zero access to hidden hands).
// Combines public card counting, current-trick pass belief filtering,
// exact 1v1 card deduction, PIMC endgame alpha-beta solving, and bitmask
// tactical + public-policy rollouts.
import 'dart:math' as math;

import '../qianjiang_510k.dart';
import 'omni_ai.dart'
    show
        BitMove,
        ExactEndgameSolver,
        HandPlan,
        SimPos,
        equityFuture,
        isTopPublic,
        preserveSuitedOrder,
        quiesce,
        rankCounts;

const _inf = 100000000;

class _PassSignal {
  final int seat;
  final Play against;
  final bool highStakes;
  const _PassSignal(this.seat, this.against, this.highStakes);
}

/// Extract every enemy pass observed in the current trick from public `v.table`
/// and `v.passed` (100% public state).
List<_PassSignal> _extractTrickPasses(GameView v) {
  if (v.table.isEmpty) return const [];
  final signals = <_PassSignal>[];
  final step = v.rules.direction.step;
  final nSeats = v.seats.length;

  void recordBetween(int fromSeat, int toSeat, Play activePlay, bool highPot) {
    var cur = (fromSeat + step) % nSeats;
    var guard = 0;
    while (cur != toSeat && guard++ < 4) {
      final rem = v.remaining[v.seats[cur]]!;
      // Only seats still holding cards could have passed; if cur is on the
      // opposite team of fromSeat, passing against an enemy play carries signal!
      if (rem > 0 && (cur % 2) != (fromSeat % 2)) {
        signals.add(_PassSignal(cur, activePlay, highPot));
      }
      cur = (cur + step) % nSeats;
    }
  }

  for (var i = 0; i + 1 < v.table.length; i++) {
    final curPlay = v.table[i];
    final nextPlay = v.table[i + 1];
    final sFrom = v.seats.indexOf(curPlay.player);
    final sTo = v.seats.indexOf(nextPlay.player);
    recordBetween(sFrom, sTo, curPlay.play, v.pendingScore >= 15);
  }
  final lastTp = v.table.last;
  final sLast = v.seats.indexOf(lastTp.player);
  final sNow = v.seats.indexOf(v.player);
  recordBetween(sLast, sNow, lastTp.play, v.pendingScore >= 15);
  for (final pid in v.passed) {
    final idx = v.seats.indexOf(pid);
    if (idx >= 0 && (idx % 2) != (sLast % 2)) {
      if (!signals.any(
        (x) => x.seat == idx && identical(x.against, lastTp.play),
      )) {
        signals.add(_PassSignal(idx, lastTp.play, v.pendingScore >= 15));
      }
    }
  }
  return signals;
}

/// Fast rank-histogram penalty measuring how implausible a sampled 4-hand deal
/// is given observed enemy passes in the current trick.
int _violationScore(
  List<List<PlayingCard>> hands,
  List<_PassSignal> signals,
  RuleConfig rules,
) {
  if (signals.isEmpty) return 0;
  var penalty = 0;
  for (final sig in signals) {
    final cards = hands[sig.seat];
    if (cards.isEmpty) continue;
    final p = sig.against;
    final counts = rankCounts(cards);
    // If player could have finished in 1 move over enemy's play, they would NEVER pass!
    final out = Play.recognize(cards);
    if (out != null && out.beats(p, rules)) {
      penalty += 50;
      continue;
    }
    if (p.bomb == null && p.rank != null) {
      final order = p.pattern == Pattern.pair ? rules.pairOrder : Rank.values;
      final need = switch (p.pattern) {
        Pattern.single => 1,
        Pattern.pair || Pattern.pairRun => 2,
        _ => 3,
      };
      final base = order.indexOf(p.rank!);
      for (var i = base + 1; i + p.groups <= order.length; i++) {
        if (p.pattern == Pattern.pairRun && p.groups == 2 && i > base + 1) {
          break;
        }
        if (p.groups > 1 && !order[i + p.groups - 1].canRun) break;
        var clean = true;
        for (var j = 0; j < p.groups; j++) {
          final cnt = counts[order[i + j].index];
          // A clean non-bomb-splitting natural reply (exact size or spare non-bomb)
          if (cnt < need || cnt >= 4) {
            clean = false;
            break;
          }
        }
        if (clean) {
          penalty += sig.highStakes
              ? 8
              : (cntMatches(counts, order[i], need) ? 4 : 2);
          break;
        }
      }
    }
    if (sig.highStakes && cards.length <= 8) {
      final hasFour = counts.any((n) => n == 4);
      final has510k =
          counts[Rank.five.index] > 0 &&
          counts[Rank.ten.index] > 0 &&
          counts[Rank.king.index] > 0;
      if (hasFour &&
          Play.recognize(
                [
                  for (final c in cards)
                    if (counts[c.rank.index] == 4) c,
                ].take(4).toList(),
              )?.beats(p, rules) ==
              true) {
        penalty += 5;
      } else if (has510k && p.bomb == null) {
        penalty += 4;
      }
    }
  }
  return penalty;
}

bool cntMatches(List<int> counts, Rank r, int need) => counts[r.index] == need;

List<List<List<PlayingCard>>> _sampleDeterminizations(
  GameView v,
  List<PlayingCard> unseen,
  int me,
  int countSamples,
  List<_PassSignal> signals,
) {
  final c1 = v.remaining[v.seats[(me + 1) % 4]]!;
  final c2 = v.remaining[v.seats[(me + 2) % 4]]!;
  final c3 = v.remaining[v.seats[(me + 3) % 4]]!;
  if (c1 + c2 + c3 != unseen.length) {
    throw StateError('Public card count mismatch');
  }
  final activeOthers = (c1 > 0 ? 1 : 0) + (c2 > 0 ? 1 : 0) + (c3 > 0 ? 1 : 0);
  if (activeOthers <= 1) {
    // 100% deterministic deduction! All unseen cards belong to the lone active seat!
    final exact = List.generate(4, (_) => <PlayingCard>[]);
    exact[me] = v.ownHand;
    exact[(me + 1) % 4] = unseen.sublist(0, c1);
    exact[(me + 2) % 4] = unseen.sublist(c1, c1 + c2);
    exact[(me + 3) % 4] = unseen.sublist(c1 + c2);
    return [exact];
  }

  final rng = math.Random(
    v.game * 977 +
        v.trick * 37 +
        me * 13 +
        unseen.length * 7 +
        v.table.length * 3,
  );
  final pool = List<PlayingCard>.of(unseen);
  final result = <List<List<PlayingCard>>>[];
  final tries = signals.isEmpty ? 1 : 4;

  for (var s = 0; s < countSamples; s++) {
    List<List<PlayingCard>>? bestDeal;
    var bestPen = 1 << 30;
    for (var t = 0; t < tries; t++) {
      pool.shuffle(rng);
      final hands = List.generate(4, (_) => <PlayingCard>[]);
      hands[me] = v.ownHand;
      hands[(me + 1) % 4] = pool.sublist(0, c1);
      hands[(me + 2) % 4] = pool.sublist(c1, c1 + c2);
      hands[(me + 3) % 4] = pool.sublist(c1 + c2);
      final pen = _violationScore(hands, signals, v.rules);
      if (pen < bestPen) {
        bestPen = pen;
        bestDeal = hands;
        if (pen == 0) break;
      }
    }
    result.add(bestDeal!);
  }
  return result;
}

/// Public-policy tactical trick evaluation: simulates the current trick to
/// completion under multiple realistic public-information response styles,
/// applies deterministic quiescence, and evaluates via `equityFuture` + rollout.
double _evalPublicSample(SimPos root, BitMove? action, int left) {
  const rolloutStyles = [
    [6, 6, 6, 6],
    [7, 6, 7, 6],
    [6, 1, 6, 2],
    [1, 2, 1, 2],
  ];
  // 1) Tactical current-trick outcome + equityFuture
  var tacSum = 0.0;
  const trickStyles = [6, 7, 1, 2];
  for (final st in trickStyles) {
    final q = SimPos.copy(root)..step(action);
    while (!q.done && q.table != null) {
      q.step(q.policy(st));
    }
    if (!q.done) quiesce(q);
    final eq = q.margin + (q.done ? 0.0 : equityFuture(q));
    tacSum += eq.clamp(-160.0, 160.0);
  }
  final tactical = tacSum / trickStyles.length;

  // 2) Full-game public-policy rollouts (captures finish bonus & multi-trick flow)
  var rollSum = 0.0;
  for (final st in rolloutStyles) {
    final s = SimPos.copy(root)..step(action);
    while (!s.done) {
      final role = ((s.turn - root.turn) * s.rules.direction.step) & 3;
      s.step(s.policy(st[role]));
    }
    rollSum += s.margin.clamp(-145, 145) + 24.0 * s.margin.sign;
  }
  final global = rollSum / rolloutStyles.length;
  final wTac = left <= 24 ? 0.42 : 0.62;
  return wTac * tactical + (1.0 - wTac) * global;
}

/// Strictly Fair Public-Information ("标准") AI Entry Point.
List<int>? publicMove(GameView v, {List<PlayingCard> played = const []}) {
  if (v.turn != v.player || v.phase != Phase.playing) {
    throw StateError('Not the acting player');
  }
  final hand = v.ownHand, rules = v.rules;
  final last = v.table.lastOrNull;
  final orderedHand = preserveSuitedOrder(hand);
  final options = legalShapes(orderedHand, rules, last?.play);
  if (options.isEmpty) return null;
  List<int> ids(List<PlayingCard> cards) => [for (final c in cards) c.id];

  final seen = {...hand, ...played};
  final unseen = Deck.cards.where((c) => !seen.contains(c)).toList();
  final left = hand.length + unseen.length;

  final seat = v.seats.indexOf(v.player);
  final c1 = v.remaining[v.seats[(seat + 1) % 4]]!;
  final c2 = v.remaining[v.seats[(seat + 2) % 4]]!;
  final c3 = v.remaining[v.seats[(seat + 3) % 4]]!;
  final activeOthers = (c1 > 0 ? 1 : 0) + (c2 > 0 ? 1 : 0) + (c3 > 0 ? 1 : 0);

  // If 1v1 exact deduction is available and <= 18 cards remain, solve EXACTLY!
  if (activeOthers == 1 && left <= 18) {
    final exactHands = _sampleDeterminizations(
      v,
      unseen,
      seat,
      1,
      const [],
    ).single;
    final rootPos = SimPos(v, exactHands);
    final solver = ExactEndgameSolver(16000);
    final entries = <List<PlayingCard>?>[
      ...options.values,
      if (!v.freeLead) null,
    ];
    var bestExact = -_inf;
    List<PlayingCard>? exactChoice;
    try {
      for (final cards in entries) {
        final score = solver.exact(
          SimPos.copy(rootPos)..step(rootPos.byCards(cards)),
          bestExact,
          _inf,
        );
        if (score > bestExact) {
          bestExact = score;
          exactChoice = cards;
        }
      }
      return exactChoice == null ? null : ids(exactChoice);
    } catch (_) {
      // Fall through cleanly if node cap exceeded.
    }
  }

  final all = options.values.first;
  if (all.length == hand.length && left > 14) return ids(all);

  String at(int offset) => v.seats[(seat + rules.direction.step * offset) % 4];
  final mate = at(2);
  final teammateLeads = last?.player == mate;
  final enemies = [
    for (final i in [1, 3])
      if (v.remaining[at(i)]! > 0) v.remaining[at(i)]!,
  ];
  final danger = enemies.reduce(math.min);
  final pot = v.pendingScore;
  final mateRem = v.remaining[mate]!;

  final unknown = rankCounts(Deck.cards);
  for (final c in [...hand, ...played]) {
    unknown[c.rank.index]--;
  }
  final counts = rankCounts(hand);
  final plan = HandPlan();
  final leads = plan.turns(counts);
  final closing = leads <= 3;
  final contested = pot >= 15 || danger <= 3;
  final threat = last != null && enemies.contains(last.cards.length);
  final mateSafe =
      teammateLeads &&
      (last!.play.bomb != null || isTopPublic(last.play, unknown, rules));

  if (left > 14 && teammateLeads && !threat && !closing) return null;

  final earlyLowPot = played.length < 36 && pot < 10 && !threat;
  final mateLikelyFinish = mateRem > 0 && mateRem <= 2;
  final conserve =
      left > 14 && !closing && danger > 4 && !threat && !mateLikelyFinish;
  final cheapTrick = conserve && pot < 10;
  final bigJokers = Rank.bigJoker.index, smallJokers = Rank.smallJoker.index;
  int sets510k(List<int> n) => math.min(
    n[Rank.five.index],
    math.min(n[Rank.ten.index], n[Rank.king.index]),
  );
  final sets = sets510k(counts);
  final jokerBombs = math.min(counts[bigJokers], counts[smallJokers]);
  final hasSpare =
      counts.where((n) => n >= 4).length +
          (jokerBombs > 0 ? 1 : 0) +
          (sets == 0 ? 0 : sets510k([for (final n in counts) n >= 4 ? 0 : n])) >
      1;
  final lowLead =
      cheapTrick &&
      v.freeLead &&
      Rank.values
          .take(Rank.king.index)
          .any(
            (r) =>
                counts[r.index] > 0 &&
                counts[r.index] < 4 &&
                (sets == 0 || r != Rank.five && r != Rank.ten),
          );

  final possibleBombs = unseen.length <= 24
      ? legalShapes(unseen, rules).entries
            .where(
              (e) =>
                  e.key.bomb != null &&
                  e.value.length <= enemies.reduce(math.max),
            )
            .map((e) => e.key)
            .toList()
      : null;
  bool safePublic(Play p) =>
      possibleBombs != null &&
      !possibleBombs.any((b) => b.beats(p, rules)) &&
      (p.bomb != null || isTopPublic(p, unknown, rules));

  var bestHeuristic = v.freeLead ? double.negativeInfinity : 0.0;
  List<PlayingCard>? heuristicChoice;
  final candidates = <List<PlayingCard>?, double>{if (!v.freeLead) null: 0};

  for (final MapEntry(key: p, value: cards) in options.entries) {
    final bomb = p.bomb;
    final gain = rules.bonus(bomb);
    if (cheapTrick && (!v.freeLead || lowLead) && bomb != null) continue;
    if (earlyLowPot &&
        bomb != null &&
        cards.length < hand.length &&
        (!v.freeLead || lowLead || hand.length > 6)) {
      continue;
    }
    final length = cards.length;
    final rank = p.rank == null
        ? 0
        : p.pattern == Pattern.pair
        ? rules.pairOrder.indexOf(p.rank!)
        : p.rank!.index;
    final cost = cards.fold<int>(0, (a, c) => a + c.points);
    final rest = List<int>.of(counts);
    for (final c in cards) {
      rest[c.rank.index]--;
    }
    final turns = plan.turns(rest);
    final top = isTopPublic(p, unknown, rules);
    final trump = bomb != null;
    final strength = rules.bombOrder.indexOf(bomb ?? Bomb.four);
    final strong = top || trump || rank >= 11;
    final secure = safePublic(p);
    final cash = trump && cost >= 25;

    if (conserve &&
        pot == 10 &&
        trump &&
        hand.length >= 14 &&
        (!hasSpare || gain > 0) &&
        !(secure && cash)) {
      continue;
    }

    final near = turns == 1;
    final urgency = threat || danger <= 2;
    var score = 21.5 * (leads - turns) + length * 3.1 + gain * .95;
    var broken = false;
    for (var r = 0; r < rest.length; r++) {
      if (rest[r] == 0 || rest[r] == counts[r]) continue;
      if (counts[r] >= 4) {
        broken = true;
        score -= 66;
        if (counts[r] >= 6) {
          score -= rules.bonus(
            [Bomb.six, Bomb.seven, Bomb.eight][counts[r] - 6],
          );
        }
      } else {
        score -= counts[r] == 3 ? 12 : 7;
      }
    }
    if (counts[Rank.smallJoker.index] == 2 &&
        counts[Rank.bigJoker.index] == 2 &&
        bomb != Bomb.fourJokers &&
        (rest[Rank.smallJoker.index] < 2 || rest[Rank.bigJoker.index] < 2)) {
      score -= rules.fourJokersBonus + 75;
    }
    final spentJokers =
        bomb != Bomb.joker &&
        bomb != Bomb.fourJokers &&
        math.min(rest[bigJokers], rest[smallJokers]) < jokerBombs;
    final spentSet =
        cost > 0 && sets510k(rest) < sets && !(trump && p.rank == null);
    if (conserve && !trump && (spentJokers || spentSet)) {
      score -= spentJokers ? 48 : 24;
    }
    if (near) score += strong ? 56 : 18;
    if (secure) score += cost * 2.1 + (near ? 85 : 14);
    if (cash && !secure) score -= 28;

    if (v.freeLead) {
      score -= rank * 1.55;
      if (!strong) score -= cost * 1.55;
      if (length >= 4 && !trump) score += 11;
      if (trump && gain == 0) score -= closing ? 15 : 64;
      if (top && !closing) score -= 11;
      // Assist partner who is down to 1 or 2 cards using public remaining count!
      if (!trump &&
          !broken &&
          mateRem > 0 &&
          mateRem <= 2 &&
          length == mateRem) {
        score += (v.remaining[at(1)] == 0 ? 48 : 26) - rank * 1.1;
      }
      if (gain > 0 && !closing && danger > 6 && !mateLikelyFinish) {
        score -= gain * .95 + 48;
      }
      if (enemies.contains(length) && !strong) score -= 85;
      if (near && !strong) score -= 18;
      if (near && strong) score += 35;
    } else {
      if (teammateLeads) {
        if (left > 14 &&
            (mateSafe || (!near && !threat) || (hand.length > 8 && !threat))) {
          continue;
        }
        score -= 60;
      }
      if (urgency) score += strong ? 56 : 17;
      if (trump) {
        score -= 62 + strength * 3;
        score += pot * 2.25;
        if (gain > 0 &&
            !closing &&
            danger > 6 &&
            pot < 20 &&
            !mateLikelyFinish) {
          score -= gain * .95;
        }
        if (cost > 0 && strength <= 1) score -= 10;
        if (closing) score += 22;
        if (mateLikelyFinish && pot >= 10) score += 12;
      } else {
        score += contested ? rank * 1.25 : -rank * .62;
        score += top && contested ? 12 : 0;
        if (!strong) score -= cost * 1.6;
        if (strong && pot > 0) score += pot * .6;
      }
    }

    if (conserve) {
      if (trump && !v.freeLead) {
        if (pot >= 15 && !broken) {
          score += secure ? 42 : 18;
        } else if (pot == 10) {
          score -= 18 + strength * 3;
        }
      }
      if (pot < 10 && !trump && rank >= Rank.ace.index) {
        score -= (rank - 10) * 9 + (top ? 9 : 0);
      }
    }
    if (length == hand.length) score += 250;
    if (cheapTrick && (!v.freeLead || lowLead) && (broken || spentJokers)) {
      continue;
    }

    candidates[cards] = score;
    if (score > bestHeuristic) {
      bestHeuristic = score;
      heuristicChoice = cards;
    }
  }

  if (candidates.length <= 1) {
    final only = candidates.keys.firstOrNull;
    return only == null ? null : ids(only);
  }

  // Skip noisy 80-card uniform shuffles on empty opening pots; start PIMC as
  // soon as <= 72 cards remain or any points/threats are in play!
  final doSearch =
      left <= 72 || pot >= 10 || closing || danger <= 5 || activeOthers <= 2;
  if (!doSearch) {
    return heuristicChoice == null ? null : ids(heuristicChoice);
  }

  final ordered = candidates.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  final cap = left <= 32 ? 6 : 5;
  final shortlist = ordered.take(cap).toList();
  if (!v.freeLead &&
      candidates.containsKey(null) &&
      !shortlist.any((e) => e.key == null)) {
    shortlist.add(MapEntry(null, candidates[null]!));
  }

  final signals = _extractTrickPasses(v);
  final nSamples = activeOthers == 1
      ? 1
      : left <= 20
      ? 8
      : left <= 48
      ? 7
      : 5;
  final samples = _sampleDeterminizations(v, unseen, seat, nSamples, signals);
  final totals = List<double>.filled(shortlist.length, 0.0);

  for (final sampleHands in samples) {
    final rootPos = SimPos(v, sampleHands);
    var solvedThisSample = false;
    if (left <= 14) {
      final solver = ExactEndgameSolver(2200);
      final exactScores = List<int>.filled(shortlist.length, 0);
      try {
        for (var i = 0; i < shortlist.length; i++) {
          exactScores[i] = solver.exact(
            SimPos.copy(rootPos)..step(rootPos.byCards(shortlist[i].key)),
            -_inf,
            _inf,
          );
        }
        for (var i = 0; i < shortlist.length; i++) {
          final d = exactScores[i];
          totals[i] += d.clamp(-150, 150) + 24.0 * d.sign;
        }
        solvedThisSample = true;
      } catch (_) {
        solvedThisSample = false;
      }
    }
    if (!solvedThisSample) {
      for (var i = 0; i < shortlist.length; i++) {
        final m = rootPos.byCards(shortlist[i].key);
        totals[i] += _evalPublicSample(rootPos, m, left);
      }
    }
  }

  var bestVal = -1e9;
  List<PlayingCard>? finalChoice;
  final priorScale = activeOthers == 1
      ? 0.12
      : left <= 24
      ? 0.14
      : 0.24;
  for (var i = 0; i < shortlist.length; i++) {
    final prior = (shortlist[i].value - ordered.first.value).clamp(-130, 0);
    final val = totals[i] / samples.length + prior * priorScale;
    if (val > bestVal) {
      bestVal = val;
      finalChoice = shortlist[i].key;
    }
  }
  return finalChoice == null ? null : ids(finalChoice);
}
