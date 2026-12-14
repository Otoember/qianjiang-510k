import 'dart:math';

import '../core/game_engine/deal.dart';
import '../qianjiang_510k.dart';

/// Reuse the real play, pass, capture and finish logic in detached deals.
/// Everyone gets the same small, hand-only rollout policy. No sampled hand
/// is ever substituted for a live player's cards.
List<PlayingCard>? forecastMove(
  GameView v,
  List<PlayingCard> mate,
  List<PlayingCard> unseen,
  Map<List<PlayingCard>?, double> scores,
) {
  final me = v.seats.indexOf(v.player);
  final us = Team.values[me % 2], them = Team.values[1 - me % 2];
  final margin = v.scores[us]!.totalScore - v.scores[them]!.totalScore;
  final next = (me + 1) % 4, other = (me + 3) % 4;
  final count = v.remaining[v.seats[next]]!;
  if (count + v.remaining[v.seats[other]]! != unseen.length) {
    throw StateError('Incomplete public history');
  }
  final groups = scores.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  final moves = groups.take(5).toList();
  final values = List.filled(moves.length, 0.0);
  final hands = List.generate(4, (_) => <PlayingCard>[]);
  hands[me] = v.ownHand;
  hands[(me + 2) % 4] = mate;
  final forecast = _Forecast(v, [...v.ownHand, ...mate, ...unseen]);
  // Common random samples avoid favoring a move by giving it easier deals.
  final random = Random(v.game * 108 + v.trick * 4 + me);
  final rounds = count == 0 || count == unseen.length ? 1 : 6;
  for (var r = 0; r < rounds; r++) {
    unseen.shuffle(random);
    hands[next] = unseen.take(count).toList();
    hands[other] = unseen.skip(count).toList();
    for (var i = 0; i < moves.length; i++) {
      final delta = margin + forecast.run(hands, moves[i].key, us, them);
      values[i] += delta.clamp(-80, 80) + delta.sign * 45.0;
    }
  }
  var best = double.negativeInfinity, winner = 0;
  for (var i = 0; i < moves.length; i++) {
    final prior = (moves[i].value - groups.first.value).clamp(-120, 0) * .12;
    final value = values[i] / rounds + prior;
    if (value > best) {
      best = value;
      winner = i;
    }
  }
  return moves[winner].key;
}

/// Compare choices against the actual seats. For short endings try to
/// finish a team minimax search. An incomplete search never selects a move.
List<PlayingCard>? openForecast(
  GameView v,
  List<List<PlayingCard>> hands,
  Map<List<PlayingCard>?, double> scores,
  int left,
  List<int>? Function(Deal) predict,
) {
  final me = v.seats.indexOf(v.player);
  final us = Team.values[me % 2], them = Team.values[1 - me % 2];
  final forecast = _Forecast.known(v, hands);
  final ordered = scores.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  if (left <= 12) {
    try {
      return forecast.solve(Deal.forecast(v, hands), ordered, us);
    } on _SearchLimit {
      // Compare all shortlisted actions fairly with the rollout policy.
    }
  }
  final margin = v.scores[us]!.totalScore - v.scores[them]!.totalScore;
  final candidates = ordered.take(left <= 30 ? 6 : 4).toList();
  if (scores.containsKey(null) && !candidates.any((e) => e.key == null)) {
    candidates.add(MapEntry(null, scores[null]!));
  }
  var best = double.negativeInfinity;
  List<PlayingCard>? choice;
  for (final e in candidates) {
    final outcome = margin + forecast.run(hands, e.key, us, them, predict);
    final prior = (e.value - ordered.first.value).clamp(-240, 0);
    final value =
        outcome.clamp(-130, 130) +
        outcome.sign * 35.0 +
        prior * (left <= 24 ? 0.08 : 0.22);
    if (value > best) {
      best = value;
      choice = e.key;
    }
  }
  return choice;
}

class _SearchLimit implements Exception {
  const _SearchLimit();
}

class _Forecast {
  _Forecast(this.view, List<PlayingCard> cards) {
    for (var i = 0; i < cards.length; i++) {
      bits[cards[i].id] = 1 << i;
    }
  }
  _Forecast.known(this.view, List<List<PlayingCard>> hands) {
    // A seat can only lose cards, so its subset fits in 27 bits.
    for (final hand in hands) {
      for (final (i, c) in hand.indexed) {
        bits[c.id] = 1 << i;
      }
    }
  }
  final GameView view;
  final bits = List.filled(Deck.cards.length, 0);
  final choices = <(String, int), Map<Play, List<PlayingCard>>>{};
  static final _at = DateTime.utc(2000);

  int run(
    List<List<PlayingCard>> hands,
    List<PlayingCard>? first,
    Team us,
    Team them, [
    List<int>? Function(Deal)? predict,
  ]) {
    final d = Deal.forecast(view, hands);
    List<int>? action = first?.map((c) => c.id).toList();
    while (true) {
      if (action == null) {
        d.pass(_at);
      } else {
        final (_, result) = d.play(action, _at);
        if (result != null) {
          return result.scores[us]!.totalScore -
              result.scores[them]!.totalScore;
        }
      }
      action = predict == null
          ? _reply(d)?.map((c) => c.id).toList()
          : predict(d);
    }
  }

  Map<Play, List<PlayingCard>> _legal(Deal d) {
    final hand = d.hand(d.turn);
    final mask = hand.fold<int>(0, (n, c) => n | bits[c.id]);
    return choices.putIfAbsent((
      d.turn,
      mask,
    ), () => legalShapes(hand, view.rules));
  }

  int _remaining = 1500;
  List<PlayingCard>? solve(
    Deal d,
    List<MapEntry<List<PlayingCard>?, double>> moves,
    Team us,
  ) {
    var best = double.negativeInfinity;
    List<PlayingCard>? winner;
    for (final action in moves) {
      final value = _branch(d, action.key, us, best, double.infinity);
      if (value > best) {
        best = value;
        winner = action.key;
      }
    }
    return winner;
  }

  // Each branch credits only new points. A finish may transfer the lead
  // directly to the same team, so use the actor's team at every node.
  double _branch(
    Deal parent,
    List<PlayingCard>? action,
    Team us,
    double alpha,
    double beta,
  ) {
    if (--_remaining < 0) throw const _SearchLimit();
    final d = Deal.branch(parent);
    var done = false;
    if (action == null) {
      d.pass(_at);
    } else {
      done = d.play([for (final c in action) c.id], _at).$2 != null;
    }
    final scores = d.book.scores;
    final delta =
        (scores[us]!.totalScore - scores[Team.values[1 - us.index]]!.totalScore)
            .toDouble();
    if (done) return delta;
    final maxTurn = d.teamOf(d.turn) == us;
    final last = d.table.lastOrNull;
    var best = maxTurn ? double.negativeInfinity : double.infinity;
    final options = <List<PlayingCard>?>[
      for (final e in _legal(d).entries)
        if (last == null || e.key.beats(last.play, view.rules)) e.value,
      if (last != null) null,
    ];
    for (final move in options) {
      final value = delta + _branch(d, move, us, alpha - delta, beta - delta);
      if (maxTurn) {
        best = max(best, value);
        alpha = max(alpha, best);
      } else {
        best = min(best, value);
        beta = min(beta, best);
      }
      if (alpha >= beta) break;
    }
    return best;
  }

  List<PlayingCard>? _reply(Deal d) {
    final hand = d.hand(d.turn);
    final options = _legal(d);
    final last = d.table.lastOrNull;
    final friendly = last != null && d.teamOf(last.player) == d.teamOf(d.turn);
    var best = last == null ? double.negativeInfinity : 0.0;
    List<PlayingCard>? move;
    for (final MapEntry(key: p, value: cards) in options.entries) {
      if (last != null && !p.beats(last.play, view.rules)) continue;
      if (cards.length == hand.length) return cards;
      if (friendly) return null;
      final bomb = p.bomb;
      final cost = cards.fold<int>(0, (a, c) => a + c.points);
      final rank = p.rank?.index ?? 0;
      var value = 18.0 + cards.length * 6 - rank - cost * .65;
      if (bomb != null) {
        value += view.rules.bonus(bomb) - 55 + d.book.pendingScore * 2;
        if (hand.length <= 6) value += 34;
      }
      if (value > best) {
        best = value;
        move = cards;
      }
    }
    return move;
  }
}
