import '../cards/deck.dart';
import '../config/rule_config.dart';
import '../rules/play.dart';

enum Team { a, b }

enum Outcome {
  teamA,
  teamB,
  draw;

  static Outcome compare(int a, int b) => a == b
      ? draw
      : a > b
      ? teamA
      : teamB;
}

enum ScoreSource { pending, capture, bomb, finish, leftover }

final class ScoreEntry {
  ScoreEntry({
    required this.game,
    required this.trick,
    required this.at,
    required this.player,
    required this.team,
    required this.source,
    required this.points,
    this.bomb,
    Iterable<int> cardIds = const [],
  }) : cardIds = List.unmodifiable(cardIds);

  final int game, trick, points;
  final DateTime at;
  final String player;
  final Team team;
  final ScoreSource source;
  final Bomb? bomb;
  final List<int> cardIds;
}

final class TeamScore {
  const TeamScore({
    this.capturedScore = 0,
    this.bombBonus = 0,
    this.finishBonus = 0,
    this.leftoverScore = 0,
  });

  final int capturedScore, bombBonus, finishBonus, leftoverScore;
  int get totalScore => capturedScore + bombBonus + finishBonus + leftoverScore;

  TeamScore credit(ScoreSource source, int points) => TeamScore(
    capturedScore: capturedScore + (source == ScoreSource.capture ? points : 0),
    bombBonus: bombBonus + (source == ScoreSource.bomb ? points : 0),
    leftoverScore:
        leftoverScore + (source == ScoreSource.leftover ? points : 0),
    finishBonus: finishBonus + (source == ScoreSource.finish ? points : 0),
  );
}

final class GameResult {
  GameResult(
    ScoreBook book,
    List<String> order, [
    Map<String, List<PlayingCard>> unplayed = const {},
    this.surrendered,
  ]) : leftovers = Map.unmodifiable({
         for (final e in unplayed.entries)
           e.key: List<PlayingCard>.unmodifiable(e.value),
       }),
       scores = Map.unmodifiable(book.scores),
       entries = List.unmodifiable(book.entries),
       finishOrder = List.unmodifiable(order);

  final Map<Team, TeamScore> scores;
  final List<ScoreEntry> entries;
  final List<String> finishOrder;
  final Map<String, List<PlayingCard>> leftovers;
  final Team? surrendered;
  Outcome get outcome => switch (surrendered) {
    Team.a => Outcome.teamB,
    Team.b => Outcome.teamA,
    null => Outcome.compare(
      scores[Team.a]!.totalScore,
      scores[Team.b]!.totalScore,
    ),
  };
}

/// Held privately by the host. Pending points never enter a team total directly.
final class ScoreBook {
  ScoreBook(this.rules, this.game);
  ScoreBook.forecast(this.rules, this.game, int pending) : _pending = pending;

  final RuleConfig rules;
  final int game;
  final _scores = {for (final team in Team.values) team: const TeamScore()};
  final _entries = <ScoreEntry>[];
  int _pending = 0;
  int get pendingScore => _pending;
  Map<Team, TeamScore> get scores => Map.unmodifiable(_scores);
  List<ScoreEntry> get entries => List.unmodifiable(_entries);

  static const finishRewards = {(1, 2): 50, (1, 3): 20, (2, 3): 0};

  void record(ScoreContext context, Play play, List<PlayingCard> cards) {
    final points = cards.fold<int>(0, (sum, card) => sum + card.points);
    if (points > 0) {
      _add(
        context,
        ScoreSource.pending,
        points,
        cards: cards.where((c) => c.points > 0),
      );
    }
    final bonus = rules.bonus(play.bomb);
    if (bonus > 0) {
      _add(context, ScoreSource.bomb, bonus, cards: cards, bomb: play.bomb);
    }
  }

  void settle(ScoreContext winner) {
    if (_pending > 0) _add(winner, ScoreSource.capture, _pending);
    _pending = 0;
  }

  void creditLeftovers(ScoreContext holder, List<PlayingCard> cards) {
    final points = cards.fold<int>(0, (sum, card) => sum + card.points);
    // Keep unplayed card IDs out of the public score ledger.
    if (points > 0) _add(holder, ScoreSource.leftover, points);
  }

  void finish(ScoreContext winner, int firstPlace, int secondPlace) {
    _add(winner, ScoreSource.finish, finishRewards[(firstPlace, secondPlace)]!);
  }

  void _add(
    ScoreContext context,
    ScoreSource source,
    int points, {
    Iterable<PlayingCard> cards = const [],
    Bomb? bomb,
  }) {
    _entries.add(
      ScoreEntry(
        game: game,
        trick: context.trick,
        at: context.at,
        player: context.player,
        team: context.team,
        source: source,
        points: points,
        cardIds: cards.map((c) => c.id),
        bomb: bomb,
      ),
    );
    if (source == ScoreSource.pending) {
      _pending += points;
    } else {
      _scores[context.team] = _scores[context.team]!.credit(source, points);
    }
  }
}

typedef ScoreContext = ({String player, Team team, int trick, DateTime at});
