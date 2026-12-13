import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:qianjiang_510k/qianjiang_510k.dart';

import 'table.dart';
import '../deal_fixture.dart';

void main() {
  test('局间离线时房主不得提前结算手动场，重连保留原比分', () {
    final t = LocalTable(
      random: Random(7),
      rules: RuleConfig(targetGames: null),
    );
    t.open();
    t.shed();
    t.shed();
    final host = t['A'];
    expect(host.view.phase, Phase.betweenGames);
    final result = t.engine.history.single;
    t.disconnect('C');
    t.reject(host.endMatch, Violation.offline);
    expect(t.engine.outcome, isNull);
    t.resume('C');
    host.endMatch();
    expect(t.engine.outcome, result.outcome);
  });

  test('四方看到同一场真实平局，B抓100，AC抓50加12走，另50作废', () {
    final t = LocalTable(
      random: ArrangedRandom(['35555TTK', '436TTTTTTKKKK', '4', '5555KKK']),
    );
    t.open();
    final start = t['D'].view;
    t['A'].first(1);
    t['B'].first(1);
    t.passAround();
    t.shed(keep: 2);
    t['B'].first(1);
    t['C'].first(1);
    t.passAround();
    t.shed();
    t.shed();
    for (final id in players) {
      final v = t[id].view;
      expect(v.finishOrder, ['C', 'A']);
      expect(v.scores[Team.a]!.capturedScore, 50);
      expect(v.scores[Team.a]!.finishBonus, 50);
      expect(v.scores[Team.b]!.capturedScore, 100);
      expect(v.cumulativeScores, {Team.a: 100, Team.b: 100});
      expect(v.gameOutcome, Outcome.draw);
      expect(v.matchOutcome, Outcome.draw);
      expect(() => v.cumulativeScores.clear(), throwsUnsupportedError);
    }
    expect(start.cumulativeScores, {Team.a: 0, Team.b: 0});
    expect(start.gameOutcome, isNull);
    expect(start.matchOutcome, isNull);
  });

  test('四人准备与撤销、冒用牌号、连点、过后重入、暂停及断线恢复', () {
    final t = LocalTable(
      random: ArrangedRandom(['5', 'K', 'T', '4']),
      host: 'D',
    );
    final a = t['A'], b = t['B'], c = t['C'], d = t['D'];
    for (final id in ['B', 'A', 'D', 'C']) {
      t[id].ready();
    }
    a.ready(false);
    t.reject(d.start, Violation.notReady);
    a.ready();
    t.reject(c.start, Violation.hostOnly);
    t.disconnect('B');
    t.reject(() => b.ready(), Violation.offline);
    t.reject(d.start, Violation.offline);
    t.resume('B');
    t.reject(d.start, Violation.notReady);
    b.ready();
    d.start();
    t.reject(d.start, Violation.wrongPhase);
    t.reject(() => c.ready(false), Violation.wrongPhase);
    t.reject(a.pass, Violation.mustLead);
    final id = a.view.ownHand.first.id;
    t.reject(() => a.play([b.view.ownHand.first.id]), Violation.notOwned);
    t.reject(() => a.play([id, id]), Violation.duplicateCard);
    a.play([id]);
    t.reject(() => a.play([id]), Violation.wrongTurn);
    b.pass();
    t.reject(b.pass, Violation.wrongTurn);
    c.first(1);
    expect(d.view.passed, isEmpty);
    t.reject(() => d.first(1), Violation.tooWeak);
    d.pass();
    a.pass();
    b.first(1);
    c.pass();
    d.pass();
    expect(a.view.passed, {'C', 'D'});
    final saved = a.view;
    t.disconnect('A');
    t.disconnect('D');
    t.disconnect('D');
    t.resume('A');
    t.resume('A');
    expect(a.view.phase, Phase.paused);
    expect(a.view.offline, {'D'});
    t.reject(a.pass, Violation.wrongPhase);
    t.reject(() => a.first(1), Violation.wrongPhase);
    t.resume('D');
    expect(a.view.ownHand, saved.ownHand);
    expect(a.view.passed, saved.passed);
    expect(a.view.table, saved.table);
    expect(a.view.pendingScore, 25);
    a.pass();
    expect(b.view.scores[Team.b]!.capturedScore, 25);
    expect(b.view.pendingScore, 0);
    expect(b.view.turn, 'B');
    expect(
      t.engine.ledger.where((e) => e.source == ScoreSource.capture),
      hasLength(1),
    );
    t.reject(a.pass, Violation.wrongTurn);
    t.reject(b.pass, Violation.mustLead);
  });

  test('只读视图与历史不可篡改，第二局重新准备，保留队友和累计分', () {
    final t = LocalTable(
      random: Random(11),
      rules: RuleConfig(targetGames: 2, teamMode: TeamMode.random),
    )..open();
    final old = t.current.view;
    t.current.first(1);
    final v = t['B'].view;
    for (final mutate in <void Function()>[
      v.remaining.clear,
      v.scores.clear,
      v.seats.clear,
      v.ownHand.clear,
      v.table.clear,
      v.table.single.cards.clear,
      v.passed.clear,
      v.finishOrder.clear,
      v.rules.bombOrder.clear,
      v.offline.clear,
      v.ready.clear,
    ]) {
      expect(mutate, throwsUnsupportedError);
    }
    t.passAround();
    t.shed();
    t.shed();
    final first = t['C'].view;
    final history = t.engine.history.first;
    expect(first.phase, Phase.betweenGames);
    expect(first.matchOutcome, isNull);
    expect(first.gameOutcome, history.outcome);
    expect(first.cumulativeScores.values, contains(0));
    expect(history.entries.clear, throwsUnsupportedError);
    expect(history.entries.first.cardIds.clear, throwsUnsupportedError);
    expect(history.scores.clear, throwsUnsupportedError);
    t.reject(t['A'].endMatch, Violation.wrongPhase);
    t.reject(t['A'].start, Violation.notReady);
    t.open();
    expect(t.current.view.seats, old.seats);
    expect(t.current.view.cumulativeScores, first.cumulativeScores);
    expect(t.current.view.gameOutcome, isNull);
    expect(t.current.view.scores.values.map((s) => s.totalScore), [0, 0]);
    expect(t.current.view.ownHand, isNot(orderedEquals(old.ownHand)));
    t.shed();
    t.shed();
    final end = t['D'].view;
    expect(end.phase, Phase.ended);
    for (final team in Team.values) {
      expect(
        end.cumulativeScores[team],
        first.scores[team]!.totalScore + end.scores[team]!.totalScore,
      );
    }
    expect(end.matchOutcome, t.engine.outcome);
    expect(t.engine.history, hasLength(2));
    expect(t.engine.history.first.finishOrder, first.finishOrder);
    expect(old.ownHand, hasLength(27));
  });

  test('两张小王、大王对子逐级压22，拆王炸的比较独立', () {
    final t = LocalTable(random: ArrangedRandom(['22', 'xx', 'XX', '2222']))
      ..open();
    for (final p in ['A', 'B', 'C']) {
      expect(t[p].first(2).play.pattern, Pattern.pair);
    }
    expect(t['D'].first(4).play.bomb, Bomb.four);
    t.passAround();
    expect(t.current.id, 'D');
  });
}
