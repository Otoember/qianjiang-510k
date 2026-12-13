import 'package:flutter_test/flutter_test.dart';
import 'package:qianjiang_510k/core/config/rule_config.dart';
import 'package:qianjiang_510k/core/scoring/score.dart';

import 'fixtures.dart';

void main() {
  final at = DateTime.utc(2026, 12, 12);
  final a = (player: 'P1', team: Team.a, trick: 3, at: at);
  final b = (player: 'P2', team: Team.b, trick: 3, at: at);
  test('六七八炸依次被压，喜钱各自保留，分牌只抓一次', () {
    final book = ScoreBook(RuleConfig(), 2);
    book.record(a, play('555555'), cards('555555'));
    expect(book.scores[Team.a]!.totalScore, 100);
    expect(book.pendingScore, 30);
    book.record(b, play('TTTTTTT'), cards('TTTTTTT'));
    expect(book.scores[Team.b]!.totalScore, 200);
    expect(book.scores[Team.a]!.bombBonus, 100);
    book.record(a, play('KKKKKKKK'), cards('KKKKKKKK'));
    expect(book.scores[Team.a]!.bombBonus, 500);
    expect(book.pendingScore, 180);
    book.settle(a);
    expect(book.pendingScore, 0);
    expect(book.scores[Team.a]!.totalScore, 680);
    expect(book.scores[Team.b]!.totalScore, 200);
    expect(book.entries.last.source, ScoreSource.capture);
    expect(book.entries.last.player, 'P1');
    expect(book.entries.last.at, at);
    expect(book.entries.last.trick, 3);
    expect(book.entries.last.game, 2);
    expect(book.entries.first.cardIds, hasLength(6));
    expect(book.entries[1].bomb, Bomb.six);
  });
  test('四项喜钱可独立修改或关闭', () {
    final rules = RuleConfig(
      sixBonus: 0,
      sevenBonus: 1,
      eightBonus: 2,
      fourJokersBonus: 3,
    );
    final book = ScoreBook(rules, 1);
    for (final s in ['333333', '4444444', '66666666', 'xxXX']) {
      book.record(a, play(s), cards(s));
    }
    expect(book.scores[Team.a]!.bombBonus, 6);
    expect(book.entries.map((e) => e.points), [1, 2, 3]);
  });
  test('总分相等为平局，先走完不保证获胜', () {
    final book = ScoreBook(RuleConfig(), 1);
    book.record(b, play('TTTTT'), cards('TTTTT'));
    book.settle(b);
    book.finish(a, 1, 2);
    expect(GameResult(book, ['P1', 'P3']).outcome, Outcome.draw);
    book.record(b, play('xxXX'), cards('xxXX'));
    expect(GameResult(book, ['P1', 'P3']).outcome, Outcome.teamB);
  });
}
