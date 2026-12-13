import 'dart:math';

import 'package:qianjiang_510k/qianjiang_510k.dart';

const players = ['A', 'B', 'C', 'D'];

GameEngine startGame({RuleConfig? rules, Random? random}) {
  final engine = GameEngine(
    host: 'A',
    players: players,
    rules: rules,
    random: random ?? Random(42),
    clock: () => DateTime.utc(2026, 12, 12),
  );
  readyAndStart(engine);
  return engine;
}

void readyAndStart(GameEngine engine) {
  for (final p in players) {
    engine.setReady(p);
  }
  engine.start('A');
}

/// Specify only the cards needed by a test. Generate the Fisher–Yates draws
/// for an entire real deck. Production code never accepts hand overrides.
final class ArrangedRandom implements Random {
  factory ArrangedRandom(List<String> requiredHands, {int starter = 0}) {
    final pool = Deck.cards.toList();
    final hands = [
      for (final faces in requiredHands)
        [
          for (final face in faces.split(''))
            pool.removeAt(
              pool.indexWhere(
                (c) => c.rank.index == '3456789TJQKA2xX'.indexOf(face),
              ),
            ),
        ],
    ];
    return ArrangedRandom.withCards(hands, starter: starter);
  }

  ArrangedRandom.withCards(List<List<PlayingCard>> hands, {int starter = 0}) {
    final reserved = hands.expand((hand) => hand).toList();
    if (hands.length != 4 ||
        reserved.toSet().length != reserved.length ||
        hands.any((hand) => hand.length > 27)) {
      throw ArgumentError('Impossible four-player deal');
    }
    final pool = Deck.cards.where((c) => !reserved.contains(c)).toList();
    final target = <PlayingCard>[];
    for (final hand in hands) {
      target.addAll(hand);
      for (var n = hand.length; n < Deck.handSize; n++) {
        target.add(pool.removeLast());
      }
    }
    final deck = Deck.cards.toList();
    for (var i = deck.length - 1; i > 0; i--) {
      final j = deck.indexOf(target[i]);
      _draws.add((i + 1, j));
      deck[j] = deck[i];
      deck[i] = target[i];
    }
    _draws.add((4, starter));
  }

  final _draws = <(int, int)>[];
  int _index = 0;
  @override
  int nextInt(int max) {
    final (bound, value) = _draws[_index++];
    if (bound != max) throw StateError('Unexpected shuffle draw');
    return value;
  }

  @override
  bool nextBool() => throw UnsupportedError('Only integer draws expected');
  @override
  double nextDouble() => throw UnsupportedError('Only integer draws expected');
}

extension TestMoves on GameEngine {
  GameView get current => viewFor(turn!);

  void leadFirst(int count) {
    play(turn!, current.ownHand.take(count).map((c) => c.id).toList());
  }

  void passToLeader() {
    while (phase == Phase.playing && !current.freeLead) {
      pass(turn!);
    }
  }

  /// Lead singles while everyone else passes. Keep the first [keep] cards.
  void shed({int keep = 0}) {
    final id = turn!;
    while (viewFor(id).ownHand.length > keep) {
      play(id, [viewFor(id).ownHand.last.id]);
      passToLeader();
    }
  }
}
