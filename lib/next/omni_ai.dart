// Next-generation full-information ("进阶") AI engine.
// Premise: Host-side omniscient 4-hand visibility for Hard AI seats, strictly
// deciding only its own seat's move without altering rules or leaking hands.
import 'dart:math' as math;

import '../core/game_engine/deal.dart';
import '../core/scoring/score.dart' show ScoreBook;
import '../players/strategy.dart' as std_orig;
import '../qianjiang_510k.dart';

const _inf = 100000000;

/// Ridge-regression equity weights trained on 28,436 trick-lead states.
const _equityWeights = <double>[
  6.739153,
  14.540531,
  3.502888,
  4.219006,
  1.337793,
  9.012618,
  5.084131,
  -7.865903,
  5.97946,
  2.704867,
  -1.120942,
  -0.275989,
  -3.433776,
  -1.51881,
  0.923701,
  -1.96314,
  -2.322857,
  21.535596,
  29.613063,
  100.399724,
  7.460062,
  3.305281,
  10.611094,
  1.674707,
  10.322755,
  11.403747,
  1.978203,
  6.201853,
  20.615341,
  4.049804,
  13.2928,
  5.651812,
  -1.592216,
  -0.05464,
  -0.653841,
  0.336228,
  -0.055476,
  -13.045562,
  -7.84616,
  -2.598628,
  -1.555546,
  0.308021,
  -2.179505,
  -4.595403,
  0.365207,
  -7.285759,
  0.388117,
  -1.842752,
  -11.556936,
  -3.769498,
  -0.967495,
  2.154503,
];

List<int> rankCounts(Iterable<PlayingCard> cards) {
  final counts = List.filled(Rank.values.length, 0);
  for (final c in cards) {
    counts[c.rank.index]++;
  }
  return counts;
}

/// Rule-aware capability & bomb-tier profile for custom gameplay settings.
class RuleProfile {
  final RuleConfig rules;
  late final bool pairAllowed = !rules.disabledPlays.contains(
    OptionalPlay.pair,
  );
  late final bool tripleAllowed = !rules.disabledPlays.contains(
    OptionalPlay.triple,
  );
  late final bool twoPairsAllowed = !rules.disabledPlays.contains(
    OptionalPlay.twoPairs,
  );
  late final bool threePairsAllowed = !rules.disabledPlays.contains(
    OptionalPlay.threePairs,
  );
  late final bool twoTriplesAllowed = !rules.disabledPlays.contains(
    OptionalPlay.twoTriples,
  );
  late final bool threeTriplesAllowed = !rules.disabledPlays.contains(
    OptionalPlay.threeTriples,
  );
  late final bool anyPairCombo =
      pairAllowed || twoPairsAllowed || threePairsAllowed;
  late final bool anyTripleCombo =
      tripleAllowed || twoTriplesAllowed || threeTriplesAllowed;
  late final bool jokerBombAllowed = !rules.disabledBombs.contains(Bomb.joker);
  late final bool fourJokersAllowed = !rules.disabledBombs.contains(
    Bomb.fourJokers,
  );
  late final bool mixed510kAllowed = !rules.disabledBombs.contains(
    Bomb.mixed510k,
  );
  late final List<Bomb> activeBombs = [
    for (final b in rules.bombOrder)
      if (!rules.disabledBombs.contains(b)) b,
  ];

  static const _suitedBombs = [
    Bomb.diamonds510k,
    Bomb.clubs510k,
    Bomb.hearts510k,
    Bomb.spades510k,
  ];
  static const _ordBombs = [
    Bomb.four,
    Bomb.five,
    Bomb.six,
    Bomb.seven,
    Bomb.eight,
  ];

  RuleProfile(this.rules);

  bool suited510kAllowed(Suit s) =>
      !rules.disabledBombs.contains(_suitedBombs[s.index]);

  late final bool any510kAllowed =
      mixed510kAllowed || Suit.values.any(suited510kAllowed);

  bool hasOrdinaryBombUpTo(int count) {
    if (count < 4) return false;
    final hi = math.min(8, count);
    for (var k = 4; k <= hi; k++) {
      if (!rules.disabledBombs.contains(_ordBombs[k - 4])) return true;
    }
    return false;
  }

  int maxOrdinaryBonus(int count) {
    if (count < 6 || !rules.bonusEnabled) return 0;
    var best = 0;
    final hi = math.min(8, count);
    for (var k = 6; k <= hi; k++) {
      best = math.max(best, rules.bonus(_ordBombs[k - 4]));
    }
    return best;
  }

  int activeStrength(Bomb? bomb) =>
      bomb == null ? -1 : activeBombs.indexOf(bomb);

  int higherEnabledBombs(Bomb? bomb) {
    if (bomb == null) return activeBombs.length;
    final idx = activeBombs.indexOf(bomb);
    return idx < 0 ? activeBombs.length : activeBombs.length - 1 - idx;
  }

  late final bool allSuitedAllowed = Suit.values.every(suited510kAllowed);

  /// Maximum disjoint legal 510Ks after a candidate move. Counts may also
  /// exclude complete ranks held back for ordinary bombs.
  int countEnabled510kSets(
    List<PlayingCard> hand,
    List<int> counts, [
    List<PlayingCard> used = const [],
  ]) {
    final limit = math.min(
      counts[Rank.five.index],
      math.min(counts[Rank.ten.index], counts[Rank.king.index]),
    );
    if (limit == 0 || !any510kAllowed) return 0;
    if (mixed510kAllowed && allSuitedAllowed) return limit;
    if (mixed510kAllowed) {
      // Each set needs at least one card outside each banned suit.
      // Rank capacities and these per-suit bounds suffice: distribute each
      // banned suit across two slots per set, pairing distinct ranks.
      final bySuit = List.filled(4, 0);
      var total = 0;
      for (final card in hand) {
        if (card.points == 0 || used.contains(card)) continue;
        bySuit[card.suit!.index]++;
        total++;
      }
      var result = limit;
      for (final suit in Suit.values) {
        if (!suited510kAllowed(suit)) {
          result = math.min(result, total - bySuit[suit.index]);
        }
      }
      return result;
    }
    var pure = 0;
    for (final suit in Suit.values) {
      if (!suited510kAllowed(suit)) continue;
      var f = 0, t = 0, k = 0;
      for (final card in hand) {
        if (card.suit != suit || card.points == 0 || used.contains(card)) {
          continue;
        }
        if (card.rank == Rank.five) {
          f++;
        } else if (card.rank == Rank.ten) {
          t++;
        } else {
          k++;
        }
      }
      pure += math.min(f, math.min(t, k));
    }
    return pure;
  }

  int jokerSets(List<int> counts) {
    final n = math.min(
      counts[Rank.bigJoker.index],
      counts[Rank.smallJoker.index],
    );
    return n == 2 && fourJokersAllowed
        ? 2
        : jokerBombAllowed
        ? n
        : 0;
  }

  bool hasSpareBomb(List<PlayingCard> hand, List<int> counts) {
    final groups =
        counts.where(hasOrdinaryBombUpTo).length +
        (jokerSets(counts) > 0 ? 1 : 0);
    if (groups > 1) return true;
    return groups +
            countEnabled510kSets(hand, [
              for (final n in counts) hasOrdinaryBombUpTo(n) ? 0 : n,
            ]) >
        1;
  }
}

/// Exact terminal game net margin (us - them) if the acting seat plays [all]
/// and immediately ends the game (requires partner already finished!).
int terminalMarginIfFinishNow(
  GameView v,
  List<PlayingCard> all,
  int enemyUnplayedPoints,
) {
  final seat = v.seats.indexOf(v.player);
  final us = Team.values[seat % 2], them = Team.values[1 - seat % 2];
  final mate = v.seats[seat ^ 2];
  final matePlace = v.finishOrder.indexOf(mate) + 1;
  final myPlace = v.finishOrder.length + 1;
  final finishGain = ScoreBook.finishRewards[(matePlace, myPlace)]!;
  final play = Play.legal(all, v.rules)!;
  final cardPts = all.fold<int>(0, (a, c) => a + c.points);
  final bonus = v.rules.bonus(play.bomb);
  final enemyLeft = v.rules.countLeftovers ? enemyUnplayedPoints : 0;
  return (v.scores[us]!.totalScore - v.scores[them]!.totalScore) +
      v.pendingScore +
      cardPts +
      bonus +
      finishGain -
      enemyLeft;
}

/// Order spare 5/10/K suits ahead of enabled suited-510K cards so bitmask
/// selection (`options & -options`) never destroys an active suited 510K.
List<PlayingCard> preserveSuitedOrder(
  List<PlayingCard> hand, [
  RuleConfig? rules,
]) {
  final sets = [
    for (final suit in Suit.values)
      (rules == null ||
              !rules.disabledBombs.contains(
                RuleProfile._suitedBombs[suit.index],
              )) &&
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

class HandPlan {
  final RuleProfile? _rp;
  final bool _allow510k;
  late final List<int> _normalTurns = _buildUniformTable(false);
  late final List<int> _jokerTurns = _buildUniformTable(true);
  final _memo = <int, int>{};
  static const _limit = 1600;

  HandPlan([RuleConfig? rules, bool? hasEnabled510k])
    : _rp = rules == null ? null : RuleProfile(rules),
      _allow510k =
          hasEnabled510k ??
          (rules == null ? true : RuleProfile(rules).any510kAllowed);

  List<int> _buildUniformTable(bool isJoker) {
    final rp = _rp;
    final maxC = isJoker ? 4 : 8;
    if (rp == null) {
      return [0, for (var c = 1; c <= maxC; c++) 1];
    }
    final allowed = <int>[
      1,
      if (rp.pairAllowed) 2,
      if (!isJoker && rp.tripleAllowed) 3,
      if (!isJoker && !rp.rules.disabledBombs.contains(Bomb.four)) 4,
      if (!isJoker && !rp.rules.disabledBombs.contains(Bomb.five)) 5,
      if (!isJoker && !rp.rules.disabledBombs.contains(Bomb.six)) 6,
      if (!isJoker && !rp.rules.disabledBombs.contains(Bomb.seven)) 7,
      if (!isJoker && !rp.rules.disabledBombs.contains(Bomb.eight)) 8,
    ];
    final dp = List<int>.filled(maxC + 1, 99);
    dp[0] = 0;
    for (var c = 1; c <= maxC; c++) {
      for (final s in allowed) {
        if (s <= c && dp[c - s] + 1 < dp[c]) dp[c] = dp[c - s] + 1;
      }
    }
    return dp;
  }

  int turns(List<int> n, [int setsLeft = 8]) {
    var key = 0, groups = 0, first = -1;
    for (var i = 0; i < n.length; i++) {
      key = key * 9 + n[i];
      if (n[i] > 0) {
        groups++;
        if (first < 0) first = i;
      }
    }
    if (groups == 0) return 0;
    final rp = _rp;
    if (groups == 1) {
      final c = n[first];
      return first >= Rank.smallJoker.index ? _jokerTurns[c] : _normalTurns[c];
    }
    setsLeft = math.min(setsLeft, math.min(n[2], math.min(n[7], n[10])));
    key = key * 9 + setsLeft;
    final cached = _memo[key];
    if (cached != null) return cached;
    if (_memo.length >= _limit) return groups;
    final count = n[first];
    final costAll = first >= Rank.smallJoker.index
        ? _jokerTurns[count]
        : _normalTurns[count];
    n[first] = 0;
    var best = costAll + turns(n, setsLeft);
    n[first] = count;

    if (_allow510k &&
        setsLeft > 0 &&
        first == Rank.five.index &&
        n[Rank.ten.index] > 0 &&
        n[Rank.king.index] > 0) {
      n[first]--;
      n[Rank.ten.index]--;
      n[Rank.king.index]--;
      best = math.min(best, 1 + turns(n, setsLeft - 1));
      n[first]++;
      n[Rank.ten.index]++;
      n[Rank.king.index]++;
    }
    if (first == Rank.smallJoker.index && n.last > 0) {
      if ((rp == null || rp.fourJokersAllowed) && count == 2 && n.last == 2) {
        best = 1;
      } else if (rp == null || rp.jokerBombAllowed) {
        n[first]--;
        n[n.length - 1]--;
        best = math.min(best, 1 + turns(n, setsLeft));
        n[first]++;
        n[n.length - 1]++;
      }
    }
    for (var size = 2; size <= 3 && size <= count; size++) {
      final allowLen2 = rp == null
          ? true
          : (size == 2 ? rp.twoPairsAllowed : rp.twoTriplesAllowed);
      final allowLen3 = rp == null
          ? true
          : (size == 2 ? rp.threePairsAllowed : rp.threeTriplesAllowed);
      if (!allowLen2 && !allowLen3) continue;
      var stop = first;
      while (stop <= Rank.ace.index && stop < first + 3 && n[stop] >= size) {
        n[stop++] -= size;
        final span = stop - first;
        if ((span == 2 && allowLen2) || (span == 3 && allowLen3)) {
          best = math.min(best, 1 + turns(n, setsLeft));
        }
      }
      for (var i = first; i < stop; i++) {
        n[i] += size;
      }
    }
    _memo[key] = best;
    return best;
  }
}

bool isTopPublic(Play p, List<int> unknown, RuleConfig rules) {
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

class BitPool {
  final RuleConfig rules;
  final RuleProfile rp;
  final List<PlayingCard> cards;
  final bits = List<int>.filled(108, 0);
  final cache = <int, BitHand>{};
  final byRank = List<int>.filled(15, 0);
  late final List<_ShapeTemplate> _templates = [
    for (final e in legalShapes(cards, rules).entries)
      _template(e.key, e.value),
  ];

  _ShapeTemplate _template(Play play, List<PlayingCard> group) {
    final r = play.rank;
    final rank = r == null
        ? 0
        : play.pattern == Pattern.pair
        ? rules.pairOrder.indexOf(r)
        : r.index;
    List<int>? sets;
    if (r == null && play.bomb != Bomb.joker && play.bomb != Bomb.fourJokers) {
      sets = <int>[];
      for (final a in cards.where((c) => c.rank == Rank.five)) {
        for (final b in cards.where((c) => c.rank == Rank.ten)) {
          for (final c in cards.where((c) => c.rank == Rank.king)) {
            if (Play.recognize([a, b, c])!.bomb == play.bomb) {
              sets.add(bits[a.id] | bits[b.id] | bits[c.id]);
            }
          }
        }
      }
    }
    return _ShapeTemplate(
      play,
      group.length,
      group.fold(0, (a, c) => a + c.points),
      rules.bonus(play.bomb),
      rp.activeStrength(play.bomb),
      rank,
      sets,
    );
  }

  BitPool(List<PlayingCard> rawCards, this.rules)
    : rp = RuleProfile(rules),
      cards = preserveSuitedOrder(rawCards, rules) {
    for (var i = 0; i < cards.length; i++) {
      bits[cards[i].id] = 1 << i;
      byRank[cards[i].rank.index] |= 1 << i;
    }
  }

  int maskOf(List<PlayingCard> list) {
    var b = 0;
    for (final c in list) {
      b |= bits[c.id];
    }
    return b;
  }

  BitHand get full => get((1 << cards.length) - 1);
  BitHand get(int b) => cache[b] ??= BitHand(this, b);
}

class _ShapeTemplate {
  final Play play;
  final int size, points, bonus, strength, rank;
  final List<int>? sets;
  _ShapeTemplate(
    this.play,
    this.size,
    this.points,
    this.bonus,
    this.strength,
    this.rank,
    this.sets,
  );
  int bind(int mask, List<int> ranks) {
    if (sets != null) {
      for (final bits in sets!) {
        if (mask & bits == bits) return bits;
      }
      return 0;
    }
    final first = play.rank?.index ?? 13;
    final len = play.rank == null ? 2 : play.groups;
    final per = size ~/ len;
    var selected = 0;
    for (var k = first; k < first + len; k++) {
      var options = mask & ranks[k];
      for (var j = 0; j < per; j++) {
        if (options == 0) return 0;
        selected |= options & (-options);
        options &= options - 1;
      }
    }
    return selected;
  }
}

class BitMove {
  final Play play;
  final int size, mask, points, bonus, strength, rank, split;
  BitMove(
    this.play,
    this.size,
    this.mask,
    this.points,
    this.bonus,
    this.strength,
    this.rank,
    this.split,
  );
  bool get bomb => play.bomb != null;
  bool beats(Play? last, RuleConfig r) => last == null || play.beats(last, r);
}

class HandStrength {
  final List<double> x;
  final int top, loads, turns;
  HandStrength(this.x, this.top, this.loads, this.turns);

  factory HandStrength.of(BitHand h) {
    final n = h.counts, rules = h.pool.rules, rp = h.pool.rp;
    final customDisabled =
        rules.disabledBombs.isNotEmpty || rules.disabledPlays.isNotEmpty;
    var weak = 0,
        mid = 0,
        hi = 0,
        pair = 0,
        trip = 0,
        four = 0,
        five = 0,
        bonus = 0,
        twos = 0,
        jokers = 0,
        aces = 0,
        run = 0,
        pts = 0,
        loads = 0,
        groups = 0;
    for (var i = 0; i < 15; i++) {
      final k = n[i];
      if (k == 0) continue;
      groups++;
      if (i == 2 || i == 7 || i == 10) pts += k * (i == 2 ? 1 : 2);
      if (k >= 4 && rp.hasOrdinaryBombUpTo(k)) {
        loads++;
        if (k == 4) {
          four++;
        } else if (k == 5) {
          five++;
        } else {
          bonus += rp.maxOrdinaryBonus(k);
        }
      } else {
        if (k == 1 || (!rp.anyPairCombo && !rp.anyTripleCombo)) {
          if (i < 6) {
            weak += k;
          } else if (i < 11) {
            mid += k;
          } else {
            hi += k;
          }
        }
        if (k == 2 && rp.pairAllowed) pair++;
        if (k == 3 && rp.tripleAllowed) trip++;
        if (i >= 13) jokers += k;
        if (i == 12) twos = k;
        if (i == 11) aces = k;
        if ((rp.twoPairsAllowed || rp.threePairsAllowed) &&
            i >= 1 &&
            i <= 11 &&
            n[i - 1] >= 2 &&
            (!rp.hasOrdinaryBombUpTo(n[i - 1])) &&
            k >= 2) {
          run++;
        }
      }
    }
    final rawJ = math.min(n[13], n[14]);
    final j = (rawJ == 2 && rp.fourJokersAllowed)
        ? 2
        : (rawJ > 0 && rp.jokerBombAllowed ? rawJ : 0);
    if (rawJ == 2 && rp.fourJokersAllowed) {
      bonus += rules.bonus(Bomb.fourJokers);
    }
    final legalSets = rp.countEnabled510kSets(h.cards, n);
    final sets =
        legalSets == 0 || [2, 7, 10].any((i) => rp.hasOrdinaryBombUpTo(n[i]))
        ? 0
        : legalSets;
    var pure = 0;
    if (sets > 0 &&
        h.moves.any(
          (m) =>
              m.play.rank == null &&
              m.bomb &&
              m.play.bomb != Bomb.mixed510k &&
              m.points == 25,
        )) {
      pure = 1;
    }
    loads += (j > 0 ? 1 : 0) + sets;
    final b = h.topBomb;
    final strength = b == null ? -1 : b.strength * 16 + b.rank;
    final turns = h.out != null
        ? 1
        : customDisabled
        ? HandPlan(rules).turns(List<int>.of(n), legalSets)
        : math.max(
            h.count == 0 ? 0 : 2,
            groups - (run + 1) ~/ 2 - 2 * sets - (j > 0 ? 1 : 0),
          );
    return HandStrength(
      [
        weak + 0.0,
        mid + 0.0,
        hi + 0.0,
        pair + 0.0,
        trip + 0.0,
        four + 0.0,
        five + 0.0,
        bonus / 100,
        twos + 0.0,
        aces + 0.0,
        jokers + 0.0,
        j + 0.0,
        sets + 0.0,
        pure + 0.0,
        run + 0.0,
        pts / 2,
        turns == 1 ? 1.0 : 0.0,
        turns == 2 ? 1.0 : 0.0,
        h.count == 0 ? 1.0 : 0.0,
        loads > 0 ? 1.0 : 0.0,
      ],
      strength,
      loads,
      turns,
    );
  }
}

class BitHand {
  final BitPool pool;
  final int mask;
  BitHand(this.pool, this.mask);

  late final List<PlayingCard> cards = [
    for (var j = 0; j < pool.cards.length; j++)
      if ((mask & (1 << j)) != 0) pool.cards[j],
  ];
  int get count => cards.length;
  late final List<int> counts = () {
    final c = List<int>.filled(15, 0);
    for (final card in cards) {
      c[card.rank.index]++;
    }
    return c;
  }();

  late final Play? out = Play.legal(cards, pool.rules);
  late final List<BitMove> moves = _buildMoves();
  late final BitMove? topBomb = () {
    BitMove? best;
    for (final m in moves) {
      if (m.bomb && (best == null || m.beats(best.play, pool.rules))) best = m;
    }
    return best;
  }();
  late final HandStrength power = HandStrength.of(this);

  /// Exact sorted moves for endgame alpha-beta pruning:
  /// full-hand finish first, high-size/non-splitting moves before bomb-splits.
  late final List<BitMove> solverMoves = () {
    final list = List<BitMove>.of(moves);
    list.sort((a, b) {
      final aOut = a.mask == mask ? 1 : 0;
      final bOut = b.mask == mask ? 1 : 0;
      if (aOut != bOut) return bOut - aOut;
      if ((a.split >= 65) != (b.split >= 65)) {
        return (a.split >= 65 ? 1 : 0) - (b.split >= 65 ? 1 : 0);
      }
      final aKey = a.points * 3 + a.bonus + a.size * 8 - a.split;
      final bKey = b.points * 3 + b.bonus + b.size * 8 - b.split;
      return bKey.compareTo(aKey);
    });
    return list;
  }();

  bool can(Play p) =>
      topBomb?.beats(p, pool.rules) == true ||
      (p.bomb == null && moves.any((m) => m.beats(p, pool.rules)));

  bool natural(Play p) =>
      p.bomb == null && moves.any((m) => !m.bomb && m.beats(p, pool.rules));

  List<BitMove> _buildMoves() {
    final c = counts;
    final rp = pool.rp;
    final a = <BitMove>[];
    for (final t in pool._templates) {
      final b = t.bind(mask, pool.byRank);
      if (b == 0) continue;
      final p = t.play, points = t.points;
      var split = 0;
      final used = t.size ~/ p.groups;
      if (p.rank != null) {
        for (var i = p.rank!.index; i < p.rank!.index + p.groups; i++) {
          if (c[i] > used) {
            if (c[i] >= 4 && rp.hasOrdinaryBombUpTo(c[i])) {
              final ordBonus = rp.maxOrdinaryBonus(c[i]);
              split += c[i] >= 6 ? (ordBonus > 0 ? 170 : 88) : 72;
            } else if (c[i] >= 3 && rp.anyTripleCombo) {
              split += 12;
            } else if (c[i] >= 2 && rp.anyPairCombo) {
              split += 6;
            }
          }
        }
      } else if (p.bomb == Bomb.joker) {
        if (rp.fourJokersAllowed && c[13] == 2 && c[14] == 2) {
          split += pool.rules.bonus(Bomb.fourJokers) > 0 ? 300 : 95;
        }
      } else if (p.bomb != Bomb.fourJokers) {
        for (final i in [2, 7, 10]) {
          if (c[i] >= 4 && rp.hasOrdinaryBombUpTo(c[i])) {
            split += (c[i] >= 6 && rp.maxOrdinaryBonus(c[i]) > 0) ? 180 : 50;
          }
        }
      }
      if (p.rank != null && p.rank!.isJoker && math.min(c[13], c[14]) > 0) {
        if (c[13] + c[14] == 4 && rp.fourJokersAllowed) {
          split += pool.rules.bonus(Bomb.fourJokers) > 0 ? 300 : 95;
        } else if (rp.jokerBombAllowed) {
          split += 32;
        }
      }
      if (rp.any510kAllowed &&
          p.bomb == null &&
          points > 0 &&
          c[2] * c[7] * c[10] > 0) {
        split += 13;
      }
      final move = BitMove(
        p,
        t.size,
        b,
        points,
        t.bonus,
        t.strength,
        t.rank,
        split,
      );
      if (b == mask) {
        a.insert(0, move);
      } else {
        a.add(move);
      }
    }
    return a;
  }
}

List<int> idsFromMask(BitHand h, int mask) => [
  for (var i = 0; i < h.pool.cards.length; i++)
    if (mask & (1 << i) != 0) h.pool.cards[i].id,
];

class SimPos {
  final RuleConfig rules;
  final List<BitHand> h;
  final int us;
  int turn, owner, pot, margin, first;
  Play? table;
  bool done = false;

  SimPos(GameView v, List<List<PlayingCard>> hands)
    : rules = v.rules,
      h = [for (final cards in hands) BitPool(cards, v.rules).full],
      us = v.seats.indexOf(v.player) % 2,
      turn = v.seats.indexOf(v.player),
      first = v.finishOrder.isEmpty ? -1 : v.seats.indexOf(v.finishOrder.first),
      table = v.table.lastOrNull?.play,
      owner = v.table.isEmpty ? -1 : v.seats.indexOf(v.table.last.player),
      pot = v.pendingScore,
      margin =
          v.scores[Team.values[v.seats.indexOf(v.player) % 2]]!.totalScore -
          v
              .scores[Team.values[1 - (v.seats.indexOf(v.player) % 2)]]!
              .totalScore;

  SimPos.copy(SimPos d)
    : rules = d.rules,
      h = List.of(d.h),
      us = d.us,
      turn = d.turn,
      first = d.first,
      table = d.table,
      owner = d.owner,
      pot = d.pot,
      margin = d.margin,
      done = d.done;

  int sign(int seat) => seat % 2 == us ? 1 : -1;

  void step(BitMove? action) {
    final id = turn;
    if (action != null) {
      final hand = h[id];
      h[id] = hand.pool.get(hand.mask ^ action.mask);
      margin += sign(id) * action.bonus;
      pot += action.points;
      table = action.play;
      owner = id;
      if (h[id].mask == 0) {
        turn = id ^ 2;
        margin += sign(id) * pot;
        pot = 0;
        table = null;
        owner = -1;
        if (h[turn].mask == 0) {
          final key = first == turn
              ? (1, h[id ^ 1].mask == 0 || h[id ^ 3].mask == 0 ? 3 : 2)
              : (2, 3);
          margin += sign(id) * ScoreBook.finishRewards[key]!;
          if (rules.countLeftovers) {
            for (final seat in [id ^ 1, id ^ 3]) {
              for (final card in h[seat].cards) {
                margin += sign(seat) * card.points;
              }
            }
          }
          done = true;
        }
        if (first < 0) first = id;
        return;
      }
    }
    do {
      turn = (turn + rules.direction.step) & 3;
    } while (h[turn].mask == 0);
    if (turn == owner) {
      margin += sign(turn) * pot;
      pot = 0;
      owner = -1;
      table = null;
    }
  }

  BitMove? byCards(List<PlayingCard>? cards) {
    if (cards == null) return null;
    final p = Play.legal(cards, rules);
    if (p == null) throw const RuleViolation(Violation.invalidPlay);
    final hand = h[turn];
    final rank = p.rank == null
        ? 0
        : p.pattern == Pattern.pair
        ? rules.pairOrder.indexOf(p.rank!)
        : p.rank!.index;
    return BitMove(
      p,
      cards.length,
      hand.pool.maskOf(cards),
      cards.fold<int>(0, (n, c) => n + c.points),
      rules.bonus(p.bomb),
      hand.pool.rp.activeStrength(p.bomb),
      rank,
      0,
    );
  }

  /// Exact net margin from the acting seat's perspective if [outMove] ends the
  /// entire game right now (`partner.count == 0`).
  int _actorEndMargin(BitMove outMove) {
    final id = turn;
    final key = first == (id ^ 2)
        ? (1, h[id ^ 1].mask == 0 || h[id ^ 3].mask == 0 ? 3 : 2)
        : (2, 3);
    var delta =
        sign(id) * margin +
        pot +
        outMove.points +
        outMove.bonus +
        ScoreBook.finishRewards[key]!;
    if (rules.countLeftovers) {
      for (final opp in [id ^ 1, id ^ 3]) {
        for (final c in h[opp].cards) {
          delta -= c.points;
        }
      }
    }
    return delta;
  }

  bool canFinish(BitHand who, Play? last) =>
      who.out != null && (last == null || who.out!.beats(last, rules));

  /// Styles 0..2 & 6..7 use ONLY the acting seat's hand and public state
  /// (counts, pot, owner) — faithfully modeling non-omniscient partners/humans.
  /// Styles 3..5 use full-information lookahead.
  BitMove? policy(int style) {
    final hand = h[turn],
        last = table,
        lead = last == null,
        partner = h[turn ^ 2];
    final foe = h[(turn + rules.direction.step) & 3],
        other = h[(turn - rules.direction.step) & 3];
    final friend = owner == (turn ^ 2);
    final keepLeftovers = rules.countLeftovers;
    if (canFinish(hand, last)) {
      final outMove = hand.moves.first;
      // Avoid suicidal game-ending runout when leftover points cause a loss
      // and alternative non-finishing moves or passes exist!
      final avoidSuicide =
          keepLeftovers &&
          partner.count == 0 &&
          (!lead || hand.moves.length > 1) &&
          (hand.topBomb != null || hand.count >= 2) &&
          _actorEndMargin(outMove) < 0;
      if (!avoidSuicide) return outMove;
    }
    if (!lead && !hand.can(last)) return null;

    if (style == 6 || style == 7) {
      // Fast, allocation-free public-info Standard/Human-like policy (no hidden-hand peeking!)
      final count = hand.count;
      final enemyMin = math.min(
        foe.count == 0 ? 99 : foe.count,
        other.count == 0 ? 99 : other.count,
      );
      final mateCount = partner.count;
      final danger = enemyMin <= 2;
      if (friend && !danger) return null;
      final cheap = pot < 10;
      final cautious = style == 7;
      var best = lead ? double.negativeInfinity : 0.0;
      BitMove? choice;
      for (final m in hand.moves) {
        if (!m.beats(last, rules)) continue;
        if (keepLeftovers &&
            partner.count == 0 &&
            m.mask == hand.mask &&
            (!lead || hand.moves.length > 1) &&
            _actorEndMargin(m) < 0) {
          continue;
        }
        if (cheap &&
            !lead &&
            count >= 8 &&
            !danger &&
            (m.bomb || m.split >= 65)) {
          continue;
        }
        if (!lead &&
            pot == 10 &&
            m.bomb &&
            count >= 14 &&
            !danger &&
            (m.bonus > 0 || cautious)) {
          continue;
        }
        final near =
            count - m.size <= 6 &&
            hand.pool.get(hand.mask ^ m.mask).out != null;
        var val = 19.5 + m.size * 6.2 - m.split * (cautious ? 1.15 : 0.95);
        if (near) val += (m.bomb || m.rank >= 11) ? 62 : 20;
        if (!m.bomb) {
          final ptRisk = keepLeftovers
              ? (m.rank >= 11 ? 0.85 : 2.45)
              : (m.rank >= 11 ? 0.45 : 1.55);
          val -= m.points * ptRisk;
          val +=
              m.rank *
              (lead ? -1.5 : (pot >= 15 || enemyMin <= 3 ? 1.2 : -0.75));
          if (count >= 10 && cheap && m.rank >= 11) val -= 8.0 * (m.rank - 10);
          if (lead && m.size >= 4) val += 10.0;
          if (lead && mateCount > 0 && mateCount <= 2 && m.size == mateCount) {
            val += 28.0 - m.rank * 1.2;
          }
        } else {
          if (lead) {
            val += m.bonus * 0.25 - (count <= 6 ? 18 : 68) - m.strength * 2.2;
            if (m.bonus > 0 && count > 8 && !danger) val -= 55;
          } else {
            val +=
                m.bonus * 0.30 -
                62 -
                m.strength * 2.5 +
                pot * (cautious ? 2.0 : 2.35);
            if (m.points >= 25) val -= 16;
            if (count <= 7) val += 42;
          }
        }
        if (val > best) {
          best = val;
          choice = m;
        }
      }
      return choice ?? (lead ? hand.moves.first : null);
    }

    final informed = style >= 3;
    final immediate =
        informed && !lead && (canFinish(foe, last) || canFinish(other, last));
    if (friend && !immediate) return null;
    if (informed &&
        !lead &&
        canFinish(partner, last) &&
        owner != ((turn + rules.direction.step) & 3) &&
        !foe.can(last)) {
      return null;
    }
    final count = hand.count;
    final danger =
        (foe.count > 0 && foe.count <= 2) ||
        (other.count > 0 && other.count <= 2);
    final rush = danger || count <= 6;
    final conservative = style == 1 || style == 4;
    final high = style == 2 || style == 5;
    final cheap = pot < 10;
    final light = style == 0;
    var best = lead ? double.negativeInfinity : 0.0;
    BitMove? choice;
    for (final m in hand.moves) {
      if (!m.beats(last, rules)) continue;
      if (keepLeftovers &&
          partner.count == 0 &&
          m.mask == hand.mask &&
          (!lead || hand.moves.length > 1) &&
          _actorEndMargin(m) < 0) {
        continue;
      }
      final p = m.play, rank = m.rank, n = m.size, points = m.points;
      var val = 19 + n * 6.0;
      if (light) {
        val -= rank + points * (keepLeftovers ? 1.35 : .65);
        if (m.bomb) val += m.bonus - 55 + pot * 2 + (count <= 6 ? 34 : 0);
      } else {
        val -= m.split * (high ? 0.65 : 1.0);
        if (!m.bomb) {
          final ptRisk = keepLeftovers
              ? (rank >= 11 ? 0.85 : 2.45)
              : (rank >= 11 ? 0.4 : 1.55);
          val -= points * ptRisk;
          val += rank * (lead ? -1.45 : (pot >= 10 || high ? 1.2 : -.85));
          if (count >= 10 && cheap && rank >= 11) val -= 7 * (rank - 10);
          if (lead && high && n == 1) val += 10;
        } else {
          val +=
              m.bonus * .25 - 62 - m.strength * 2.2 + pot * (high ? 3.2 : 2.2);
          if (points >= 25) val -= 20;
          if (cheap && count >= 10 && !danger) val -= 85;
          if (count <= 7) val += 52;
        }
        if (informed) {
          final feed = canFinish(partner, p);
          final sureFeed = feed && !foe.can(p);
          final gifts = canFinish(foe, p) || (!sureFeed && canFinish(other, p));
          if (gifts) val -= 250 + pot;
          if (sureFeed) {
            val += 255 + points;
          } else if (feed) {
            val += 45;
          }
          if (immediate && !gifts) val += 195 + pot;
          if (friend) val -= 40;
          final own = !foe.can(p) && !other.can(p);
          final near =
              count - n <= 8 && hand.pool.get(hand.mask ^ m.mask).out != null;
          if (own) {
            // Under countLeftovers, cashing our own points vs holding them is
            // point-neutral, whereas capturing table pot is a 2x swing!
            val +=
                points * (keepLeftovers ? 1.35 : 2.3) +
                pot * (keepLeftovers ? 1.15 : .85) +
                (near ? 150 : 9);
            if (m.bomb && cheap && count >= 10 && !danger) val -= 20;
          } else {
            if (near) val += m.bomb ? 25 : 13;
            if (m.bomb &&
                points >= 25 &&
                partner.topBomb?.beats(p, rules) != true) {
              val -= keepLeftovers ? 48 : 35;
            }
            if (!m.bomb && !foe.natural(p) && !other.natural(p)) {
              val += n * 1.1 + points * .55;
            }
          }
          if (!lead && !immediate && !friend && m.bomb && pot >= 15) val += 17;
          if (!m.bomb && lead && partner.topBomb != null && points == 0) {
            val += 2;
          }
          if (m.bomb && conservative && pot < 20 && !rush) val -= 24;
        }
      }
      if (val > best) {
        best = val;
        choice = m;
      }
    }
    return choice ?? (lead ? hand.moves.first : null);
  }
}

/// Deterministic zero-branching quiescence at trick boundaries:
/// 1) Execute immediate 1-play outs (including partner `接风` chain outs).
/// 2) Execute guaranteed 2-play unstoppable runouts (unbeatable lead + 1-play out).
void quiesce(SimPos s) {
  var guard = 0;
  while (!s.done && s.table == null && guard++ < 6) {
    final me = s.h[s.turn];
    if (me.out != null) {
      final outMove = me.moves.first;
      if (s.rules.countLeftovers &&
          s.h[s.turn ^ 2].count == 0 &&
          me.moves.length > 1 &&
          s._actorEndMargin(outMove) < 0) {
        break;
      }
      s.step(outMove);
      continue;
    }
    final e1 = s.h[s.turn ^ 1], e2 = s.h[s.turn ^ 3];
    BitMove? bestLead, bestOut;
    var bestGain = -1;
    for (final m in me.moves) {
      if (e1.can(m.play) || e2.can(m.play)) continue;
      final rem = me.pool.get(me.mask ^ m.mask);
      if (rem.out == null) continue;
      final outMove = rem.moves.first;
      final gain = m.points + m.bonus + outMove.points + outMove.bonus;
      if (gain > bestGain) {
        bestGain = gain;
        bestLead = m;
        bestOut = outMove;
      }
    }
    if (bestLead != null && bestOut != null) {
      final leader = s.turn;
      s.step(bestLead);
      while (!s.done && s.turn != leader) {
        s.step(null);
      }
      if (!s.done && s.table == null && s.turn == leader) {
        s.step(bestOut);
        continue;
      }
    }
    break;
  }
}

double equityFuture(SimPos s) {
  final h = s.h;
  final leader = s.turn, first = s.first;
  final a = h[leader].power,
      b = h[leader ^ 2].power,
      c = h[leader ^ 1].power,
      d = h[leader ^ 3].power;
  final topUs = math.max(a.top, b.top), topThem = math.max(c.top, d.top);
  final ctrl =
      (topUs > topThem
              ? 1
              : topUs < topThem
              ? -1
              : 0)
          .toDouble();
  final gone = first < 0
      ? 0.0
      : ((first ^ leader) & 1) == 0
      ? 1.0
      : -1.0;
  final loads = a.loads + b.loads, enemy = c.loads + d.loads;
  final late = a.turns + b.turns + c.turns + d.turns <= 11;
  final x = <double>[
    1.0,
    gone,
    ctrl,
    ctrl * math.min(4, loads + enemy),
    math.min(2, loads) - math.min(2, enemy) + 0.0,
    a.turns == 1 ? 1.0 : 0.0,
    a.turns == 2 ? 1.0 : 0.0,
    a.loads != 0 ? 1.0 : 0.0,
    late ? 1.0 : 0.0,
    late ? ctrl : 0.0,
    late ? gone : 0.0,
    (a.turns - b.turns).abs() - (c.turns - d.turns).abs() + 0.0,
    for (var i = 0; i < a.x.length; i++) a.x[i] + b.x[i] - c.x[i] - d.x[i],
    for (var i = 0; i < a.x.length; i++)
      late ? a.x[i] + b.x[i] - c.x[i] - d.x[i] : 0.0,
  ];
  var value = 0.0;
  for (var i = 0; i < x.length; i++) {
    value += _equityWeights[i] * x[i];
  }
  // Leader-specific tactical adjustments missing from symmetric team features:
  // If an opponent has a 1-turn finish threat while leader lacks control, penalize;
  // reward handing lead to the faster / stronger-combo teammate.
  if (c.turns == 1 || d.turns == 1) value -= 6.5;
  if (a.turns < b.turns && b.turns > 0) value += 3.0;
  if (s.rules.countLeftovers) {
    // x[15] is unplayed point cards in 10-point units. Baseline weights were
    // trained under leftover-discard rules; restore full leftover ownership equity!
    final netPts10 = a.x[15] + b.x[15] - c.x[15] - d.x[15];
    value += netPts10 * (late ? 5.2 : 2.4);
  }
  return value * s.sign(s.turn);
}

class SearchBudgetExceeded implements Exception {}

class ExactEndgameSolver {
  int remaining;
  ExactEndgameSolver([this.remaining = 16000]);
  final memo = <(int, int, int, int, int, int, int, int, int), int>{};

  int exact(SimPos s, int alpha, int beta) {
    if (s.done) return s.margin;
    if (--remaining < 0) throw SearchBudgetExceeded();
    final p = s.table;
    final key = (
      s.h[0].mask,
      s.h[1].mask,
      s.h[2].mask,
      s.h[3].mask,
      s.turn,
      s.owner,
      s.pot,
      s.first,
      p == null
          ? -1
          : (((p.pattern.index * 4 + p.groups) * 16 + (p.rank?.index ?? 15)) *
                    16 +
                (p.bomb?.index ?? 15)),
    );
    final cached = memo[key];
    if (cached != null) return s.margin + cached;
    final startAlpha = alpha, startBeta = beta;
    final maximize = s.sign(s.turn) > 0;
    var value = maximize ? -_inf : _inf;
    final legal = s.h[s.turn].solverMoves;
    final total = legal.length + (p == null ? 0 : 1);
    for (var i = 0; i < total; i++) {
      final action = i < legal.length ? legal[i] : null;
      if (action != null && !action.beats(p, s.rules)) continue;
      final t = SimPos.copy(s)..step(action);
      final score = exact(t, alpha, beta);
      if (maximize) {
        value = math.max(value, score);
        alpha = math.max(alpha, value);
      } else {
        value = math.min(value, score);
        beta = math.min(beta, value);
      }
      if (alpha >= beta) break;
    }
    if (value > startAlpha && value < startBeta) memo[key] = value - s.margin;
    return value;
  }
}

/// Contingent branch schedule shared ONLY between two registered Hard AI seats.
String _planFingerprint(
  int seat,
  int owner,
  int pot,
  int margin,
  List<int> counts,
  List<int> ids,
) {
  ids.sort();
  return '$seat/$owner/$pot/$margin/${counts.join(",")}/${ids.join(",")}';
}

class TeamPlan {
  final String a, b;
  TeamPlan(this.a, this.b);
  int game = -1;
  List<String> initialSeats = [];
  RuleConfig? rules;
  Map<String, List<int>?> branches = {};
  bool matched = false;
  List<int>? suggested;

  bool suggests(List<PlayingCard>? move) {
    if (!matched) return false;
    final ids = suggested;
    if (ids == null || move == null) return ids == null && move == null;
    return ids.length == move.length && move.every((c) => ids.contains(c.id));
  }

  void take(GameView v, List<PlayingCard> mate, List<PlayingCard> played) {
    matched = false;
    suggested = null;
    final old = branches;
    branches = {};
    if (old.isEmpty ||
        v.game != game ||
        rules != v.rules ||
        v.seats.length != initialSeats.length ||
        !List.generate(
          4,
          (i) => i,
        ).every((i) => v.seats[i] == initialSeats[i])) {
      return;
    }
    final me = v.seats.indexOf(v.player);
    final key = _planFingerprint(
      me,
      v.table.isEmpty ? -1 : v.seats.indexOf(v.table.last.player),
      v.pendingScore,
      v.scores[Team.values[me % 2]]!.totalScore -
          v.scores[Team.values[1 - me % 2]]!.totalScore,
      [for (final id in v.seats) v.remaining[id]!],
      [
        for (final c in v.ownHand) c.id,
        -1,
        for (final c in mate) 108 + c.id,
        for (final c in played) 216 + c.id,
      ],
    );
    if (old.containsKey(key)) {
      final ids = old[key];
      if (ids == null) {
        if (v.freeLead) return;
      } else {
        final cards = v.ownHand.where((c) => ids.contains(c.id)).toList();
        final p = Play.legal(cards, v.rules);
        if (cards.length != ids.length ||
            p == null ||
            (!v.freeLead && !p.beats(v.table.last.play, v.rules))) {
          return;
        }
      }
      matched = true;
      suggested = ids;
    }
  }

  void store(GameView v, Map<String, List<int>?> replies) {
    initialSeats = v.seats;
    game = v.game;
    rules = v.rules;
    branches = replies;
  }
}

String _simMatchKey(SimPos s, List<PlayingCard> played) {
  final i = s.turn;
  final ids = <int>[
    ...idsFromMask(s.h[i], s.h[i].mask),
    -1,
    for (final id in idsFromMask(s.h[i ^ 2], s.h[i ^ 2].mask)) 108 + id,
    for (final c in played) 216 + c.id,
  ];
  for (final hand in s.h) {
    for (final id in idsFromMask(
      hand,
      ((1 << hand.pool.cards.length) - 1) ^ hand.mask,
    )) {
      ids.add(216 + id);
    }
  }
  return _planFingerprint(i, s.owner, s.pot, s.margin, [
    for (final hand in s.h) hand.count,
  ], ids);
}

class _TacticalTree {
  final int lead;
  final bool partnerIsOmni;
  final List<PlayingCard> history;
  int remaining;
  int extraTricks;
  final Map<String, List<int>?> schedule = {};

  _TacticalTree(
    this.lead,
    this.partnerIsOmni,
    this.history,
    this.remaining,
    this.extraTricks,
  );

  static const _publicPartnerStyles = [6, 6, 7, 1, 2, 0];

  double eval(SimPos s, int depth, double alpha, double beta, int tricksLeft) {
    if (s.done) return s.margin.toDouble();
    if (s.table == null) {
      final q = SimPos.copy(s);
      quiesce(q);
      if (q.done) return q.margin.toDouble();
      if (tricksLeft <= 0 || remaining < 180) {
        return q.margin + equityFuture(q);
      }
      // 2nd-trick tactical lookahead: evaluate top representative leads!
      return _evalNextLead(q, depth, alpha, beta, tricksLeft - 1);
    }
    if (--remaining < 0) throw SearchBudgetExceeded();

    final us = s.sign(s.turn) > 0;
    final me = s.h[s.turn], last = s.table!;
    final friend = (s.owner ^ s.turn) == 2;
    final isPartnerTurn = s.turn == (lead ^ 2);

    // CRITICAL: When partner is NOT an omniscient Hard AI (e.g., Human, Standard,
    // Easy, or Legacy), model partner with realistic public-information responses!
    if (!partnerIsOmni && isPartnerTurn) {
      final choices = <int, (BitMove?, int)>{};
      for (final st in _publicPartnerStyles) {
        final m = s.policy(st);
        final key = m?.mask ?? 0;
        choices[key] = (m, (choices[key]?.$2 ?? 0) + 1);
      }
      if (choices.length == 1) {
        final t = SimPos.copy(s)..step(choices.values.first.$1);
        return eval(t, depth + 1, alpha, beta, tricksLeft);
      }
      var mean = 0.0;
      for (final (action, count) in choices.values) {
        final t = SimPos.copy(s)..step(action);
        mean += count * eval(t, depth + 1, -1e9, 1e9, tricksLeft);
      }
      return mean / _publicPartnerStyles.length;
    }

    final handoff = partnerIsOmni && isPartnerTurn && depth <= 1;
    if (handoff) {
      alpha = -1e9;
      beta = 1e9;
    }

    final e1 = s.h[s.turn ^ 1], e2 = s.h[s.turn ^ 3];
    final replies = <int, BitMove?>{0: null};
    BitMove? cash, cheap, top, lock, trump, high, threat;
    var price = 100000;
    var lockPrice = 100000;
    for (final m in me.moves) {
      if (!m.beats(last, s.rules)) continue;
      if (m.mask == me.mask) {
        replies[m.mask] = m;
        continue;
      }
      if (m.split >= 65 && me.count > 6) continue;
      if (friend &&
          m.points == 0 &&
          me.count > 4 &&
          !s.canFinish(s.h[(s.turn + s.rules.direction.step) & 3], last)) {
        continue;
      }
      if (m.bomb) {
        trump ??= m;
        high = m;
        if (m.points >= 25 || m.bonus > 0) cash = m;
      } else {
        final cost = m.rank + 2 * m.points + m.split;
        if (cost < price) {
          cheap = m;
          price = cost;
        }
        top = m;
        if (!e1.natural(m.play) && !e2.natural(m.play) && cost < lockPrice) {
          lock = m;
          lockPrice = cost;
        }
        if (m.points > 0 && (cash == null || cash.points < m.points)) cash = m;
      }
      if (me.count - m.size <= 6 && me.pool.get(me.mask ^ m.mask).out != null) {
        threat = m;
      }
    }
    for (final m in [threat, lock, top, trump, cheap, cash, high]) {
      if (m != null) replies[m.mask] = m;
    }

    var best = us ? -1e9 : 1e9;
    BitMove? chosen;
    for (final m in replies.values) {
      final next = SimPos.copy(s)..step(m);
      final v = eval(next, depth + 1, alpha, beta, tricksLeft);
      if (us ? v > best : v < best) {
        best = v;
        chosen = m;
      }
      if (us) {
        alpha = math.max(alpha, best);
      } else {
        beta = math.min(beta, best);
      }
      if (alpha >= beta) break;
    }
    if (handoff && replies.length > 1) {
      schedule[_simMatchKey(s, history)] = chosen == null
          ? null
          : idsFromMask(me, chosen.mask);
    }
    return best;
  }

  double _evalNextLead(
    SimPos s,
    int depth,
    double alpha,
    double beta,
    int tricksLeft,
  ) {
    if (--remaining < 0) throw SearchBudgetExceeded();
    final isPartnerTurn = s.turn == (lead ^ 2);
    if (!partnerIsOmni && isPartnerTurn) {
      final m = s.policy(6);
      final t = SimPos.copy(s)..step(m);
      return eval(t, depth + 1, alpha, beta, tricksLeft);
    }
    final us = s.sign(s.turn) > 0;
    final me = s.h[s.turn];
    final ally = s.h[s.turn ^ 2];
    final nextFoe = s.h[(s.turn + s.rules.direction.step) & 3];
    final farFoe = s.h[(s.turn - s.rules.direction.step) & 3];
    final leads = <int, BitMove>{};
    BitMove? lowSingle, combo, control, feed;
    var bestComboLen = 1;
    for (final m in me.moves) {
      if (m.mask == me.mask) {
        leads[m.mask] = m;
        break;
      }
      if (m.split >= 65 && me.count > 5) continue;
      if (!m.bomb) {
        if (m.size == 1 && lowSingle == null) lowSingle = m;
        if (m.size > bestComboLen) {
          bestComboLen = m.size;
          combo = m;
        }
        if (!nextFoe.can(m.play) && !farFoe.can(m.play)) {
          if (control == null || m.points > control.points) control = m;
        }
        if (ally.out != null &&
            ally.out!.beats(m.play, s.rules) &&
            !nextFoe.can(m.play)) {
          feed ??= m;
        }
      }
    }
    for (final m in [feed, combo, control, lowSingle]) {
      if (m != null) leads[m.mask] = m;
    }
    if (leads.isEmpty) leads[me.moves.first.mask] = me.moves.first;

    var best = us ? -1e9 : 1e9;
    for (final m in leads.values) {
      final next = SimPos.copy(s)..step(m);
      final v = eval(next, depth + 1, alpha, beta, tricksLeft);
      if (us ? v > best : v < best) best = v;
      if (us) {
        alpha = math.max(alpha, best);
      } else {
        beta = math.min(beta, best);
      }
      if (alpha >= beta) break;
    }
    return best;
  }
}

double _projectTrickFallback(SimPos s, bool partnerIsOmni, int origin) {
  var accum = 0.0;
  final styles = partnerIsOmni ? const [3, 4, 5, 1, 2] : const [6, 7, 1, 2, 0];
  for (final k in styles) {
    final q = SimPos.copy(s);
    while (!q.done && q.table != null) {
      final st = (!partnerIsOmni && q.turn == (origin ^ 2)) ? 6 : k;
      q.step(q.policy(st));
    }
    if (!q.done) quiesce(q);
    accum += q.margin + (q.done ? 0 : equityFuture(q));
  }
  return accum / styles.length;
}

const _omniTeamStyles = [
  [0, 0, 0, 0],
  [1, 1, 1, 1],
  [2, 2, 2, 2],
  [3, 3, 3, 3],
  [4, 4, 4, 4],
  [5, 5, 5, 5],
  [4, 5, 0, 3],
  [3, 4, 1, 5],
  [4, 3, 2, 4],
  [5, 1, 3, 2],
  [4, 2, 4, 1],
  [3, 4, 5, 3],
  [3, 5, 4, 5],
  [5, 4, 3, 4],
  [4, 3, 5, 3],
  [4, 4, 3, 4],
];

/// When partner is a public-info seat (Human / Standard / Easy / Legacy),
/// role 2 (partner) NEVER gets omniscient styles 3..5 in rollouts!
const _publicPartnerRolloutStyles = [
  [3, 6, 6, 6],
  [4, 6, 6, 6],
  [5, 6, 6, 6],
  [4, 7, 7, 7],
  [3, 1, 6, 2],
  [4, 2, 7, 1],
  [5, 6, 0, 6],
  [4, 0, 0, 0],
  [3, 4, 6, 5],
  [4, 5, 6, 3],
  [5, 3, 7, 4],
  [4, 4, 1, 4],
  [3, 3, 2, 3],
  [4, 1, 1, 1],
  [3, 2, 2, 2],
  [4, 6, 0, 7],
];

double _rolloutUtility(int x) => x.clamp(-145, 145) + 24.0 * x.sign;

int _runRollout(SimPos root, BitMove? first, List<int> styles) {
  final s = SimPos.copy(root)..step(first);
  while (!s.done) {
    final style = styles[((s.turn - root.turn) * s.rules.direction.step) & 3];
    s.step(s.policy(style));
  }
  return s.margin;
}

int _runStandardRollout(
  GameView v,
  List<List<PlayingCard>> hands,
  List<PlayingCard>? firstCards,
  List<PlayingCard> played,
) {
  final us = Team.values[v.seats.indexOf(v.player) % 2];
  final them = Team.values[1 - us.index];
  final now = DateTime.utc(2000);
  final deal = Deal.forecast(v, hands);
  List<int>? action = firstCards == null
      ? null
      : [for (final c in firstCards) c.id];
  while (true) {
    if (action == null) {
      deal.pass(now);
    } else {
      final result = deal.play(action, now).$2;
      if (result != null) {
        return v.scores[us]!.totalScore -
            v.scores[them]!.totalScore +
            result.scores[us]!.totalScore -
            result.scores[them]!.totalScore;
      }
    }
    final id = deal.turn;
    action = std_orig.advancedMove(
      GameView(
        player: id,
        seats: deal.seats,
        rules: deal.rules,
        phase: Phase.playing,
        ready: const {},
        offline: const {},
        game: v.game,
        trick: deal.trick,
        turn: id,
        pendingScore: deal.book.pendingScore,
        cumulativeScores: v.cumulativeScores,
        gameOutcome: null,
        matchOutcome: null,
        scores: deal.book.scores,
        ownHand: deal.hand(id),
        remaining: deal.remaining,
        table: deal.table,
        passed: deal.passed,
        finishOrder: deal.finishOrder,
      ),
      played: [...played, ...deal.played],
    );
  }
}

/// Top-level Next-Gen Full-Information ("进阶") AI Entry Point.
/// Set [teamPlan] ONLY when both allied seats are registered Hard AIs.
/// When [teamPlan] is null, partner is treated as an independent public-info player.
List<int>? omniMove(
  GameView v, {
  required List<List<PlayingCard>> hands,
  List<PlayingCard> played = const [],
  TeamPlan? teamPlan,
}) {
  if (v.turn != v.player || v.phase != Phase.playing) {
    throw StateError('Not the acting player');
  }
  final seat = v.seats.indexOf(v.player);
  final partnerIsOmni = teamPlan != null;
  final mateCards = hands[seat ^ 2];
  if (teamPlan != null && mateCards.isNotEmpty) {
    teamPlan.take(v, mateCards, played);
  }

  final hand = v.ownHand, rules = v.rules;
  final rp = RuleProfile(rules);
  final last = v.table.lastOrNull;
  final orderedHand = preserveSuitedOrder(hand, rules);
  final options = legalShapes(orderedHand, rules, last?.play);
  if (options.isEmpty) return null;
  List<int> ids(List<PlayingCard> cards) => [for (final c in cards) c.id];

  final left = hands.fold<int>(0, (n, h) => n + h.length);
  final exactWindow = left <= 18;
  final all = options.values.first;
  final teammateLeads = last?.player == v.seats[seat ^ 2];
  final goingOut = all.length == hand.length;
  final enemyLeftoverPts =
      hands[seat ^ 1].fold<int>(0, (a, c) => a + c.points) +
      hands[seat ^ 3].fold<int>(0, (a, c) => a + c.points);
  final finishLoses =
      goingOut &&
      mateCards.isEmpty &&
      terminalMarginIfFinishNow(v, all, enemyLeftoverPts) < 0;
  if (goingOut && !exactWindow) {
    if (!finishLoses || (options.length <= 1 && v.freeLead)) {
      return ids(all);
    }
  }

  // Only the opponent between us and partner still gets a reply. Raising
  // would reopen the trick for the opponent who already passed.
  final nextOpp = hands[(seat + rules.direction.step) % 4];
  final firstOut = Play.legal(nextOpp, rules);
  final mateOut = Play.legal(mateCards, rules);
  if (teammateLeads &&
      !goingOut &&
      mateOut != null &&
      legalShapes(nextOpp, rules, last!.play).isEmpty) {
    teamPlan?.store(v, const {});
    return null;
  }

  // 1) Exact team alpha-beta solver for all endgames up to 18 total cards!
  if (exactWindow) {
    final rootPos = SimPos(v, hands);
    final solver = ExactEndgameSolver(left <= 14 ? 10000 : 18000);
    // Keep the lead with partner on equal minimax scores. A strictly
    // better result still beats passing, as does a tied immediate exit.
    final passFirst =
        teammateLeads &&
        !goingOut &&
        !(firstOut?.beats(last!.play, rules) ?? false);
    final entries = <List<PlayingCard>?>[
      if (passFirst) null,
      ...options.values,
      if (!v.freeLead && !passFirst) null,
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
      teamPlan?.store(v, const {});
      return exactChoice == null ? null : ids(exactChoice);
    } on SearchBudgetExceeded {
      // Incomplete exact search falls through cleanly to full tactical evaluation.
    }
  }

  String at(int offset) => v.seats[(seat + rules.direction.step * offset) % 4];
  final mate = at(2);
  final enemies = [
    for (final i in [1, 3])
      if (v.remaining[at(i)]! > 0) v.remaining[at(i)]!,
  ];
  final danger = enemies.reduce(math.min);
  final pot = v.pendingScore;
  final farOpp = hands[(seat - rules.direction.step) % 4];
  final rivals = [
    for (final cards in [nextOpp, farOpp])
      legalShapes(cards, rules).keys.toList(),
  ];
  final otherOut = Play.legal(farOpp, rules);
  bool beats(Play? reply, Play p) => reply != null && reply.beats(p, rules);
  bool canReply(int i, Play p) => rivals[i].any((x) => x.beats(p, rules));

  final canYield =
      mateOut != null &&
      last != null &&
      !v.passed.contains(mate) &&
      mateOut.beats(last.play, rules) &&
      !rivals[0].any(
        (q) => q.beats(last.play, rules) && !mateOut.beats(q, rules),
      );
  final mateNext = v.remaining[at(1)] == 0;
  if (canYield && (mateNext || !canReply(0, last.play))) {
    teamPlan?.store(v, const {});
    return null;
  }

  final unknown = rankCounts(Deck.cards);
  for (final c in [...hand, ...mateCards, ...played]) {
    unknown[c.rank.index]--;
  }
  final counts = rankCounts(hand);
  final sets = rp.countEnabled510kSets(hand, counts);
  final plan = HandPlan(rules);
  final leads = plan.turns(counts, sets);
  final closing = leads <= 3;
  final contested = pot >= 15 || danger <= 3;
  final threat =
      last != null &&
      (beats(firstOut, last.play) ||
          (!teammateLeads && beats(otherOut, last.play)));

  final mateReplies = mateCards.isEmpty
      ? const <Play>[]
      : legalShapes(mateCards, rules).keys.toList();
  final cover = mateReplies.where((p) => p.bomb != null).toList();
  final mateCounts = rankCounts(mateCards);
  final matePlan = HandPlan(rules);
  final mateFinish =
      mateCards.isNotEmpty &&
      matePlan.turns(
            mateCounts,
            rp.countEnabled510kSets(mateCards, mateCounts),
          ) <=
          2;

  bool safe(Play p) => !canReply(0, p) && !canReply(1, p);

  // Do NOT waste tempo or disrupt partner's exit route when teammate leads
  // unless an opponent threatens an immediate finish or we are closing out!
  if (teammateLeads &&
      (!goingOut || finishLoses) &&
      !threat &&
      (!closing || !canReply(0, last!.play))) {
    teamPlan?.store(v, const {});
    return null;
  }

  final earlyLowPot = played.length < 36 && pot < 10 && !threat;
  final conserve = !closing && danger > 4 && !threat && !mateFinish;
  final cheapTrick = conserve && pot < 10;
  final jokerBombs = rp.jokerSets(counts);
  final hasSpare = rp.hasSpareBomb(hand, counts);
  final lowLead =
      cheapTrick &&
      v.freeLead &&
      options.keys.any((q) {
        if (q.bomb != null || q.rank == null) return false;
        final qRank = q.pattern == Pattern.pair
            ? rules.pairOrder.indexOf(q.rank!)
            : q.rank!.index;
        if (qRank >= 10) return false;
        final c = counts[q.rank!.index];
        if (c >= 4 && rp.hasOrdinaryBombUpTo(c)) return false;
        if (sets > 0 && (q.rank == Rank.five || q.rank == Rank.ten)) {
          return false;
        }
        return true;
      });
  final mateCanTake =
      last != null &&
      !teammateLeads &&
      !v.passed.contains(mate) &&
      mateReplies.any(
        (p) =>
            p.beats(last.play, rules) &&
            !canReply(0, last.play) &&
            (p.bomb != null || !canReply(1, p)),
      );

  final candidates = <List<PlayingCard>?, double>{if (!v.freeLead) null: 0};
  List<PlayingCard>? bestBridgeFeed;
  var bestBridgeScore = double.negativeInfinity;
  List<PlayingCard>? bestNaturalAssist;
  var bestAssistScore = double.negativeInfinity;
  List<PlayingCard>? bestSecureCash;
  var bestCashScore = double.negativeInfinity;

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
    final remainingSets = cost == 0 || sets == 0
        ? sets
        : rp.countEnabled510kSets(hand, rest, cards);
    final turns = plan.turns(rest, remainingSets);
    final top = isTopPublic(p, unknown, rules);
    final trump = bomb != null;
    final strength = math.max(0, rp.activeStrength(bomb));
    final higherBombs = rp.higherEnabledBombs(bomb);
    final feed = mateOut != null && mateOut.beats(p, rules);
    // Unstoppable bridge feed: even if nextOpp replies, every legal reply of
    // nextOpp is STILL beaten by mateOut!
    final unstoppableFeed =
        feed &&
        !rivals[0].any((q) => q.beats(p, rules) && !mateOut.beats(q, rules));
    final supported =
        feed ||
        (v.freeLead &&
            mateReplies.any(
              (reply) =>
                  reply.beats(p, rules) &&
                  (!canReply(1, reply) || isTopPublic(reply, unknown, rules)),
            ));
    final strong = top || trump || rank >= 11;
    final backed = trump && cover.any((b) => b.beats(p, rules));
    final secure = safe(p);
    final cash = trump && cost >= 25;

    if (conserve &&
        pot == 10 &&
        trump &&
        hand.length >= 14 &&
        (!hasSpare || gain > 0 || (cash && !secure && !backed)) &&
        !(secure && cash)) {
      continue;
    }

    final near = turns == 1;
    final urgency = threat || danger <= 2;
    var score = 21.0 * (leads - turns) + length * 3 + gain * .95;
    var broken = false;
    for (var r = 0; r < rest.length; r++) {
      if (rest[r] == 0 || rest[r] == counts[r]) continue;
      if (counts[r] >= 4 && rp.hasOrdinaryBombUpTo(counts[r])) {
        broken = true;
        score -= 65;
        if (counts[r] >= 6) {
          score -= rp.maxOrdinaryBonus(counts[r]);
        }
      } else if (counts[r] >= 3 && rp.anyTripleCombo) {
        score -= 12;
      } else if (counts[r] >= 2 && rp.anyPairCombo) {
        score -= 7;
      }
    }
    if (rp.fourJokersAllowed &&
        counts[Rank.smallJoker.index] == 2 &&
        counts[Rank.bigJoker.index] == 2 &&
        bomb != Bomb.fourJokers &&
        (rest[Rank.smallJoker.index] < 2 || rest[Rank.bigJoker.index] < 2)) {
      score -= rules.bonus(Bomb.fourJokers) + 75;
    }
    final spentJokers =
        bomb != Bomb.joker &&
        bomb != Bomb.fourJokers &&
        rp.jokerSets(rest) < jokerBombs;
    final spentSet =
        cost > 0 && remainingSets < sets && !(trump && p.rank == null);

    final mateSafe =
        teammateLeads &&
        (last!.play.bomb != null || isTopPublic(last.play, unknown, rules));
    if (teammateLeads) {
      if (!threat &&
          (!goingOut || finishLoses) &&
          (mateSafe || !near || hand.length > 8)) {
        continue;
      }
    }

    if (conserve && !trump && (spentJokers || spentSet)) {
      score -= spentJokers ? 48 : 23;
    }
    if (near) score += strong ? 56 : 17;
    if (secure && (closing || danger <= 5)) {
      score += cost * (rules.countLeftovers ? 1.2 : 2.0) + (near ? 85 : 12);
    }
    if (cash && !secure) {
      score -= backed ? 12 : (rules.countLeftovers ? 42 : 30);
    }
    if (rules.countLeftovers &&
        cost > 0 &&
        !trump &&
        !secure &&
        !unstoppableFeed) {
      // Under countLeftovers, gifting a point card to opponents is a 2x swing!
      score -= cost * (supported ? 0.45 : 1.15);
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
      if (gain > 0 && !closing && danger > 6 && !mateFinish) {
        score -= gain * .95 + 48;
      }
      if (supported && !trump) score += 7;
      if (enemies.contains(length) && !strong) score -= 85;
      if (near && !strong && !feed) score -= 18;
      if (near && strong) score += 35;
    } else {
      if (teammateLeads) score -= 55;
      if (canYield && !unstoppableFeed) score -= 85;
      if (feed) score += 66 + cost;
      if (mateCanTake && !near && !unstoppableFeed && !urgency && !secure) {
        score -= trump ? 12 : 6;
      }
      if (urgency) score += strong ? 56 : 17;
      if (trump) {
        score -= 62 + strength * 3;
        score += pot * (rules.countLeftovers ? 2.45 : 2.2);
        if (gain > 0 && !closing && danger > 6 && pot < 20 && !mateFinish) {
          score -= gain * .95;
        }
        if (cost > 0 && !secure && higherBombs >= 6) score -= 10;
        if (closing) score += 22;
        if (mateFinish && pot >= 10) score += 12;
      } else {
        score += contested ? rank * 1.25 : -rank * .62;
        score += top && contested ? 12 : 0;
        if (!strong) score -= cost * 1.6;
        if (strong && pot > 0) score += pot * .6;
      }
    }

    final nextStops = canReply(0, p);
    final sendsOut = unstoppableFeed;
    final givesAway = beats(firstOut, p) || (!sendsOut && beats(otherOut, p));
    if (sendsOut) score += (!nextStops ? 225 : 195) + cost * 2;
    if (givesAway) score -= 195 + pot * 2;
    if (!nextStops && supported && !broken && mateFinish) score += 18;
    if (!secure && !sendsOut && !broken) {
      final normalReply = rivals.any(
        (set) => set.any((q) => q.bomb == null && q.beats(p, rules)),
      );
      if (!normalReply && !trump && closing) score += 10;
      if (cash && !backed) score -= 12;
    }
    if (secure && !broken) {
      if (!v.freeLead && pot >= 15) score += pot * .75;
      if (trump && !closing && danger > 5 && pot < 12 && gain == 0) {
        score -= 20;
      }
    }
    if (last != null && threat && !givesAway && !teammateLeads) score += 68;

    if (conserve) {
      if (trump && !v.freeLead) {
        if (pot >= 15 && !broken) {
          score += secure ? 42 : 18;
          if (!secure && !backed) score -= 20 + cost * 1.4;
        } else if (pot == 10) {
          score -= 18 + strength * 3;
        }
      }
      if (pot < 10 && !trump && rank >= Rank.ace.index && !feed) {
        score -= (rank - 10) * 9 + (top ? 9 : 0);
      }
    }
    if (length == hand.length) {
      score += finishLoses ? -175 : 250;
    }
    if (cheapTrick && (!v.freeLead || lowLead) && (broken || spentJokers)) {
      continue;
    }

    candidates[cards] = score;
    if (sendsOut && !broken && score > bestBridgeScore) {
      bestBridgeScore = score;
      bestBridgeFeed = cards;
    }
    if (v.freeLead &&
        !trump &&
        !broken &&
        !givesAway &&
        !rivals[0].any((q) => q.bomb == null && q.beats(p, rules)) &&
        mateReplies.any((q) => q.bomb == null && q.beats(p, rules)) &&
        score > bestAssistScore) {
      bestAssistScore = score;
      bestNaturalAssist = cards;
    }
    if (secure &&
        !broken &&
        (!trump || pot >= 15 || closing) &&
        (cost >= 10 || length >= 3) &&
        score > bestCashScore) {
      bestCashScore = score;
      bestSecureCash = cards;
    }
  }

  if (candidates.length <= 1) {
    final only = candidates.keys.firstOrNull;
    teamPlan?.store(v, const {});
    return only == null ? null : ids(only);
  }

  // Build diversified tactical shortlist so sharp feeds/locks are never truncated.
  final ordered = candidates.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  final cap = left <= 32 ? 7 : 5;
  final shortlist = ordered.take(cap).toList();
  void ensureCandidate(List<PlayingCard>? c) {
    if (c == null) {
      if (candidates.containsKey(null) &&
          !shortlist.any((e) => e.key == null)) {
        shortlist.add(MapEntry(null, candidates[null]!));
      }
      return;
    }
    if (candidates.containsKey(c) &&
        !shortlist.any((e) => identical(e.key, c))) {
      shortlist.add(MapEntry(c, candidates[c]!));
    }
  }

  if (!v.freeLead) ensureCandidate(null);
  ensureCandidate(bestBridgeFeed);
  ensureCandidate(bestNaturalAssist);
  ensureCandidate(bestSecureCash);

  final root = SimPos(v, hands);
  final styles = partnerIsOmni ? _omniTeamStyles : _publicPartnerRolloutStyles;
  final extraTricks = left <= 32 ? 1 : 0;
  final nodeBudget = left <= 32 ? 780 : 600;

  List<PlayingCard>? bestChoice;
  var bestTotal = -1e9;
  Map<String, List<int>?> bestSchedule = const {};

  final fast =
      root.h[root.turn].power.turns <= 2 ||
      root.h[root.turn ^ 2].power.turns <= 2;
  final urgentEnemy =
      root.h[root.turn ^ 1].power.turns <= 2 ||
      root.h[root.turn ^ 3].power.turns <= 2;
  final highPot = root.pot >= 15;
  final baseTacticalWeight = (fast || urgentEnemy)
      ? 0.68
      : highPot
      ? 0.82
      : 0.75;
  final tacWeight = left <= 24 ? baseTacticalWeight * 0.55 : baseTacticalWeight;

  for (final e in shortlist) {
    final m = root.byCards(e.key);
    var global = 0.0;
    for (final st in styles) {
      global += _rolloutUtility(_runRollout(root, m, st));
    }
    global /= styles.length;
    if (!partnerIsOmni) {
      // Anchor 28% of global rollout to exact canonical Standard public-info
      // continuation so Hard AI stays synchronized with Standard/Human partners!
      final stdScore = _rolloutUtility(
        _runStandardRollout(v, hands, e.key, played),
      );
      global = 0.72 * global + 0.28 * stdScore;
    }

    final next = SimPos.copy(root)..step(m);
    final tree = _TacticalTree(
      root.turn,
      partnerIsOmni,
      played,
      nodeBudget,
      extraTricks,
    );
    double local;
    try {
      local = tree.eval(next, 0, -1e9, 1e9, extraTricks);
    } on SearchBudgetExceeded {
      local = _projectTrickFallback(next, partnerIsOmni, root.turn);
    }
    final tactical = local.clamp(-160, 160).toDouble();
    final effTacWeight = partnerIsOmni ? tacWeight : tacWeight * 0.62;
    final priorWeight = partnerIsOmni ? 0.15 : 0.18;
    var total =
        global * (1.0 - effTacWeight) +
        effTacWeight * tactical +
        (e.value - ordered.first.value).clamp(-140, 0) * priorWeight;

    if (teammateLeads && !threat && !goingOut && e.key == null) {
      total += mateFinish ? 14 : 7;
    }
    if (teamPlan != null && teamPlan.suggests(e.key)) {
      total += (fast || urgentEnemy)
          ? 2.0
          : highPot
          ? 7.0
          : 4.0;
    }

    if (total > bestTotal) {
      bestTotal = total;
      bestChoice = e.key;
      bestSchedule = (teamPlan != null && tree.remaining >= 0)
          ? tree.schedule
          : const {};
    }
  }
  teamPlan?.store(v, bestSchedule);
  return bestChoice == null ? null : ids(bestChoice);
}
