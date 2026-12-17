import '../cards/deck.dart';
import '../config/rule_config.dart';
import '../rules/play.dart';
import '../scoring/score.dart';

enum Phase { waiting, playing, paused, betweenGames, ended }

enum Violation {
  unknownPlayer,
  hostOnly,
  wrongPhase,
  notReady,
  offline,
  wrongTurn,
  mustLead,
  notOwned,
  duplicateCard,
  invalidPlay,
  tooWeak,
}

final class RuleViolation implements Exception {
  const RuleViolation(this.reason);
  final Violation reason;

  @override
  String toString() => 'RuleViolation(${reason.name})';
}

final class TablePlay {
  TablePlay(this.player, this.play, List<PlayingCard> cards)
    : cards = List.unmodifiable(cards);

  final String player;
  final Play play;
  final List<PlayingCard> cards;
}

/// Only accepted, public actions. Empty cards denote a pass.
typedef PublicMove = ({
  int trick,
  int seat,
  List<PlayingCard> cards,
  bool timedOut,
});

enum Surrender { direct, vote, accept, withdraw }

enum HandCall { single, pair }

/// During play only ownHand contains unplayed cards. After closure the
/// remaining hands are public. Any leftover credit is already in the scores.
final class GameView {
  GameView({
    required this.player,
    required this.phase,
    required this.rules,
    required this.game,
    required this.trick,
    required this.turn,
    required this.pendingScore,
    required this.scores,
    required Map<Team, int> cumulativeScores,
    required this.gameOutcome,
    this.surrendered,
    this.surrenderOption,
    List<PublicMove> moves = const [],
    required this.matchOutcome,
    required this.seats,
    required this.ready,
    required this.offline,
    required List<PlayingCard> ownHand,
    required Map<String, int> remaining,
    required List<TablePlay> table,
    required Set<String> passed,
    required List<String> finishOrder,
    Map<String, List<PlayingCard>> leftovers = const {},
  }) : moves = List.unmodifiable(moves),
       leftovers = gameOutcome == null
           ? const {}
           : Map.unmodifiable({
               for (final e in leftovers.entries)
                 e.key: List<PlayingCard>.unmodifiable(e.value),
             }),
       cumulativeScores = Map.unmodifiable(cumulativeScores),
       ownHand = List.unmodifiable(ownHand),
       remaining = Map.unmodifiable(remaining),
       table = List.unmodifiable(table),
       passed = Set.unmodifiable(passed),
       finishOrder = List.unmodifiable(finishOrder);

  final Team? surrendered;
  final Surrender? surrenderOption;
  final List<PublicMove> moves;
  final String player;
  final Phase phase;
  final RuleConfig rules;
  final int game, trick, pendingScore;
  final String? turn;
  final List<String> seats, finishOrder;
  final Set<String> ready, offline, passed;
  final List<PlayingCard> ownHand;
  final Map<String, List<PlayingCard>> leftovers;
  final Map<String, int> remaining;
  final List<TablePlay> table;
  final Map<Team, TeamScore> scores;

  /// Only completed games count toward the match result.
  final Map<Team, int> cumulativeScores;
  final Outcome? gameOutcome, matchOutcome;
  bool get freeLead => phase == Phase.playing && table.isEmpty;

  HandCall? callFor(String id) => switch (remaining[id]) {
    1 => HandCall.single,
    2 => HandCall.pair,
    _ => null,
  };
}
