import 'dart:convert';
import 'dart:io';

import '../qianjiang_510k.dart';

enum CountRow { outside, hand, played }

/// The profile supplies a declarative layout, independent of the app version.
/// No code or file paths from a mod are executed.
class CardCounterMod {
  CardCounterMod._(this.rows, this.descending, this.highlightPoints);
  final List<CountRow> rows;
  final bool descending, highlightPoints;

  static Future<CardCounterMod?> installed() async {
    if (!Platform.isWindows) return null;
    final base = Platform.environment['LOCALAPPDATA'];
    if (base == null || base.isEmpty) return null;
    return load(File('$base/Qianjiang510K/mods/card-counter.json'));
  }

  static Future<CardCounterMod?> load(File file) async {
    try {
      if (await file.length() > 16384) return null;
      final config = jsonDecode(await file.readAsString());
      if (config is! Map ||
          config['schema'] != 1 ||
          config['enabled'] != true) {
        return null;
      }
      final names = config['rows'];
      if (names is! List || !names.contains('outside')) return null;
      final rows = [
        for (final name in names.toSet())
          for (final row in CountRow.values)
            if (name == row.name) row,
      ];
      return CardCounterMod._(
        List.unmodifiable(rows),
        config['descending'] != false,
        config['highlightPoints'] != false,
      );
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    }
  }

  // Older hosts send the previous play and current trick, but no move log.
  // Keep only the publicly played card IDs, even while the panel is closed.
  final _seen = <int>{};
  (int, int)? _deal;
  void observe(int match, GameView? view, TablePlay? last) {
    if (view == null || view.gameOutcome != null || view.moves.isNotEmpty) {
      reset();
      return;
    }
    final deal = (match, view.game);
    if (_deal != deal) {
      _deal = deal;
      _seen.clear();
    }
    for (final play in [...view.table, ?last]) {
      _seen.addAll(play.cards.map((c) => c.id));
    }
  }

  void reset() {
    _seen.clear();
    _deal = null;
  }

  /// Rebuild from the current public snapshot. Replays, passes and reconnects
  /// cannot count a physical card twice. A missing trick must never be guessed.
  CardCounts? count(GameView view) {
    if (view.phase != Phase.playing ||
        view.remaining[view.player] != view.ownHand.length) {
      return null;
    }
    final played = view.moves.isEmpty
        ? _seen
        : {
            for (final m in view.moves)
              for (final c in m.cards) c.id,
          };
    final held = view.ownHand.map((c) => c.id).toSet();
    final remaining = view.remaining.values.fold<int>(0, (sum, n) => sum + n);
    if (remaining + played.length != Deck.cards.length ||
        held.length != view.ownHand.length ||
        held.any(played.contains)) {
      return null;
    }
    final counts = CardCounts();
    for (final card in Deck.cards) {
      final group = held.contains(card.id)
          ? CountRow.hand
          : played.contains(card.id)
          ? CountRow.played
          : CountRow.outside;
      counts._add(group, card);
    }
    return counts;
  }
}

class CardCounts {
  final _cards = {
    for (final row in CountRow.values) row: <Rank, List<PlayingCard>>{},
  };
  final _total = <CountRow, int>{};
  final _points = <CountRow, int>{};

  void _add(CountRow row, PlayingCard card) {
    (_cards[row]![card.rank] ??= []).add(card);
    _total[row] = total(row) + 1;
    _points[row] = points(row) + card.points;
  }

  int total(CountRow row) => _total[row] ?? 0;
  int points(CountRow row) => _points[row] ?? 0;
  Iterable<PlayingCard> cards(CountRow row, Rank rank) =>
      _cards[row]![rank] ?? const [];
}
