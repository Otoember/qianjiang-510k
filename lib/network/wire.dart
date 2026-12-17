import '../edition.dart';
import '../qianjiang_510k.dart';

typedef Json = Map<String, dynamic>;

abstract final class Wire {
  static const version = 'lan2/${RuleConfig.version}';
  static Json config(RuleConfig r) => {
    'direction': r.direction.name,
    'mode': r.teamMode.name,
    'games': r.targetGames,
    'turnSeconds': r.turnSeconds,
    'bonusEnabled': r.bonusEnabled,
    'countLeftovers': r.countLeftovers,
    'disabledBombs': [
      for (final b in Bomb.values)
        if (r.disabledBombs.contains(b)) b.name,
    ],
    'disabledPlays': [
      for (final p in OptionalPlay.values)
        if (r.disabledPlays.contains(p)) p.name,
    ],
    'six': r.sixBonus,
    'seven': r.sevenBonus,
    'eight': r.eightBonus,
    'royal': r.fourJokersBonus,
    'bombOrder': r.bombOrder.map((v) => v.name).toList(),
    'pairOrder': r.pairOrder.map((v) => v.name).toList(),
  };
  static RuleConfig rules(Json m) => RuleConfig(
    direction: Direction.values.byName(m['direction']),
    teamMode: TeamMode.values.byName(m['mode']),
    targetGames: m['games'],
    turnSeconds: m['turnSeconds'] ?? RuleConfig.defaultTurnSeconds,
    bonusEnabled: m['bonusEnabled'] ?? true,
    countLeftovers: m['countLeftovers'] ?? false,
    disabledBombs: {
      for (final x in m['disabledBombs'] ?? const []) Bomb.values.byName(x),
    },
    disabledPlays: {
      for (final x in m['disabledPlays'] ?? const [])
        OptionalPlay.values.byName(x),
    },
    sixBonus: m['six'],
    sevenBonus: m['seven'],
    eightBonus: m['eight'],
    fourJokersBonus: m['royal'],
    bombOrder: [for (final x in m['bombOrder']) Bomb.values.byName(x)],
    pairOrder: [for (final x in m['pairOrder']) Rank.values.byName(x)],
  );
  static Json play(TablePlay p) => {
    'by': p.player,
    'ids': [for (final c in p.cards) c.id],
    'kind': p.play.bomb?.name ?? p.play.pattern.name,
    'groups': p.play.groups,
  };
  static TablePlay readPlay(Json m) {
    final cards = [for (final i in m['ids']) Deck.cards[i as int]];
    return TablePlay(m['by'], Play.recognize(cards)!, cards);
  }

  static Json entry(ScoreEntry e) => {
    'trick': e.trick,
    'game': e.game,
    'at': e.at.millisecondsSinceEpoch,
    'player': e.player,
    'team': e.team.index,
    'source': e.source.name,
    'points': e.points,
    'bomb': e.bomb?.name,
    'ids': e.cardIds,
  };
  static ScoreEntry readEntry(Json m) => ScoreEntry(
    trick: m['trick'],
    game: m['game'],
    at: DateTime.fromMillisecondsSinceEpoch(m['at'], isUtc: true),
    player: m['player'],
    team: Team.values[m['team']],
    source: ScoreSource.values.byName(m['source']),
    points: m['points'],
    bomb: m['bomb'] == null ? null : Bomb.values.byName(m['bomb']),
    cardIds: (m['ids'] as List).cast<int>(),
  );

  // Compact seat-indexed rows keep a complete deal small on resync.
  static List<List<int>> moves(List<PublicMove> events) => [
    for (final e in events)
      [
        e.trick,
        e.seat,
        e.timedOut ? 1 : 0,
        for (final card in e.cards) card.id,
      ],
  ];

  static List<PublicMove> readMoves(List rows) => [
    for (final row in rows.cast<List>())
      (
        trick: row[0] as int,
        seat: row[1] as int,
        timedOut: row[2] == 1,
        cards: List<PlayingCard>.unmodifiable(
          row.skip(3).map((id) => Deck.cards[id as int]),
        ),
      ),
  ];

  static Json game(GameView v, {bool showResult = true}) => {
    'phase': v.phase.name,
    if (v.moves.isNotEmpty) 'moves': moves(v.moves),
    if (desktopTable && v.surrenderOption != null)
      'surrenderOption': v.surrenderOption!.name,
    if (v.surrendered != null) 'surrendered': v.surrendered!.index,
    'game': v.game,
    'trick': v.trick,
    'turn': v.turn,
    'remaining': v.remaining,
    'hand': [for (final c in v.ownHand) c.id],
    'table': v.table.map(play).toList(),
    'pending': v.pendingScore,
    'passed': v.passed.toList(),
    'order': v.finishOrder,
    if (showResult && v.gameOutcome != null && v.leftovers.isNotEmpty)
      'leftovers': {
        for (final e in v.leftovers.entries)
          e.key: [for (final c in e.value) c.id],
      },
    'scores': [
      for (final t in Team.values)
        {
          'leftover': v.scores[t]!.leftoverScore,
          'grab': v.scores[t]!.capturedScore,
          'bomb': v.scores[t]!.bombBonus,
          'finish': v.scores[t]!.finishBonus,
          'total': v.scores[t]!.totalScore,
          'sum': v.cumulativeScores[t],
        },
    ],
    'result': v.gameOutcome?.name,
    'matchResult': v.matchOutcome?.name,
  };
  static GameView view(Json m, RuleConfig config) {
    final g = m['view'] as Json;
    final scores = g['scores'] as List;
    return GameView(
      player: m['you'],
      moves: desktopTable ? readMoves(g['moves'] ?? const []) : const [],
      surrenderOption: g['surrenderOption'] == null
          ? null
          : Surrender.values.byName(g['surrenderOption']),
      surrendered: g['surrendered'] == null
          ? null
          : Team.values[g['surrendered']],
      rules: config,
      phase: Phase.values.byName(g['phase']),
      seats: List<String>.unmodifiable(m['seats']),
      ready: Set<String>.unmodifiable((m['ready'] as List).cast<String>()),
      offline: Set<String>.unmodifiable((m['offline'] as List).cast<String>()),
      game: g['game'],
      trick: g['trick'],
      turn: g['turn'],
      ownHand: [for (final i in g['hand']) Deck.cards[i as int]],
      remaining: Map<String, int>.from(g['remaining']),
      table: [for (final x in g['table']) readPlay(x)],
      pendingScore: g['pending'],
      passed: Set<String>.from(g['passed']),
      finishOrder: List<String>.from(g['order']),
      leftovers: {
        if (g['result'] != null && m['stage'] == 'result')
          for (final e
              in (g['leftovers'] as Json? ?? const <String, dynamic>{}).entries)
            e.key: [for (final id in e.value as List) Deck.cards[id as int]],
      },
      scores: Map.unmodifiable({
        for (final t in Team.values)
          t: TeamScore(
            leftoverScore: scores[t.index]['leftover'] ?? 0,
            capturedScore: scores[t.index]['grab'],
            bombBonus: scores[t.index]['bomb'],
            finishBonus: scores[t.index]['finish'],
          ),
      }),
      cumulativeScores: {
        for (final t in Team.values) t: scores[t.index]['sum'] as int,
      },
      gameOutcome: g['result'] == null
          ? null
          : Outcome.values.byName(g['result']),
      matchOutcome: g['matchResult'] == null
          ? null
          : Outcome.values.byName(g['matchResult']),
    );
  }
}
