import 'dart:math';

import '../cards/deck.dart';
import '../config/rule_config.dart';
import '../scoring/score.dart';
import '../state/game_view.dart';
import 'deal.dart';

/// Host-only authority for a single match. The caller authenticates each ID.
final class GameEngine {
  factory GameEngine({
    required String host,
    required List<String> players,
    RuleConfig? rules,
    Iterable<String> computers = const [],
    bool recordMoves = true,
    Random? random,
    DateTime Function()? clock,
  }) {
    if (players.length != Deck.playerCount ||
        players.toSet().length != Deck.playerCount ||
        players.any((id) => id.trim().isEmpty) ||
        !players.contains(host)) {
      throw ArgumentError('Expected four distinct players including the host');
    }
    final config = rules ?? RuleConfig();
    final rng = random ?? Random.secure();
    final seats = players.toList();
    if (config.teamMode == TeamMode.random) seats.shuffle(rng);
    return GameEngine._(
      host,
      List.unmodifiable(seats),
      config,
      rng,
      clock ?? DateTime.now,
      Set.unmodifiable(computers),
      recordMoves,
    );
  }

  GameEngine._(
    this.host,
    this.seats,
    this.rules,
    this._random,
    this._clock,
    this._computers,
    this._recordMoves,
  );

  final Set<String> _computers;
  final bool _recordMoves;
  final _moves = <PublicMove>[];

  // A team can have one pending vote. The second distinct vote ends the match.
  final _votes = <Team, String>{};

  Surrender? _option(String actor) {
    if (phase != Phase.playing || _computers.contains(actor)) return null;
    final team = _deal!.teamOf(actor);
    final partner = seats[(seats.indexOf(actor) + 2) % 4];
    if (_computers.contains(partner)) {
      final vsAI = _computers.any((id) => _deal!.teamOf(id) != team);
      return actor == host && vsAI ? Surrender.direct : null;
    }
    final vote = _votes[team];
    if (vote == null) return Surrender.vote;
    return vote == actor ? Surrender.withdraw : Surrender.accept;
  }

  void surrender(String actor, Surrender action, {bool decline = false}) {
    _checkPlayer(actor);
    final option = _option(actor);
    // Both teammates may send a first vote before either sees the other's.
    final simultaneous = action == Surrender.vote && option == Surrender.accept;
    if ((action != option && !simultaneous) ||
        (decline && action != Surrender.accept)) {
      throw const RuleViolation(Violation.wrongPhase);
    }
    final deal = _deal!;
    final team = deal.teamOf(actor);
    if (decline || option == Surrender.withdraw) {
      _votes.remove(team);
    } else if (option == Surrender.vote) {
      _votes[team] = actor;
    } else {
      _history.add(GameResult(deal.book, deal.finishOrder, const {}, team));
      _votes.clear();
      _phase = Phase.ended;
    }
  }

  final String host;
  final List<String> seats;
  final RuleConfig rules;
  final Random _random;
  final DateTime Function() _clock;
  final _ready = <String>{};
  final _offline = <String>{};
  final _history = <GameResult>[];
  Phase _phase = Phase.waiting;
  bool _hostPaused = false;
  Deal? _deal;

  // A reconnect must never release the host's own pause.
  Phase get phase =>
      _phase == Phase.playing && (_hostPaused || _offline.isNotEmpty)
      ? Phase.paused
      : _phase;
  String? get turn => switch (phase) {
    Phase.playing || Phase.paused => _deal!.turn,
    _ => null,
  };
  List<GameResult> get history => List.unmodifiable(_history);

  /// Public cards already played in this deal, including closed tricks.
  List<PlayingCard> get playedCards =>
      List.unmodifiable(_deal?.played ?? const <PlayingCard>[]);
  List<ScoreEntry> get ledger => _deal?.book.entries ?? const [];
  int cumulative(Team team) =>
      _history.fold(0, (sum, game) => sum + game.scores[team]!.totalScore);
  Outcome? get outcome => phase == Phase.ended
      ? (_history.last.surrendered != null
            ? _history.last.outcome
            : Outcome.compare(cumulative(Team.a), cumulative(Team.b)))
      : null;

  void setReady(String player, {bool ready = true}) {
    _checkPlayer(player);
    _requireLobby();
    if (_offline.contains(player)) throw const RuleViolation(Violation.offline);
    if (ready) {
      _ready.add(player);
    } else {
      _ready.remove(player);
    }
  }

  void start(String actor) {
    _requireHost(actor);
    _requireLobby();
    if (_offline.isNotEmpty) throw const RuleViolation(Violation.offline);
    if (!_ready.containsAll(seats)) {
      throw const RuleViolation(Violation.notReady);
    }
    _deal = Deal(seats, rules, _history.length + 1, _random);
    _votes.clear();
    _moves.clear();
    _ready.clear();
    _phase = Phase.playing;
  }

  TablePlay play(String player, List<int> cardIds, {bool timedOut = false}) {
    _requireTurn(player);
    final trick = _deal!.trick;
    final (accepted, result) = _deal!.play(cardIds, _clock().toUtc());
    if (_recordMoves) {
      _moves.add((
        trick: trick,
        seat: seats.indexOf(player),
        cards: accepted.cards,
        timedOut: timedOut,
      ));
    }
    if (result == null) return accepted;
    _history.add(result);
    _phase = _history.length == rules.targetGames
        ? Phase.ended
        : Phase.betweenGames;
    return accepted;
  }

  void pass(String player, {bool timedOut = false}) {
    _requireTurn(player);
    final trick = _deal!.trick;
    _deal!.pass(_clock().toUtc());
    if (_recordMoves) {
      _moves.add((
        trick: trick,
        seat: seats.indexOf(player),
        cards: const <PlayingCard>[],
        timedOut: timedOut,
      ));
    }
  }

  void endMatch(String actor) {
    _requireHost(actor);
    if (phase != Phase.betweenGames || rules.targetGames != null) {
      throw const RuleViolation(Violation.wrongPhase);
    }
    if (_offline.isNotEmpty) throw const RuleViolation(Violation.offline);
    _phase = Phase.ended;
  }

  void setPaused(String actor, bool value) {
    _requireHost(actor);
    if (_phase != Phase.playing) {
      throw const RuleViolation(Violation.wrongPhase);
    }
    if (_offline.isNotEmpty) throw const RuleViolation(Violation.offline);
    _hostPaused = value;
  }

  /// Called only by the host's connection monitor.
  void disconnect(String player) {
    _checkPlayer(player);
    if (_phase == Phase.ended) throw const RuleViolation(Violation.wrongPhase);
    _votes.clear();
    _offline.add(player);
    _ready.remove(player);
  }

  /// The transport must authenticate and resynchronize this peer first.
  void confirmResynced(String player) {
    _checkPlayer(player);
    _offline.remove(player);
  }

  GameView viewFor(String player) {
    _checkPlayer(player);
    final deal = _deal;
    final surrendered = phase == Phase.ended ? _history.last.surrendered : null;
    return GameView(
      moves: _moves,
      surrendered: surrendered,
      surrenderOption: _option(player),
      player: player,
      seats: seats,
      rules: rules,
      phase: phase,
      ready: Set.unmodifiable(_ready),
      offline: Set.unmodifiable(_offline),
      game: deal?.book.game ?? 0,
      trick: deal?.trick ?? 0,
      turn: turn,
      pendingScore: surrendered == null ? deal?.book.pendingScore ?? 0 : 0,
      cumulativeScores: {
        for (final team in Team.values) team: cumulative(team),
      },
      gameOutcome: switch (phase) {
        Phase.betweenGames || Phase.ended => _history.last.outcome,
        _ => null,
      },
      matchOutcome: outcome,
      scores:
          deal?.book.scores ?? const {Team.a: TeamScore(), Team.b: TeamScore()},
      ownHand: surrendered == null ? deal?.hand(player) ?? const [] : const [],
      remaining: deal?.remaining ?? {for (final id in seats) id: 0},
      table: surrendered == null ? deal?.table ?? const [] : const [],
      passed: surrendered == null ? deal?.passed ?? const {} : const {},
      finishOrder: deal?.finishOrder ?? const [],
      leftovers: switch (phase) {
        Phase.betweenGames || Phase.ended => _history.last.leftovers,
        _ => const {},
      },
    );
  }

  void _checkPlayer(String player) {
    if (!seats.contains(player)) {
      throw const RuleViolation(Violation.unknownPlayer);
    }
  }

  void _requireTurn(String player) {
    _checkPlayer(player);
    if (phase != Phase.playing) throw const RuleViolation(Violation.wrongPhase);
    if (player != turn) throw const RuleViolation(Violation.wrongTurn);
  }

  void _requireHost(String actor) {
    if (actor != host) throw const RuleViolation(Violation.hostOnly);
  }

  void _requireLobby() {
    if (phase != Phase.waiting && phase != Phase.betweenGames) {
      throw const RuleViolation(Violation.wrongPhase);
    }
  }
}
