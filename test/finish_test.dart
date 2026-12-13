import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:qianjiang_510k/qianjiang_510k.dart';

import 'deal_fixture.dart';

void main() {
  for (final (order, reward) in [('AC', 50), ('ADC', 20), ('ADB', 0)]) {
    test('$order 走牌奖励 $reward，末手截断、对家接风、剩牌作废', () {
      final e = startGame(random: ArrangedRandom(['3K', '53xxXX', '3K', 'TT']));
      e.shed(keep: 2);
      expect(e.current.callFor('A'), HandCall.pair);
      final captured = e.current.scores[Team.a]!.capturedScore;
      e.leadFirst(1); // A 3
      expect(e.current.callFor('A'), HandCall.single);
      e.leadFirst(1); // B 5
      e.pass('C');
      e.leadFirst(1); // D 10
      expect(e.current.pendingScore, 15);
      e.leadFirst(1); // A K, B 持有四王也不能再压
      expect(e.current.finishOrder, ['A']);
      expect(e.current.remaining['A'], 0);
      expect(e.current.pendingScore, 0);
      expect(e.current.scores[Team.a]!.capturedScore, captured + 25);
      expect(e.turn, 'C');
      expect(e.current.freeLead, isTrue);
      expect(() => e.pass('C'), throwsA(isA<RuleViolation>()));
      final jokers = e.viewFor('B').ownHand.where((c) => c.rank.isJoker);
      expect(jokers, hasLength(4));
      expect(
        () => e.play('B', jokers.map((c) => c.id).toList()),
        throwsA(isA<RuleViolation>()),
      );
      e.shed(keep: 2);
      if (order != 'AC') {
        e.leadFirst(1); // C 3
        e.leadFirst(1); // D 10
        expect(e.turn, 'B'); // 跳过已出完的 A
        e.pass('B');
        e.pass('C');
        expect(e.current.freeLead, isTrue);
        e.shed(); // D 第二，B 接风
        expect(e.turn, 'B');
        expect(e.current.finishOrder, ['A', 'D']);
        if (order == 'ADC') {
          e.leadFirst(1); // B 3，C 用最后的 K 压
        }
      }
      final last = e.turn!;
      final winner = last == 'B' ? Team.b : Team.a;
      final remainingPoints = players
          .where((p) => p != last)
          .expand((p) => e.viewFor(p).ownHand)
          .fold<int>(0, (sum, c) => sum + c.points);
      expect(remainingPoints, greaterThan(0));
      e.shed();
      expect(e.phase, Phase.ended);
      expect(e.turn, isNull);
      expect(e.viewFor('A').remaining.values, everyElement(0));
      expect(e.viewFor('A').pendingScore, 0);
      final result = e.history.single;
      expect(result.finishOrder.join(), order);
      expect(result.scores[winner]!.finishBonus, reward);
      expect(
        result.scores.values.fold<int>(0, (sum, s) => sum + s.capturedScore),
        200 - remainingPoints,
      );
      expect(result.entries.last.source, ScoreSource.finish);
      expect(result.entries.last.player, last);
      expect(result.entries.last.points, reward);
      expect(() => e.pass('A'), throwsA(isA<RuleViolation>()));
      expect(() => e.play('A', []), throwsA(isA<RuleViolation>()));
      expect(() => e.start('A'), throwsA(isA<RuleViolation>()));
      expect(e.history, hasLength(1));
    });
  }
  test('末手炸弹同时触发喜钱、抓分和走牌奖励', () {
    final e = startGame(random: ArrangedRandom(['', '', '555555', '']));
    e.shed();
    e.shed(keep: 6);
    final score = e.current.scores[Team.a]!.capturedScore;
    e.leadFirst(6);
    final result = e.history.single.scores[Team.a]!;
    expect(result.bombBonus, 100);
    expect(result.capturedScore, score + 30);
    expect(result.finishBonus, 50);
    expect(result.totalScore, score + 180);
  });
  test('多局保持随机座位与配置，重新洗牌抽先手，历史和累计分一致', () {
    final rules = RuleConfig(teamMode: TeamMode.random, targetGames: 20);
    final e = startGame(rules: rules);
    final seats = e.seats.toList();
    final starters = <String>{};
    final hands = <String>{};
    for (var i = 1; i <= 20; i++) {
      if (i > 1) {
        readyAndStart(e);
      }
      expect(e.current.rules, same(rules));
      expect(e.current.seats, seats);
      expect(e.current.game, i);
      expect(e.current.trick, 1);
      expect(e.current.scores[Team.a]!.totalScore, 0);
      final start = e.turn!;
      starters.add(start);
      hands.add(e.viewFor('A').ownHand.map((c) => c.id).join(','));
      e.shed();
      expect(e.turn, seats[(seats.indexOf(start) + 2) % 4]);
      e.shed();
      expect(e.history, hasLength(i));
      expect(e.ledger.every((entry) => entry.game == i), isTrue);
      if (i < 20) {
        expect(e.phase, Phase.betweenGames);
        expect(e.outcome, isNull);
        expect(() => e.endMatch('A'), throwsA(isA<RuleViolation>()));
      }
    }
    expect(starters.length, greaterThan(1));
    expect(hands, hasLength(20));
    expect(e.phase, Phase.ended);
    for (final team in Team.values) {
      expect(
        e.cumulative(team),
        e.history.fold<int>(0, (s, g) => s + g.scores[team]!.totalScore),
      );
    }
    expect(
      e.outcome,
      Outcome.compare(e.cumulative(Team.a), e.cumulative(Team.b)),
    );
  });
  test('手动场次只允许房主在局间结束', () {
    final e = startGame(
      rules: RuleConfig(targetGames: null),
      random: Random(1),
    );
    expect(() => e.endMatch('A'), throwsA(isA<RuleViolation>()));
    e.shed();
    e.shed();
    expect(e.phase, Phase.betweenGames);
    expect(() => e.endMatch('B'), throwsA(isA<RuleViolation>()));
    e.endMatch('A');
    expect(e.phase, Phase.ended);
    expect(e.outcome, e.history.single.outcome);
  });
}
