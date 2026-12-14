import 'dart:math' as math;

import '../qianjiang_510k.dart';
import 'endgame.dart';
import '../core/game_engine/deal.dart';

List<int> _counts(Iterable<PlayingCard> cards) {
  final counts = List.filled(Rank.values.length, 0);
  for (final c in cards) {
    counts[c.rank.index]++;
  }
  return counts;
}

/// Estimate the fewest leads to shed a hand. Partition from the lowest rank:
/// either dispose of that rank together or combine it with adjacent ranks.
/// Suits affect trump strength, not whether a 510K can be played.
class _Plan {
  final _memo = <int, int>{};
  static const _limit = 1600;
  int turns(List<int> n) {
    var key = 0, groups = 0, first = -1;
    for (var i = 0; i < n.length; i++) {
      key = key * 9 + n[i];
      if (n[i] > 0) {
        groups++;
        if (first < 0) first = i;
      }
    }
    if (groups <= 1) return groups;
    final cached = _memo[key];
    if (cached != null) return cached;
    if (_memo.length >= _limit) return groups;
    final count = n[first];
    n[first] = 0;
    var best = 1 + turns(n);
    n[first] = count;
    if (first == Rank.five.index &&
        n[Rank.ten.index] > 0 &&
        n[Rank.king.index] > 0) {
      n[first]--;
      n[Rank.ten.index]--;
      n[Rank.king.index]--;
      best = math.min(best, 1 + turns(n));
      n[first]++;
      n[Rank.ten.index]++;
      n[Rank.king.index]++;
    }
    if (first == Rank.smallJoker.index && n.last == count) best = 1;
    for (var size = 2; size <= 3 && size <= count; size++) {
      var stop = first;
      while (stop <= Rank.ace.index && stop < first + 3 && n[stop] >= size) {
        n[stop++] -= size;
        if (stop - first >= 2) best = math.min(best, 1 + turns(n));
      }
      for (var i = first; i < stop; i++) {
        n[i] += size;
      }
    }
    _memo[key] = best;
    return best;
  }
}

// Preserve suited 510Ks when the same rank can be taken from a spare suit.
List<PlayingCard> _ordered(List<PlayingCard> hand) {
  final sets = [
    for (final suit in Suit.values)
      hand
              .where((c) => c.suit == suit && c.points > 0)
              .map((c) => c.rank)
              .toSet()
              .length ==
          3,
  ];
  bool reserved(PlayingCard c) => c.points > 0 && sets[c.suit!.index];
  return [...hand.where((c) => !reserved(c)), ...hand.where(reserved)];
}

/// Publicly unaccounted cards form an upper bound, not an opponent's hand.
bool _top(Play p, List<int> unknown, RuleConfig rules) {
  if (p.bomb != null) return false;
  final order = p.pattern == Pattern.pair ? rules.pairOrder : Rank.values;
  final size = switch (p.pattern) {
    Pattern.single => 1,
    Pattern.pair || Pattern.pairRun => 2,
    _ => 3,
  };
  final first = order.indexOf(p.rank!);
  for (var i = first + 1; i + p.groups <= order.length; i++) {
    if (p.pattern == Pattern.pairRun && p.groups == 2 && i > first + 1) break;
    if (p.groups > 1 && !order[i + p.groups - 1].canRun) break;
    var enough = true;
    for (var j = 0; j < p.groups; j++) {
      if (unknown[order[i + j].index] < size) {
        enough = false;
        break;
      }
    }
    if (enough) return false;
  }
  return true;
}

List<int>? advancedMove(
  GameView v, {
  List<PlayingCard>? partnerHand,
  List<List<PlayingCard>>? hands,
  List<PlayingCard> played = const [],
}) {
  if (v.turn != v.player || v.phase != Phase.playing) {
    throw StateError('Not the acting player');
  }
  final hand = v.ownHand, rules = v.rules;
  final last = v.table.lastOrNull;
  final options = legalShapes(_ordered(hand), rules, last?.play);
  if (options.isEmpty) return null;
  List<int> ids(List<PlayingCard> cards) => [for (final c in cards) c.id];
  final all = options.values.first;
  final tiny =
      hands != null && hands.fold<int>(0, (n, h) => n + h.length) <= 12;
  if (all.length == hand.length && !tiny) return ids(all);

  final seat = v.seats.indexOf(v.player);
  String at(int offset) => v.seats[(seat + rules.direction.step * offset) % 4];
  final mate = at(2);
  final teammateLeads = last?.player == mate;
  final enemies = [
    for (final i in [1, 3])
      if (v.remaining[at(i)]! > 0) v.remaining[at(i)]!,
  ];
  final danger = enemies.reduce(math.min);
  final pot = v.pendingScore;
  final mateCards =
      hands?[(seat + 2) % 4] ?? partnerHand ?? const <PlayingCard>[];
  final nextOpp = hands?[(seat + rules.direction.step) % 4];
  final farOpp = hands?[(seat - rules.direction.step) % 4];
  final rivals = hands == null
      ? null
      : [
          for (final cards in [nextOpp!, farOpp!])
            legalShapes(cards, rules).keys.toList(),
        ];
  final firstOut = nextOpp == null ? null : Play.recognize(nextOpp);
  final otherOut = farOpp == null ? null : Play.recognize(farOpp);
  bool beats(Play? reply, Play p) => reply != null && reply.beats(p, rules);
  bool canReply(int i, Play p) => rivals![i].any((x) => x.beats(p, rules));
  final mateOut = mateCards.isEmpty ? null : Play.recognize(mateCards);
  final canYield =
      mateOut != null &&
      last != null &&
      !v.passed.contains(mate) &&
      mateOut.beats(last.play, rules);
  final unknown = _counts(Deck.cards);
  for (final c in [...hand, ...mateCards, ...played]) {
    unknown[c.rank.index]--;
  }
  final counts = _counts(hand);
  final plan = _Plan();
  final leads = plan.turns(counts);
  final closing = leads <= 3;
  final contested = pot >= 15 || danger <= 3;
  final threat =
      last != null &&
      (hands == null
          ? enemies.contains(last.cards.length)
          : beats(firstOut, last.play) || beats(otherOut, last.play));
  final mateNext = v.remaining[at(1)] == 0;
  final mateSafe =
      teammateLeads &&
      (last!.play.bomb != null || _top(last.play, unknown, rules));
  // If a partner can run out, let them take the points and pass the lead back.
  if (!tiny &&
      canYield &&
      (mateNext || rivals != null && !canReply(0, last.play))) {
    return null;
  }
  if (!tiny && teammateLeads && !threat && !closing) return null;
  // A teammate who has already passed gets another turn only if we raise.
  final mateReplies = mateCards.isEmpty
      ? const <Play>[]
      : legalShapes(mateCards, rules).keys;
  final cover = mateReplies.where((p) => p.bomb != null).toList();
  final mateFinish =
      mateCards.isNotEmpty && plan.turns(_counts(mateCards)) <= 2;
  // A rollout is only one possible continuation. Do not offer it a chance
  // to burn a reserve for an empty trick unless the lead matters now.
  final conserve = !tiny && !closing && danger > 4 && !threat && !mateFinish;
  final cheapTrick = conserve && pot < 10;
  final bigJokers = Rank.bigJoker.index, smallJokers = Rank.smallJoker.index;
  int sets510k(List<int> n) => math.min(
    n[Rank.five.index],
    math.min(n[Rank.ten.index], n[Rank.king.index]),
  );
  final sets = sets510k(counts);
  final jokerBombs = math.min(counts[bigJokers], counts[smallJokers]);
  // Don't count a 510K made from a four-of-a-kind twice, or a
  // four-joker bomb as two independent reserves.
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
  final mateCanTake =
      last != null &&
      !teammateLeads &&
      !v.passed.contains(mate) &&
      mateReplies.any(
        (p) =>
            p.beats(last.play, rules) &&
            (p.bomb != null || _top(p, unknown, rules)),
      );
  // Any combination of unseen cards is an upper bound. Even if one rival
  // held all of them, a play above that ceiling would still collect the pot.
  final seen = {...hand, ...mateCards, ...played};
  final unseen = Deck.cards.where((c) => !seen.contains(c)).toList();
  final possibleBombs = hands == null && unseen.length <= 24
      ? legalShapes(unseen, rules).entries
            .where(
              (e) =>
                  e.key.bomb != null &&
                  e.value.length <= enemies.reduce(math.max),
            )
            .map((e) => e.key)
            .toList()
      : null;
  bool safe(Play p) => rivals != null
      ? !canReply(0, p) && !canReply(1, p)
      : possibleBombs != null &&
            !possibleBombs.any((b) => b.beats(p, rules)) &&
            (p.bomb != null || _top(p, unknown, rules));

  var best = v.freeLead ? double.negativeInfinity : 0.0;
  List<PlayingCard>? choice;
  final left = unseen.length + hand.length + mateCards.length;
  final search =
      tiny ||
      !teammateLeads && (hands != null || partnerHand != null && left <= 30);
  final candidates = <List<PlayingCard>?, double>{if (!v.freeLead) null: 0};
  for (final MapEntry(key: p, value: cards) in options.entries) {
    final bomb = p.bomb;
    final gain = rules.bonus(bomb);
    // On lead enforce the reserve only if a natural lower lead exists.
    if (cheapTrick && (!v.freeLead || lowLead) && bomb != null) continue;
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
    final top = _top(p, unknown, rules);
    final trump = bomb != null;
    final strength = rules.bombOrder.indexOf(bomb ?? Bomb.four);
    final feed = mateOut != null && mateOut.beats(p, rules);
    final supported =
        feed ||
        v.freeLead &&
            mateReplies.any(
              (reply) => reply.beats(p, rules) && _top(reply, unknown, rules),
            );
    final strong = top || trump || rank >= 11;
    final backed = trump && cover.any((b) => b.beats(p, rules));
    final secure = safe(p);
    final cash = trump && cost >= 25;
    // Avoid paying the last trump or a premium bomb for a lone ten or
    // king early on. A guaranteed bank of the 510K itself is profitable.
    if (conserve &&
        pot == 10 &&
        trump &&
        hand.length >= 14 &&
        (!hasSpare ||
            gain > 0 ||
            (cash && rivals != null && !secure && !backed)) &&
        !(secure && cash)) {
      continue;
    }
    final near = turns == 1;
    final urgency = threat || danger <= 2;
    // Passing is a real candidate. Prefer keeping a coherent exit route
    // instead of breaking up a pair or a bomb to win an empty trick.
    double score = 21.0 * (leads - turns) + length * 3 + gain * .95;
    var broken = false;
    for (var r = 0; r < rest.length; r++) {
      if (rest[r] == 0 || rest[r] == counts[r]) continue;
      if (counts[r] >= 4) {
        broken = true;
        score -= 65;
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
      score -= spentJokers ? 48 : 23;
    }
    if (near) score += strong ? 56 : 17;
    if (secure && (hands == null || closing || danger <= 5)) {
      score += cost * 2.0 + (near ? 85 : 12);
    }
    if (cash && !secure) {
      score -= backed ? 12 : 30;
    }
    if (v.freeLead) {
      score -= rank * 1.5;
      if (!strong && !supported) score -= cost * 1.5;
      if (length >= 4 && !trump) score += 10;
      if (trump && gain == 0) score -= closing ? 15 : 64;
      if (top && !closing) score -= 11;
      if (feed && !broken) {
        score += (mateNext ? 190 : 110) + cost * 1.5 + rank * 2;
      }
      if (mateFinish && supported && !broken) score += 20;
      // Save the big bonuses for contested tricks, unless someone is almost out.
      if (gain > 0 && !closing && danger > 6 && !mateFinish) {
        score -= gain * .95 + 48;
      }
      if (supported && !trump) score += 7;
      if (enemies.contains(length) && !strong) score -= 85;
      if (near && !strong && !feed) score -= 18;
      if (near && strong) score += 35;
    } else {
      if (teammateLeads) {
        if (!tiny &&
            (mateSafe || (!near && !threat) || hand.length > 8 && !threat)) {
          continue;
        }
        score -= 60;
      }
      if (canYield && !feed) score -= 85;
      if (feed) score += 66 + cost;
      if (mateCanTake && !near && !feed && !urgency && !secure) {
        score -= trump ? 8 : 4;
      }
      if (urgency) score += strong ? 56 : 17;
      if (trump) {
        score -= 62 + strength * 3;
        score += pot * 2.2;
        if (gain > 0 && !closing && danger > 6 && pot < 20 && !mateFinish) {
          score -= gain * .95;
        }
        if (cost > 0 && strength <= 1) score -= 10;
        if (closing) score += 22;
        if (mateFinish && pot >= 10) score += 12;
      } else {
        score += contested ? rank * 1.25 : -rank * .62;
        score += top && contested ? 12 : 0;
        if (!strong) score -= cost * 1.6;
        if (strong && pot > 0) score += pot * .6;
      }
    }
    if (rivals != null) {
      final nextStops = canReply(0, p);
      final sendsOut = feed && !nextStops;
      final givesAway = beats(firstOut, p) || (!sendsOut && beats(otherOut, p));
      // Passing hands the lead to the partner only if both intervening
      // seats are accounted for. A guaranteed exit beats a speculative feed.
      if (sendsOut) score += 200 + cost * 2;
      if (givesAway) score -= 185 + pot * 2;
      if (!nextStops && supported && !broken && mateFinish) score += 15;
      if (!secure && !sendsOut && !broken) {
        final normalReply = rivals.any(
          (set) => set.any((q) => q.bomb == null && q.beats(p, rules)),
        );
        if (!normalReply && !trump && closing) score += 10;
        if (cash && !backed) score -= 12;
      }
      if (secure && !broken) {
        if (!v.freeLead && pot >= 15) score += pot * .7;
        if (trump && !closing && danger > 5 && pot < 12 && gain == 0) {
          score -= 20;
        }
      }
      if (last != null && threat && !givesAway && !teammateLeads) score += 65;
    }
    if (conserve) {
      // Count only points already on the table. A 510K contributes 25
      // points of our own which are at risk when a rival can overtake it.
      if (trump && !v.freeLead) {
        if (pot >= 15 && !broken) {
          score += secure ? 42 : 18;
          if (!secure && !backed && rivals != null) score -= 20 + cost * 1.4;
        } else if (pot == 10) {
          score -= 18 + strength * 3;
        }
      }
      if (pot < 10 && !trump && rank >= Rank.ace.index && !feed) {
        score -= (rank - 10) * 9 + (top ? 9 : 0);
      }
    }
    if (length == hand.length) score += 250;
    // Keep intact groups out of speculative low-value responses even
    // if every other reply would pass. Preserve the exact endgame search.
    if (cheapTrick && (!v.freeLead || lowLead) && (broken || spentJokers)) {
      continue;
    }

    if (search) candidates[cards] = score;
    if (score > best) {
      choice = cards;
      best = score;
    }
  }
  if (search && candidates.length > 1) {
    choice = hands == null
        ? forecastMove(v, mateCards, unseen, candidates)
        : openForecast(
            v,
            hands,
            candidates,
            left,
            (d) => _predict(d, v, played),
          );
  }
  return choice == null ? null : ids(choice);
}

/// Simulate one seat with public information only. No nested search.
List<int>? _predict(Deal d, GameView v, List<PlayingCard> played) {
  final id = d.turn;
  return advancedMove(
    GameView(
      player: id,
      seats: d.seats,
      rules: d.rules,
      phase: Phase.playing,
      ready: const {},
      offline: const {},
      game: v.game,
      trick: d.trick,
      turn: id,
      pendingScore: d.book.pendingScore,
      cumulativeScores: v.cumulativeScores,
      gameOutcome: null,
      matchOutcome: null,
      scores: d.book.scores,
      ownHand: d.hand(id),
      remaining: d.remaining,
      table: d.table,
      passed: d.passed,
      finishOrder: d.finishOrder,
    ),
    played: [...played, ...d.played],
  );
}
