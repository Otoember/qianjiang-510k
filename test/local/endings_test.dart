import 'package:flutter_test/flutter_test.dart';
import 'package:qianjiang_510k/qianjiang_510k.dart';

import '../deal_fixture.dart';
import 'table.dart';

void main() {
  for (final direction in Direction.values) {
    for (var seat = 0; seat < 4; seat++) {
      for (final route in ['12', '13', '23']) {
        test('${direction.name}，${players[seat]}先走，$route 走，末手与接风', () {
          // Rotate a worked scenario across four starting seats and both directions.
          final step = direction == Direction.clockwise ? 1 : -1;
          final ids = [
            for (var i = 0; i < 4; i++) players[(seat + i * step) % 4],
          ];
          final [a, b, c, d] = ids;
          final plan = {a: '3K', b: '53xxXX', c: '3K', d: 'TT'};
          final t = LocalTable(
            random: ArrangedRandom([
              for (final p in players) plan[p]!,
            ], starter: seat),
            rules: RuleConfig(direction: direction),
            host: d,
          )..open();
          final firstTeam = ['A', 'C'].contains(a) ? Team.a : Team.b;
          final other = firstTeam == Team.a ? Team.b : Team.a;
          t.shed(keep: 2);
          expect(t[b].view.callFor(a), HandCall.pair);
          final before = t[a].view.scores[firstTeam]!.capturedScore;
          t[a].first(1);
          expect(t[c].view.callFor(a), HandCall.single);
          t[b].first(1);
          t[c].pass();
          t[d].first(1);
          expect(t[a].view.pendingScore, 15);
          final last = t[a].first(1);
          expect(last.cards.single.rank, Rank.king);
          expect(t[b].view.callFor(a), isNull);
          expect(t[c].view.scores[firstTeam]!.capturedScore, before + 25);
          expect(t[c].view.finishOrder, [a]);
          expect(t[c].view.table, isEmpty);
          expect(t[c].view.pendingScore, 0);
          expect(t[c].view.freeLead, isTrue);
          t.reject(
            () => t[b].play(
              t[b].view.ownHand
                  .where((x) => x.rank.isJoker)
                  .map((x) => x.id)
                  .toList(),
            ),
            Violation.wrongTurn,
          );
          t.reject(t[c].pass, Violation.mustLead);
          t.reject(t[a].pass, Violation.wrongTurn);
          t.shed(keep: 2);
          if (route != '12') {
            t[c].first(1);
            t[d].first(1);
            t[b].pass();
            expect(t[c].view.pendingScore, 10);
            t[c].pass();
            expect(t.current.id, d);
            t.shed();
            expect(t.current.id, b);
            expect(t[b].view.finishOrder, [a, d]);
            t.reject(t[b].pass, Violation.mustLead);
            t[b].first(1);
            if (route == '23') {
              t[c].pass();
              expect(t[b].view.freeLead, isTrue);
              expect(t[b].view.passed, isEmpty);
            }
          }
          final order = switch (route) {
            '12' => [a, c],
            '13' => [a, d, c],
            _ => [a, d, b],
          };
          final team = route == '23' ? other : firstTeam;
          final bonus = {'12': 50, '13': 20, '23': 0}[route]!;
          final unused = players
              .where((p) => p != order.last)
              .expand((p) => t[p].view.ownHand)
              .fold<int>(0, (n, card) => n + card.points);
          expect(unused, greaterThan(0));
          t.shed();
          final end = t[a].view;
          expect(end.phase, Phase.ended);
          expect(end.turn, isNull);
          expect(end.finishOrder, order);
          expect(end.remaining.values, everyElement(0));
          expect(end.scores[team]!.finishBonus, bonus);
          expect(
            end.scores.values.fold<int>(0, (n, s) => n + s.capturedScore),
            200 - unused,
          );
          expect(t.engine.ledger.last.trick, end.trick);
          expect(t.engine.ledger.last.player, order.last);
          expect(t.engine.ledger.last.points, bonus);
          for (final p in players) {
            t.reject(t[p].pass, Violation.wrongPhase);
            t.reject(() => t[p].play([]), Violation.wrongPhase);
          }
        });
      }
    }
  }
}
