import 'dart:math';

import '../cards/deck.dart';
import '../config/rule_config.dart';
import '../rules/play.dart';
import '../scoring/score.dart';
import '../state/game_view.dart';

/// One deal. Only the enclosing match can expose actions to players.
final class Deal {
  Deal(this.seats, this.rules, int number, Random random)
    : _hands = Deck.deal(random: random),
      book = ScoreBook(rules, number),
      _seat = random.nextInt(Deck.playerCount);

  /// Detached simulation. A forecast has no path back into a live GameEngine.
  /// Keep only the current incumbent. Its passes reset on any new play.
  Deal.forecast(GameView view, List<List<PlayingCard>> sample)
    : seats = view.seats,
      rules = view.rules,
      _hands = [for (final hand in sample) List.of(hand)],
      book = ScoreBook.forecast(view.rules, view.game, view.pendingScore),
      _seat = view.seats.indexOf(view.player) {
    if (view.table.isNotEmpty) table.add(view.table.last);
    finishOrder.addAll(view.finishOrder);
    passed.addAll(view.passed);
    trick = view.trick;
  }

  /// Branch only a detached search position. Scores already earned belong
  /// to the parent edge; carry just the unpaid pot into the continuation.
  Deal.branch(Deal parent)
    : seats = parent.seats,
      rules = parent.rules,
      _hands = [for (final hand in parent._hands) List.of(hand)],
      book = ScoreBook.forecast(
        parent.rules,
        parent.book.game,
        parent.book.pendingScore,
      ),
      _seat = parent._seat {
    if (parent.table.isNotEmpty) table.add(parent.table.last);
    finishOrder.addAll(parent.finishOrder);
    passed.addAll(parent.passed);
    trick = parent.trick;
  }

  final List<String> seats;
  final RuleConfig rules;
  final ScoreBook book;
  final List<List<PlayingCard>> _hands;
  final table = <TablePlay>[];
  final played = <PlayingCard>[];
  final passed = <String>{};
  final finishOrder = <String>[];
  int trick = 1;
  int _seat;
  String get turn => seats[_seat];

  List<PlayingCard> hand(String player) => _hands[seats.indexOf(player)];
  Map<String, int> get remaining => {
    for (final id in seats) id: hand(id).length,
  };
  Team teamOf(String id) => Team.values[seats.indexOf(id) % 2];

  ScoreContext _context(String player, DateTime at) =>
      (player: player, team: teamOf(player), trick: trick, at: at);

  (TablePlay, GameResult?) play(List<int> ids, DateTime at) {
    final player = turn;
    final hand = _hands[_seat];
    final selected = ids.toSet();
    if (selected.length != ids.length) {
      throw const RuleViolation(Violation.duplicateCard);
    }
    final cards = hand.where((c) => selected.contains(c.id)).toList();
    if (cards.length != ids.length) {
      throw const RuleViolation(Violation.notOwned);
    }
    final play = Play.legal(cards, rules);
    if (play == null) throw const RuleViolation(Violation.invalidPlay);
    if (table.isNotEmpty && !play.beats(table.last.play, rules)) {
      throw const RuleViolation(Violation.tooWeak);
    }

    // Commit only after all checks have succeeded.
    hand.removeWhere((card) => selected.contains(card.id));
    passed.clear();
    final accepted = TablePlay(player, play, cards);
    table.add(accepted);
    played.addAll(cards);
    final context = _context(player, at);
    book.record(context, play, cards);
    if (hand.isNotEmpty) {
      _advance();
      return (accepted, null);
    }

    finishOrder.add(player);

    _seat = (_seat + Deck.playerCount ~/ 2) % Deck.playerCount;
    final ended = _hands[_seat].isEmpty;
    _settle(context, ended: ended);
    if (!ended) return (accepted, null);

    if (rules.countLeftovers) {
      for (final id in seats) {
        if (this.hand(id).isNotEmpty) {
          book.creditLeftovers(_context(id, at), this.hand(id));
        }
      }
    }
    book.finish(context, finishOrder.indexOf(turn) + 1, finishOrder.length);
    // Reveal discarded cards only after scoring. Keep live hands empty.
    final result = GameResult(book, finishOrder, {
      for (final id in seats)
        if (this.hand(id).isNotEmpty) id: this.hand(id),
    });
    for (final hand in _hands) {
      hand.clear();
    }
    return (accepted, result);
  }

  void pass(DateTime at) {
    if (table.isEmpty) throw const RuleViolation(Violation.mustLead);
    passed.add(turn);
    _advance();
    // Since a new play clears passes, reaching the leader means everyone
    // else still holding cards has passed on this exact play.
    if (turn == table.last.player) _settle(_context(turn, at));
  }

  void _advance() {
    do {
      _seat = (_seat + rules.direction.step) % Deck.playerCount;
    } while (_hands[_seat].isEmpty);
  }

  void _settle(ScoreContext winner, {bool ended = false}) {
    book.settle(winner);
    table.clear();
    passed.clear();
    if (!ended) trick++;
  }
}
