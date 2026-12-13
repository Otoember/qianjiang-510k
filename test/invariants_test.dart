import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:qianjiang_510k/qianjiang_510k.dart';

import 'deal_fixture.dart';

void main() {
  test('100局随机单张与过牌序列，逐步核对实体、抓分、终局和账单', () {
    for (var seed = 0; seed < 100; seed++) {
      final rng = Random(seed);
      final e = startGame(
        random: rng,
        rules: RuleConfig(
          direction: Direction.values[seed % 2],
          teamMode: TeamMode.random,
        ),
      );
      final hands = {for (final p in players) p: e.viewFor(p).ownHand.toSet()};
      final captured = {Team.a: 0, Team.b: 0};
      var pot = 0;
      var steps = 0;
      var trick = 1;
      String? leader;
      final played = <int>{};
      while (e.phase == Phase.playing) {
        if (++steps > Deck.cards.length * Deck.playerCount) {
          fail('Nonterminating game for seed $seed');
        }
        final before = e.current;
        final id = before.player;
        final hand = hands[id]!;
        expect(before.ownHand, unorderedEquals(hand));
        expect(hand, isNotEmpty);
        final target = before.table.lastOrNull?.cards.single.rank.index ?? -1;
        final options = hand.where((c) => c.rank.index > target).toList();
        if (target >= 0 && (options.isEmpty || rng.nextBool())) {
          e.pass(id);
        } else {
          final card = options[rng.nextInt(options.length)];
          final accepted = e.play(id, [card.id]);
          expect(accepted.cards.single, card);
          expect(played.add(card.id), isTrue);
          hand.remove(card);
          pot += card.points;
          leader = id;
        }
        final after = e.viewFor(id);
        final ended = after.phase == Phase.ended;
        if (hand.isEmpty || after.turn == leader) {
          final team = Team.values[e.seats.indexOf(leader!) % 2];
          captured[team] = captured[team]! + pot;
          pot = 0;
          if (!ended) trick++;
          leader = null;
        }
        expect(after.trick, trick);
        expect(after.pendingScore, pot);
        for (final team in Team.values) {
          expect(after.scores[team]!.capturedScore, captured[team]);
        }
        if (!ended) {
          expect(after.remaining, {
            for (final p in players) p: hands[p]!.length,
          });
        }
      }
      final discarded = hands.values.expand((h) => h);
      expect(played.length + discarded.length, 108);
      final unused = discarded.fold<int>(0, (sum, c) => sum + c.points);
      expect(captured[Team.a]! + captured[Team.b]! + unused, 200);
      final result = e.history.single;
      expect(result.entries.last.trick, trick);
      expect(result.entries.last.source, ScoreSource.finish);
      final points = result.entries
          .where((x) => x.source == ScoreSource.pending)
          .expand((x) => x.cardIds);
      expect(
        points,
        unorderedEquals(
          Deck.cards
              .where((c) => c.points > 0 && played.contains(c.id))
              .map((c) => c.id),
        ),
      );
      for (final team in Team.values) {
        final credits = result.entries.where(
          (x) => x.team == team && x.source != ScoreSource.pending,
        );
        expect(
          credits.fold<int>(0, (n, x) => n + x.points),
          result.scores[team]!.totalScore,
        );
      }
    }
  });
}
