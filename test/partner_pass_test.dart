import 'package:flutter_test/flutter_test.dart';
import 'package:qianjiang_510k/next/omni_ai.dart';
import 'package:qianjiang_510k/next/public_ai.dart';
import 'package:qianjiang_510k/players/turn_clock.dart';
import 'package:qianjiang_510k/qianjiang_510k.dart';

import 'deal_fixture.dart';
import 'fixtures.dart' show cards;

/// A led a five with a three remaining. The first opponent has passed.
/// C may either protect the lead with a king or let A finish.
void main() {
  for (final direction in Direction.values) {
    void checkReply(String next, {required bool pass, String mine = '4K'}) {
      final pool = cards('533$mine$next');
      final five = pool.removeAt(0);
      final hands = <List<PlayingCard>>[
        [pool.removeAt(0)],
        [pool.removeAt(0)],
        [for (var i = 0; i < mine.length; i++) pool.removeAt(0)],
        pool,
      ];
      if (direction == Direction.counterclockwise) {
        final tmp = hands[1];
        hands[1] = hands[3];
        hands[3] = tmp;
      }
      final v = GameView(
        player: 'C',
        phase: Phase.playing,
        rules: RuleConfig(direction: direction),
        game: 1,
        trick: 23,
        turn: 'C',
        pendingScore: 5,
        scores: {for (final t in Team.values) t: const TeamScore()},
        cumulativeScores: const {Team.a: 0, Team.b: 0},
        gameOutcome: null,
        matchOutcome: null,
        seats: players,
        ready: const {},
        offline: const {},
        ownHand: hands[2],
        remaining: {for (var i = 0; i < 4; i++) players[i]: hands[i].length},
        table: [
          TablePlay('A', Play.recognize([five])!, [five]),
        ],
        passed: {players[2 - direction.step]},
        finishOrder: const [],
      );
      final held = hands.expand((h) => h).toSet();
      final played = Deck.cards.where((x) => !held.contains(x)).toList();
      final expected = pass ? null : [hands[2].last.id];
      expect(publicMove(v, played: played), expected);
      expect(omniMove(v, hands: hands, played: played), expected);
      expect(
        omniMove(v, hands: hands, played: played, teamPlan: TeamPlan('A', 'C')),
        expected,
      );
    }

    test('$direction 队友报单，下家接不住时不压队友', () {
      checkReply('3', pass: true);
      checkReply('34', pass: true);
    });
    test('$direction 下家能直接走完时出 K 拦截，自己能直接走时也不让', () {
      checkReply('J', pass: false);
      checkReply('3', pass: false, mine: 'K');
    });
    test('$direction 加速只看实际行动席的队友，不缩短提示或被对手反压后的思考', () {
      final g = startGame(
        rules: RuleConfig(direction: direction),
        random: ArrangedRandom(['5', '8', 'K', '8']),
      );
      const normal = Duration(milliseconds: 1050),
          fast = Duration(milliseconds: 350);
      g.shed(keep: 2);
      g.leadFirst(1);
      expect(computerWait(g.current, normal), callNoticeDuration + normal);
      g.pass(g.turn!);
      expect(g.turn, 'C');
      expect(
        computerWait(g.viewFor('B'), normal),
        const Duration(milliseconds: 350),
      );
      expect(computerWait(g.current, fast), const Duration(milliseconds: 175));
      expect(
        computerWait(g.current, normal, bonus: true),
        bonusNoticeDuration + fast,
      );
      g.pass('C');
      g.leadFirst(1);
      expect(g.turn, 'A');
      expect(computerWait(g.current, normal), normal);
    });
  }
}
