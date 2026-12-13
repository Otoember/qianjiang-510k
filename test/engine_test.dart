import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:qianjiang_510k/qianjiang_510k.dart';

import 'deal_fixture.dart';

Matcher rejected(Violation reason) =>
    throwsA(isA<RuleViolation>().having((e) => e.reason, 'reason', reason));

void main() {
  test('名单、准备、房主权限、配置锁定', () {
    for (final list in [
      ['A', 'B', 'C'],
      ['A', 'B', 'C', 'A'],
      ['A', 'B', 'C', ''],
      ['E', 'B', 'C', 'D'],
    ]) {
      expect(() => GameEngine(host: 'A', players: list), throwsArgumentError);
    }
    final e = GameEngine(host: 'A', players: players);
    expect(e.phase, Phase.waiting);
    expect(() => e.setReady('E'), rejected(Violation.unknownPlayer));
    expect(() => e.viewFor('E'), rejected(Violation.unknownPlayer));
    for (final p in players) {
      e.setReady(p);
    }
    e.setReady('B', ready: false);
    expect(() => e.start('A'), rejected(Violation.notReady));
    e.setReady('B');
    e.disconnect('D');
    expect(() => e.start('A'), rejected(Violation.offline));
    e.confirmResynced('D');
    expect(() => e.start('A'), rejected(Violation.notReady));
    e.setReady('D');
    expect(() => e.start('B'), rejected(Violation.hostOnly));
    e.start('A');
    expect(() => e.start('A'), rejected(Violation.wrongPhase));
    expect(() => e.setReady('A'), rejected(Violation.wrongPhase));
    expect(() => e.seats.clear(), throwsUnsupportedError);
    expect(() => e.current.rules.pairOrder.clear(), throwsUnsupportedError);
  });

  test('随机先手、私有手牌、公开牌数与快照不可变', () {
    final starters = <String>{};
    for (var seed = 0; seed < 32; seed++) {
      final e = startGame(random: Random(seed));
      starters.add(e.turn!);
      final before = e.current;
      final views = players.map(e.viewFor).toList();
      expect(views.expand((v) => v.ownHand), unorderedEquals(Deck.cards));
      e.leadFirst(1);
      expect(before.ownHand, hasLength(27));
      expect(before.table, isEmpty);
      expect(() => before.ownHand.clear(), throwsUnsupportedError);
      for (final p in players) {
        final v = e.viewFor(p);
        expect(v.remaining[before.player], 26);
        expect(v.ownHand.length, v.remaining[p]);
        expect(v.table.single.cards.single, before.ownHand.first);
        expect(v.turn, e.turn);
      }
    }
    expect(starters, unorderedEquals(players));
  });

  for (final direction in Direction.values) {
    test('出牌方向 $direction，全部过牌后自由出牌', () {
      final e = startGame(
        rules: RuleConfig(direction: direction),
        random: ArrangedRandom(['5', '', '', '']),
      );
      expect(() => e.pass('A'), rejected(Violation.mustLead));
      e.leadFirst(1);
      for (final id
          in direction == Direction.clockwise
              ? ['B', 'C', 'D']
              : ['D', 'C', 'B']) {
        expect(e.turn, id);
        expect(e.current.pendingScore, 5);
        e.pass(id);
      }
      expect(e.turn, 'A');
      expect(e.current.freeLead, isTrue);
      expect(e.current.passed, isEmpty);
      expect(e.current.scores[Team.a]!.capturedScore, 5);
      expect(e.current.trick, 2);
    });
  }

  test('越权、无效实体、重复ID、非法牌型与压制失败均不改变状态', () {
    final e = startGame(random: ArrangedRandom(['5', '34', 'K', 'T']));
    final first = e.current.ownHand.first.id;
    expect(() => e.play('C', [first]), rejected(Violation.wrongTurn));
    expect(
      () => e.play('A', [first, first]),
      rejected(Violation.duplicateCard),
    );
    expect(() => e.play('A', [-1]), rejected(Violation.notOwned));
    expect(
      () => e.play('A', [e.viewFor('B').ownHand.first.id]),
      rejected(Violation.notOwned),
    );
    expect(() => e.play('A', []), rejected(Violation.invalidPlay));
    e.leadFirst(1);
    final before = e.current;
    expect(() => e.leadFirst(2), rejected(Violation.invalidPlay));
    expect(() => e.leadFirst(1), rejected(Violation.tooWeak));
    expect(e.current.ownHand, before.ownHand);
    expect(e.current.turn, 'B');
    expect(e.current.table, before.table);
    expect(e.current.pendingScore, 5);
    expect(e.ledger, hasLength(1));
    e.passToLeader();
    expect(() => e.play('A', [first]), rejected(Violation.notOwned));
  });

  test('过牌后上一手被压，允许重新参与', () {
    final e = startGame(random: ArrangedRandom(['5', 'K', 'T', '']));
    e.leadFirst(1);
    e.pass('B');
    expect(e.current.passed, {'B'});
    e.leadFirst(1);
    expect(e.current.passed, isEmpty);
    e.pass('D');
    e.pass('A');
    e.leadFirst(1);
    expect(e.current.pendingScore, 25);
    e.passToLeader();
    expect(e.turn, 'B');
    expect(e.current.scores[Team.b]!.capturedScore, 25);
  });

  test('555、三个10、222，最后出牌方抓45分', () {
    final e = startGame(random: ArrangedRandom(['555', 'TTT', '222', '']));
    for (var i = 0; i < 3; i++) {
      e.leadFirst(3);
    }
    expect(e.current.pendingScore, 45);
    e.passToLeader();
    expect(e.turn, 'C');
    expect(e.current.scores[Team.a]!.capturedScore, 45);
    expect(e.ledger.last.player, 'C');
    expect(e.ledger.last.trick, 1);
  });

  test('炸弹拆分、即时喜钱、多人掉线暂停与恢复', () {
    final e = startGame(
      random: ArrangedRandom(['55555555', 'TTTTTTT', 'KKKKKKKK', '']),
    );
    e.leadFirst(6);
    expect(
      e.viewFor('A').ownHand.take(2).every((c) => c.rank == Rank.five),
      isTrue,
    );
    expect(e.current.scores[Team.a]!.bombBonus, 100);
    e.disconnect('A');
    e.disconnect('D');
    expect(e.phase, Phase.paused);
    expect(() => e.leadFirst(7), rejected(Violation.wrongPhase));
    expect(() => e.pass('B'), rejected(Violation.wrongPhase));
    e.confirmResynced('A');
    expect(e.phase, Phase.paused);
    e.confirmResynced('D');
    expect(e.phase, Phase.playing);
    expect(e.current.pendingScore, 30);
    expect(e.current.table.single.play.bomb, Bomb.six);
    e.leadFirst(7);
    e.leadFirst(8);
    e.passToLeader();
    expect(e.current.scores[Team.a]!.totalScore, 680);
    expect(e.current.scores[Team.b]!.totalScore, 200);
  });
}
