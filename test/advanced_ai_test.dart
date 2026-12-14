import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:qianjiang_510k/players/computer.dart';
import 'package:qianjiang_510k/next/omni_ai.dart';
import 'package:qianjiang_510k/next/public_ai.dart';
import 'package:qianjiang_510k/qianjiang_510k.dart';

import 'deal_fixture.dart';

void main() {
  // No higher ordinary triple in B's hand, but two fours and a joker bomb.
  GameEngine replyTo(String lead, {bool lastCard = false}) {
    final g = startGame(
      random: ArrangedRandom([
        lastCard ? '${lead}8' : lead,
        '3333444466778899TJJQQAA22xX',
        '',
        '',
      ]),
    );
    if (lastCard) g.shed(keep: lead.length + 1);
    g.leadFirst(lead.length);
    return g;
  }

  for (final level in Difficulty.values) {
    test('${level.label} 开局空桌不炸，30 分争抢，对手报单出三张时按策略决定是否截牌', () {
      final bots = ComputerSeats()..levels['B'] = level;
      final empty = replyTo('777');
      expect(empty.current.pendingScore, 0);
      expect(bots.decide(empty), isNull);
      final points = replyTo('KKK');
      expect(points.current.pendingScore, 30);
      expect(points.play('B', bots.decide(points)!).play.bomb, isNotNull);
      final block = replyTo('777', lastCard: true);
      expect(block.current.remaining['A'], 1);
      // A has one card left and cannot go out on this triple.
      if (level == Difficulty.easy) {
        expect(block.play('B', bots.decide(block)!).play.bomb, isNotNull);
      } else {
        expect(bots.decide(block), isNull);
      }
    });
  }
  for (final level in [Difficulty.normal, Difficulty.hard]) {
    test('${level.label} 有王炸且开局只接得起炸弹时，不拆不抢', () {
      final g = replyTo('X');
      final bots = ComputerSeats()..levels['B'] = level;
      expect(bots.decide(g), isNull);
    });
    test('${level.label} 开局单 K 只有 10 分，留住唯一的四炸', () {
      final g = startGame(
        random: ArrangedRandom(['K', '3333444666777888999TTTJJJQQ', '', '']),
      );
      g.leadFirst(1);
      expect(g.current.pendingScore, 10);
      expect(suggestions(g.current), hasLength(1));
      final bots = ComputerSeats()..levels['B'] = level;
      expect(bots.decide(g), isNull);
    });
    test('${level.label} 对手出 5 时不拆炸弹或王炸接牌', () {
      final g = replyTo('5');
      final bots = ComputerSeats()..levels['B'] = level;
      final move = bots.decide(g);
      if (move != null) {
        final p = g.play('B', move).play;
        expect(p.pattern, Pattern.single);
        expect(p.rank!.isJoker, isFalse);
      }
    });
  }

  for (final direction in Direction.values) {
    test('进阶在${direction.name}领对子送真人队友走完，只有真人能操作自己手牌', () {
      final g = startGame(
        rules: RuleConfig(direction: direction),
        random: ArrangedRandom([
          '4466778899TJJQQKKAA22xx5678',
          '',
          'XX3',
          '',
        ], starter: 2),
      );
      g.shed(keep: 3);
      g.play('C', [g.current.ownHand.last.id]);
      g.pass(g.turn!);
      g.leadFirst(1);
      g.passToLeader();
      expect(g.turn, 'A');
      final seats = ComputerSeats()..levels['A'] = Difficulty.normal;
      final solo = seats.decide(g);
      expect(solo, publicMove(g.current, played: g.playedCards));
      seats.levels['A'] = Difficulty.hard;
      final move = seats.decide(g)!;
      expect(move, hasLength(2));
      expect(move, isNot(solo));
      g.play('A', move);
      expect(g.current.table.last.play.pattern, Pattern.pair);
      expect(() => seats.decide(g), throwsStateError);
      g.pass(g.turn!);
      expect(g.turn, 'C');
      expect(() => seats.decide(g), throwsStateError);
      g.play('C', g.current.ownHand.map((c) => c.id).toList());
      expect(g.current.finishOrder, ['C']);
      expect(g.turn, 'A');
      expect(g.current.freeLead, isTrue);
    });
  }

  test('只交换两家对手的暗牌，进阶按出牌顺序应对，入门和标准看不到交换', () {
    // The same lead can be best in both seat orders on an individual deal.
    // Check several deals and distinguish tactics, not physical duplicates.
    var changed = 0;
    for (var seed = 0; seed < 8; seed++) {
      final h = Deck.deal(random: Random(seed));
      final first = startGame(random: ArrangedRandom.withCards(h));
      final second = startGame(
        random: ArrangedRandom.withCards([h[0], h[3], h[2], h[1]]),
      );
      expect(first.current.ownHand, second.current.ownHand);
      expect(first.viewFor('C').ownHand, second.viewFor('C').ownHand);
      final bots = ComputerSeats();
      for (final level in [Difficulty.easy, Difficulty.normal]) {
        bots.levels['A'] = level;
        expect(bots.decide(first), bots.decide(second));
      }
      bots.levels['A'] = Difficulty.hard;
      final a = bots.decide(first)!, b = bots.decide(second)!;
      final x = first.play('A', a).play;
      final y = second.play('A', b).play;
      if ((x.pattern, x.rank, x.groups, x.bomb) !=
          (y.pattern, y.rank, y.groups, y.bomb)) {
        changed++;
      }
      expect(first.viewFor('B').ownHand, h[1]);
      expect(second.viewFor('B').ownHand, h[3]);
    }
    expect(changed, greaterThan(0));
  });

  test('只记已打出的牌，拒绝的动作不记入，新局清空', () {
    final g = startGame(rules: RuleConfig(targetGames: 2));
    final first = g.current.ownHand.first;
    expect(
      () => g.play(g.turn!, [first.id, first.id]),
      throwsA(isA<RuleViolation>()),
    );
    expect(g.playedCards, isEmpty);
    g.leadFirst(1);
    g.passToLeader();
    expect(g.playedCards, [first]);
    expect(g.playedCards.clear, throwsUnsupportedError);
    g.shed();
    g.shed();
    expect(g.phase, Phase.betweenGames);
    readyAndStart(g);
    expect(g.playedCards, isEmpty);
  });

  test('洗座后按实际队友决策，推演不改真局，反向牌序可走到结算', () {
    var searched = false;
    for (var seed = 0; seed < 5; seed++) {
      final g = startGame(
        random: Random(seed),
        rules: RuleConfig(
          teamMode: TeamMode.random,
          pairOrder: Rank.values.reversed.toList(),
          bombOrder: Bomb.values.reversed.toList(),
        ),
      );
      final bots = ComputerSeats();
      for (final name in g.seats) {
        bots.levels[name] = Difficulty.hard;
      }
      final plans = [
        for (var i = 0; i < 2; i++) TeamPlan(g.seats[i], g.seats[i + 2]),
      ];
      while (g.turn != null) {
        final v = g.current;

        final played = g.playedCards;
        final move = bots.decide(g);
        expect(
          move,
          omniMove(
            v,
            teamPlan: plans[v.seats.indexOf(v.player) % 2],
            hands: [for (final id in v.seats) g.viewFor(id).ownHand],
            played: played,
          ),
        );
        if (played.length >= 96 && v.freeLead && v.ownHand.length > 1) {
          searched = true;
        }
        expect(g.playedCards, played);
        expect(g.current.ownHand, v.ownHand);
        if (move == null) {
          g.pass(g.turn!);
        } else {
          g.play(g.turn!, move);
        }
      }
      expect(g.phase, Phase.ended);
    }
    expect(searched, isTrue);
  });
}
