import 'package:flutter_test/flutter_test.dart';
import 'package:qianjiang_510k/qianjiang_510k.dart';

import '../deal_fixture.dart';
import '../fixtures.dart';
import 'table.dart';

/// Independent ladder from §3.5. Lead with twos, reply with threes to test
/// that a higher tier wins even with the lowest ordinary rank.
Map<Bomb, List<PlayingCard>> ladder(String rank) => {
  Bomb.mixed510k: mixed,
  Bomb.four: cards(rank * 4),
  Bomb.joker: cards('xX'),
  Bomb.diamonds510k: cards('5TK', suit: Suit.diamonds),
  Bomb.clubs510k: cards('5TK', suit: Suit.clubs),
  Bomb.hearts510k: cards('5TK', suit: Suit.hearts),
  Bomb.five: cards(rank * 5),
  Bomb.spades510k: cards('5TK', suit: Suit.spades),
  Bomb.six: cards(rank * 6),
  Bomb.seven: cards(rank * 7),
  Bomb.eight: cards(rank * 8),
  Bomb.fourJokers: cards('xxXX'),
};

List<PlayingCard>? reserve(List<PlayingCard> used, List<PlayingCard> faces) {
  final pool = Deck.cards.where((c) => !used.contains(c)).toList();
  final result = <PlayingCard>[];
  for (final face in faces) {
    final i = pool.indexWhere(
      (c) => c.rank == face.rank && c.suit == face.suit,
    );
    if (i < 0) return null;
    result.add(pool.removeAt(i));
  }
  return result;
}

void main() {
  final leads = ladder('2').entries.toList();
  final replies = ladder('3').entries.toList();
  test('12档炸弹两两实发，验证能在两副牌内同时持有的141种组合', () {
    var count = 0;
    for (final (i, a) in leads.indexed) {
      for (final (j, b) in replies.indexed) {
        final reply = reserve(a.value, b.value);
        if (reply == null) {
          expect([a.key, b.key], contains(Bomb.fourJokers));
          continue;
        }
        count++;
        final t = LocalTable(
          random: ArrangedRandom.withCards([a.value, reply, [], []]),
        )..open();
        expect(t['A'].first(a.value.length).play.bomb, a.key);
        if (j > i) {
          expect(t['B'].first(reply.length).play.bomb, b.key);
        } else {
          t.reject(() => t['B'].first(reply.length), Violation.tooWeak);
        }
        t.passAround();
        expect(t.current.id, j > i ? 'B' : 'A');
      }
    }
    expect(count, 141);
  });
  test('每档炸弹都能压七类普通牌，反向一律拒绝', () {
    for (final a in leads) {
      for (final faces in [
        '4',
        '66',
        '777',
        '8899',
        '667788',
        '666777',
        '666777888',
      ]) {
        final normal = cards(faces);
        for (final bombFirst in [true, false]) {
          final hands = bombFirst ? [a.value, normal] : [normal, a.value];
          final t = LocalTable(
            random: ArrangedRandom.withCards([...hands, [], []]),
          )..open();
          t['A'].first(hands.first.length);
          if (bombFirst) {
            t.reject(() => t['B'].first(normal.length), Violation.tooWeak);
          } else {
            expect(t['B'].first(a.value.length).play.bomb, a.key);
          }
        }
      }
    }
  });
  test('同花色同点数的两个实体可分开打，四王拆两手无喜钱', () {
    final t = LocalTable(
      random: ArrangedRandom.withCards([
        [...cards('55', suit: Suit.spades), ...cards('xXxX')],
        [],
        [],
        [],
      ]),
    )..open();
    final a = t['A'];
    final first = a.view.ownHand.first.id;
    a.first(1);
    t.passAround();
    t.reject(() => a.play([first]), Violation.notOwned);
    a.first(1);
    t.passAround();
    for (var k = 0; k < 2; k++) {
      expect(a.first(2).play.bomb, Bomb.joker);
      t.passAround();
    }
    expect(a.view.scores[Team.a]!.totalScore, 10);
    expect(a.view.scores[Team.a]!.bombBonus, 0);
  });
  test('同点八张拆成两个四炸，另四张不能平压', () {
    final t = LocalTable(
      random: ArrangedRandom(['88888888', '99999999', '', '']),
    )..open();
    t['A'].first(4);
    t['B'].first(4);
    t['C'].pass();
    t['D'].pass();
    t.reject(() => t['A'].first(4), Violation.tooWeak);
    t['A'].pass();
    expect(t['B'].first(4).play.bomb, Bomb.four);
    t.passAround();
    expect(t.engine.ledger, isEmpty);
    final split = LocalTable(random: ArrangedRandom(['8888', '8888', '', '']))
      ..open();
    split['A'].first(4);
    split.reject(() => split['B'].first(4), Violation.tooWeak);
  });
  test('四人连续六七八炸和四王，喜钱逐手保留，分牌全归最后一手', () {
    final t = LocalTable(
      random: ArrangedRandom(['555555', 'TTTTTTT', 'KKKKKKKK', 'xxXX']),
      rules: RuleConfig(
        sixBonus: 0,
        sevenBonus: 71,
        eightBonus: 82,
        fourJokersBonus: 93,
      ),
    )..open();
    final steps = [
      (6, 30, 0, 0),
      (7, 100, 0, 71),
      (8, 180, 82, 71),
      (4, 180, 82, 164),
    ];
    for (final (n, pot, a, b) in steps) {
      t.current.first(n);
      final v = t['C'].view;
      expect(v.pendingScore, pot);
      expect(v.scores[Team.a]!.totalScore, a);
      expect(v.scores[Team.b]!.totalScore, b);
    }
    t.passAround();
    expect(t.current.id, 'D');
    expect(t.current.view.scores[Team.b]!.totalScore, 344);
    expect(t.engine.ledger.map((e) => (e.player, e.source, e.points)), [
      ('A', ScoreSource.pending, 30),
      ('B', ScoreSource.pending, 70),
      ('B', ScoreSource.bomb, 71),
      ('C', ScoreSource.pending, 80),
      ('C', ScoreSource.bomb, 82),
      ('D', ScoreSource.bomb, 93),
      ('D', ScoreSource.capture, 180),
    ]);
  });

  test('房主确认的自定义顺序整场有效，外部修改列表无效', () {
    final order = RuleConfig.defaultBombOrder.toList()..remove(Bomb.joker);
    order.insert(order.indexOf(Bomb.five), Bomb.joker);
    final pairs = Rank.values.toList()
      ..remove(Rank.smallJoker)
      ..add(Rank.smallJoker);
    final config = RuleConfig(bombOrder: order, pairOrder: pairs);
    pairs.clear();
    order.clear();
    final t = LocalTable(
      random: ArrangedRandom.withCards([
        cards('5TK', suit: Suit.hearts),
        cards('xX'),
        cards('33333'),
        [],
      ]),
      rules: config,
    )..open();
    t['A'].first(3);
    t['B'].first(2);
    t['C'].first(5);
    t.passAround();
    expect(t['D'].view.scores[Team.a]!.capturedScore, 25);
    final second = LocalTable(
      random: ArrangedRandom(['XX', 'xx', '', '']),
      rules: config,
    )..open();
    second['A'].first(2);
    second['B'].first(2);
    second.passAround();
    expect(second.current.id, 'B');
  });

  test('自定义喜钱不受对手收桌影响，先12走的一方可因总分落败', () {
    final t = LocalTable(
      random: ArrangedRandom(['3', '6666664', '7777777', '']),
      rules: RuleConfig(sixBonus: 251, sevenBonus: 0),
    )..open();
    t['A'].first(1);
    t['B'].first(6);
    t['C'].first(7);
    t.passAround();
    t.shed();
    t.shed();
    final v = t['D'].view;
    expect(v.finishOrder, ['C', 'A']);
    expect(v.scores[Team.a]!.finishBonus, 50);
    expect(v.scores[Team.b]!.bombBonus, 251);
    expect(v.gameOutcome, Outcome.teamB);
    expect(v.matchOutcome, Outcome.teamB);
  });

  test('负喜钱、重复档位、遗漏对子和非正局数在发牌前拒绝', () {
    for (final create in [
      () => RuleConfig(sixBonus: -1),
      () => RuleConfig(sevenBonus: -1),
      () => RuleConfig(eightBonus: -1),
      () => RuleConfig(fourJokersBonus: -1),
      () => RuleConfig(bombOrder: List.filled(12, Bomb.six)),
      () => RuleConfig(pairOrder: Rank.values.sublist(1)),
      () => RuleConfig(targetGames: 0),
      () => RuleConfig(targetGames: -1),
    ]) {
      expect(create, throwsArgumentError);
    }
  });
}
