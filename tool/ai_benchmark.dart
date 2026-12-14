import 'dart:io';
import 'dart:math';

import 'package:qianjiang_510k/players/computer.dart';
import 'package:qianjiang_510k/players/strategy.dart';
import 'package:qianjiang_510k/qianjiang_510k.dart';

import 'legacy_ai.dart';

/// Each deal is replayed with strategies swapped, including the same opener.
void main(List<String> args) {
  final count = int.parse(args[0]), start = int.parse(args[1]);
  final opponent = args[2];
  final level = args.length < 4
      ? Difficulty.hard
      : Difficulty.values.byName(args[3]);
  var won = 0, tied = 0, margin = 0, moves = 0;
  final timer = Stopwatch();
  final timing = <int>[];
  final mixed = args.length > 4 && args[4] == 'mixed';
  for (var seed = start; seed < start + count; seed++) {
    for (var side = 0; side < 2; side++) {
      final game = GameEngine(
        host: 'A',
        players: const ['A', 'B', 'C', 'D'],
        rules: RuleConfig(direction: Direction.values[seed % 2]),
        random: Random(seed),
      );
      final bots = ComputerSeats();
      for (final id in game.seats) {
        game.setReady(id);
        if (game.seats.indexOf(id) % 2 == side &&
            (!mixed || game.seats.indexOf(id) == side + 2 * (seed % 2))) {
          bots.levels[id] = level;
        }
      }
      game.start('A');
      var actions = 0;
      while (game.turn != null) {
        if (++actions > 432) throw StateError('seed=$seed side=$side');
        final id = game.turn!;
        List<int>? play;
        if (bots.contains(id)) {
          final before = timer.elapsedMicroseconds;
          timer.start();
          play = bots.decide(game);
          timer.stop();
          timing.add(timer.elapsedMicroseconds - before);
          moves++;
        } else {
          final view = game.viewFor(id);
          play = game.seats.indexOf(id) % 2 == side
              ? advancedMove(view, played: game.playedCards)
              : switch (opponent) {
                  'legacy' => legacyMove(view, Difficulty.hard),
                  'standard' => advancedMove(view, played: game.playedCards),
                  'easy' => chooseMove(view, Difficulty.easy),
                  'v413' => advancedMove(
                    view,
                    played: game.playedCards,
                    partnerHand: game
                        .viewFor(view.seats[(view.seats.indexOf(id) + 2) % 4])
                        .ownHand,
                  ),
                  'solo' => advancedMove(view, played: game.playedCards),
                  _ => throw ArgumentError(opponent),
                };
        }
        if (play == null) {
          game.pass(id);
        } else {
          game.play(id, play);
        }
      }
      final delta =
          (game.cumulative(Team.a) - game.cumulative(Team.b)) * (1 - side * 2);
      margin += delta;
      if (delta > 0) won++;
      if (delta == 0) tied++;
    }
  }
  final total = count * 2;
  timing.sort();
  stdout.writeln(
    '${level.name} mixed=$mixed vs $opponent seeds $start + $count: W $won D $tied L ${total - won - tied} win ${(100 * won / total).toStringAsFixed(2)}% mean delta ${margin / total}, mean ${timer.elapsedMicroseconds ~/ moves} us/move, p99 ${timing[(moves * .99).floor()]} us',
  );
}
