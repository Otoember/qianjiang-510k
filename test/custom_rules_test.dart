import 'package:flutter_test/flutter_test.dart';
import 'package:qianjiang_510k/local/session.dart';
import 'package:qianjiang_510k/network/wire.dart';
import 'package:qianjiang_510k/players/computer.dart';
import 'package:qianjiang_510k/qianjiang_510k.dart';
import 'package:qianjiang_510k/ui/console.dart';
import 'package:qianjiang_510k/ui/kit.dart';

import 'deal_fixture.dart';
import 'fixtures.dart';
import 'ui_test.dart' show mount, press, tap;

void main() {
  test('五炸调到红心下方，禁用王炸，保留双王炸，旧设置默认启用喜钱', () {
    final order = RuleConfig.defaultBombOrder.toList()
      ..remove(Bomb.five)
      ..insert(5, Bomb.five);
    final r = RuleConfig(
      bombOrder: order,
      disabledBombs: {Bomb.joker},
      pairOrder: Rank.values.reversed.toList(),
      countLeftovers: true,
      bonusEnabled: false,
      disabledPlays: {OptionalPlay.triple},
    );
    final cfg = Wire.config(r);
    final copy = Wire.rules(cfg);
    expect(Wire.config(copy), cfg);
    expect(play('5TK', suit: Suit.hearts).beats(play('55555'), copy), isTrue);
    expect(play('33').beats(play('44'), copy), isTrue);
    expect(play('3').beats(play('4'), copy), isFalse);
    expect(play('xX').beats(play('3333'), copy), isFalse);
    final opts = legalShapes(cards('xxXX'), copy).keys;
    expect(opts.any((p) => p.bomb == Bomb.joker), isFalse);
    expect(opts.any((p) => p.bomb == Bomb.fourJokers), isTrue);
    expect(() => copy.disabledBombs.clear(), throwsUnsupportedError);
    cfg.removeWhere(
      (k, _) => [
        'bonusEnabled',
        'countLeftovers',
        'disabledBombs',
        'disabledPlays',
      ].contains(k),
    );
    final old = Wire.rules(cfg);
    expect(old.bonus(Bomb.eight), 400);
    expect(old.countLeftovers, isFalse);
    expect(old.disabledBombs, isEmpty);
  });

  test('禁用独立牌型，领出和跟牌均校验，非法操作不改变手牌', () {
    final r = RuleConfig(
      disabledBombs: {Bomb.joker},
      disabledPlays: {OptionalPlay.twoPairs, OptionalPlay.triple},
    );
    final e = startGame(
      rules: r,
      random: ArrangedRandom(['xX33344455', 'xX', '', '']),
    );
    final hand = e.current.ownHand;
    expect(() => e.leadFirst(2), throwsA(isA<RuleViolation>()));
    expect(
      () => e.play('A', hand.skip(2).take(3).map((c) => c.id).toList()),
      throwsA(isA<RuleViolation>()),
    );
    expect(e.current.ownHand, hand);
    expect(e.ledger, isEmpty);
    final options = suggestions(e.current)
        .map((cards) => Play.recognize(cards)!)
        .toList();
    expect(
      options.any((p) => p.pattern == Pattern.pairRun && p.groups == 2),
      isFalse,
    );
    expect(
      options.any((p) => p.pattern == Pattern.pairRun && p.groups == 3),
      isTrue,
    );
    expect(options.any((p) => p.pattern == Pattern.tripleRun), isTrue);
    e.leadFirst(1);
    expect(() => e.leadFirst(2), throwsA(isA<RuleViolation>()));
    expect(e.turn, 'B');
  });

  test('喜钱关闭不影响抓分，重开恢复原值', () {
    final e = startGame(
      rules: RuleConfig(bonusEnabled: false, sixBonus: 321),
      random: ArrangedRandom(['555555', '', '', '']),
    );
    e.leadFirst(6);
    e.passToLeader();
    expect(e.current.scores[Team.a]!.totalScore, 30);
    expect(e.ledger.any((s) => s.source == ScoreSource.bomb), isFalse);
    expect(
      Wire.rules({...Wire.config(e.rules), 'bonusEnabled': true})
          .bonus(Bomb.six),
      321,
    );
  });

  test('同队两人余牌按各自分牌单独记账，不影响末轮抓分和走牌奖励', () {
    final e = startGame(
      rules: RuleConfig(countLeftovers: true, targetGames: 2),
      random: ArrangedRandom(['', '5TK', '', '55K']),
    );
    e.shed();
    e.shed();
    final result = e.history.single;
    final credits = e.ledger.where((s) => s.source == ScoreSource.leftover);
    expect(credits, hasLength(2));
    for (final entry in credits) {
      expect(entry.team, Team.b);
      expect(entry.cardIds, isEmpty);
      expect(
        entry.points,
        result.leftovers[entry.player]!.fold<int>(0, (a, c) => a + c.points),
      );
    }
    final a = result.scores[Team.a]!, b = result.scores[Team.b]!;
    expect(a.finishBonus, 50);
    expect(a.leftoverScore, 0);
    expect(a.capturedScore + b.leftoverScore, 200);
    expect(b.totalScore, e.cumulative(Team.b));
    expect(a.totalScore + b.totalScore, 250);
    expect(Wire.game(e.viewFor('A'))['scores'][1]['leftover'], b.leftoverScore);
  });

  test('多局保留规则与累计，余牌分下一局清零', () {
    final e = startGame(
      rules: RuleConfig(countLeftovers: true, targetGames: 2),
    );
    e.shed();
    e.shed();
    final v = e.viewFor('A');
    expect(v.scores.values.any((s) => s.leftoverScore > 0), isTrue);
    readyAndStart(e);
    expect(e.current.rules.countLeftovers, isTrue);
    expect(e.current.cumulativeScores, v.cumulativeScores);
    expect(e.current.scores.values.every((s) => s.leftoverScore == 0), isTrue);
  });

  for (final enabled in [true, false]) {
    test('只剩一人时余牌分按开关计入持有人所在队 · $enabled', () {
      final e = startGame(
        rules: RuleConfig(countLeftovers: enabled),
        random: ArrangedRandom(['', '5K', '3K', 'T']),
      );
      e.shed();
      e.shed(keep: 2);
      e.leadFirst(1);
      e.leadFirst(1);
      e.passToLeader();
      e.shed();
      e.shed();
      expect(e.history.single.finishOrder, ['A', 'D', 'B']);
      expect(e.history.single.leftovers['C']!.last.points, 10);
      final result = e.history.single;
      expect(result.scores[Team.a]!.leftoverScore, enabled ? 10 : 0);
      expect(result.scores[Team.b]!.leftoverScore, 0);
      final credits = e.ledger.where((s) => s.source == ScoreSource.leftover);
      expect(credits.map((s) => s.player), enabled ? ['C'] : isEmpty);
    });
  }

  test('关闭所有可选牌型，三档电脑仍能合法出完单张', () {
    final e = startGame(
      rules: RuleConfig(
        disabledBombs: Bomb.values.toSet(),
        disabledPlays: OptionalPlay.values.toSet(),
        countLeftovers: true,
      ),
    );
    final ai = ComputerSeats()
      ..levels.addAll({
        'A': Difficulty.normal,
        'B': Difficulty.hard,
        'C': Difficulty.easy,
        'D': Difficulty.hard,
      });
    var steps = 0;
    while (e.phase == Phase.playing) {
      expect(++steps, lessThan(433));
      final move = ai.decide(e);
      if (move == null) {
        e.pass(e.turn!);
      } else {
        expect(move, hasLength(1));
        e.play(e.turn!, move);
      }
    }
    expect(e.phase, Phase.ended);
  });

  testWidgets('设置四个页面保存，快捷修改保留自定玩法，取消不覆盖', (t) async {
    final s = LocalSession()..create();
    await mount(t, s, const Size(1160, 710));
    await press(t, '玩法设置');
    Future<void> toggle(String name) =>
        tap(t, find.byKey(ValueKey('toggle-$name')));
    await toggle('同队余牌计分');
    await toggle('计算喜钱');
    await press(t, '炸弹排序');
    await toggle('王炸');
    await tap(t, find.byTooltip('五炸调小'));
    await press(t, '普通牌型');
    await toggle('两组连对');
    await press(t, '对子排序');
    await tap(t, find.byTooltip('大王调小'));
    await press(t, '保存规则');
    await quickRule(t.element(find.byType(Scaffold)), s, QuickRule.direction);
    await t.pumpAndSettle();
    expect(s.rules.direction, Direction.counterclockwise);
    expect(s.rules.countLeftovers, isTrue);
    expect(s.rules.bonusEnabled, isFalse);
    expect(s.rules.disabledBombs, {Bomb.joker});
    expect(s.rules.disabledPlays, {OptionalPlay.twoPairs});
    expect(s.rules.pairOrder.last, Rank.smallJoker);
    expect(s.rules.bombOrder[5], Bomb.five);
    await press(t, '玩法设置');
    await press(t, '炸弹排序');
    await press(t, '本页恢复默认');
    expect(find.text('禁用'), findsNothing);
    await tap(t, find.byTooltip('关闭'));
    expect(s.rules.disabledBombs, {Bomb.joker});
  });
}
