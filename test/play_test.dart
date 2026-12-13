import 'package:flutter_test/flutter_test.dart';
import 'package:qianjiang_510k/core/cards/deck.dart';
import 'package:qianjiang_510k/core/config/rule_config.dart';
import 'package:qianjiang_510k/core/rules/play.dart';

import 'fixtures.dart';

void main() {
  final rules = RuleConfig();
  final mixedPlay = Play.recognize(mixed)!;
  final ladder = <Bomb, Play>{
    Bomb.mixed510k: mixedPlay,
    Bomb.four: play('2222'),
    Bomb.joker: play('xX'),
    Bomb.diamonds510k: play('KT5', suit: Suit.diamonds),
    Bomb.clubs510k: play('T5K', suit: Suit.clubs),
    Bomb.hearts510k: play('5TK', suit: Suit.hearts),
    Bomb.five: play('22222'),
    Bomb.spades510k: play('5TK', suit: Suit.spades),
    Bomb.six: play('222222'),
    Bomb.seven: play('2222222'),
    Bomb.eight: play('22222222'),
    Bomb.fourJokers: play('XxxX'),
  };

  for (final entry in {
    '3': (Pattern.single, 1),
    'xx': (Pattern.pair, 1),
    '222': (Pattern.triple, 1),
    '3434': (Pattern.pairRun, 2),
    'KKAA': (Pattern.pairRun, 2),
    'QQKKAA': (Pattern.pairRun, 3),
    '333444': (Pattern.tripleRun, 2),
    'QQQKKKAAA': (Pattern.tripleRun, 3),
  }.entries) {
    test('识别 ${entry.key}', () {
      final p = play(entry.key);
      expect((p.pattern, p.groups), entry.value);
    });
  }
  for (final s in [
    '',
    '34567',
    '3334',
    '33344',
    'xxX',
    'xXX',
    '3355',
    '3355JJ',
    '2233',
    'AA22',
    '22xx',
    'A22',
    '33445566',
    '333555',
    '2223333',
    '33344455',
    '333444555666',
    'AAA222',
    '222333',
    '333444666',
    '44556677',
    '55K',
    'T5x',
  ]) {
    test('拒绝非法牌型 [$s]', () => expect(Play.recognize(cards(s)), isNull));
  }
  test('同牌面不同实体和重复ID，允许拆八炸、四王', () {
    final pair = cards('55', suit: Suit.diamonds);
    expect(Play.recognize(pair)!.pattern, Pattern.pair);
    expect(Play.recognize([pair.first, pair.first]), isNull);
    final eight = cards('88888888');
    for (var size = 1; size <= 8; size++) {
      expect(Play.recognize(eight.take(size).toList()), isNotNull);
    }
    final jokers = cards('xXxX');
    for (final i in [0, 2]) {
      expect(Play.recognize(jokers.sublist(i, i + 2))!.bomb, Bomb.joker);
    }
  });
  test('单牌、对子、坎及同张数炸弹逐点比较', () {
    for (var n = 1; n <= 8; n++) {
      final faces = (n <= 2 ? '3456789TJQKA2xX' : '3456789TJQKA2').split('');
      final plays = [for (final face in faces) play(face * n)];
      for (final (i, a) in plays.indexed) {
        for (final (j, b) in plays.indexed) {
          expect(a.beats(b, rules), i > j, reason: '$n $i $j');
        }
      }
    }
  });
  test('连对逐级与跳级，连坎跳级，禁止跨组或跨型', () {
    for (final (next, last, legal) in [
      ('4455', '3344', true),
      ('5566', '3344', false),
      ('KKAA', 'QQKK', true),
      ('8899TT', '334455', true),
      ('777888', '333444', true),
      ('777888999', '333444555', true),
      ('777888999', '333444', false),
      ('777888', '334455', false),
      ('8899TT', '3344', false),
      ('4455', '4455', false),
      ('444', '33', false),
      ('KK', '3', false),
    ]) {
      expect(
        play(next).beats(play(last), rules),
        legal,
        reason: '$next vs $last',
      );
      expect(play(last).beats(play(next), rules), isFalse);
    }
  });
  test('12档炸弹全矩阵与跨型压制', () {
    final bombs = ladder.values.toList();
    expect(bombs.map((p) => p.bomb), orderedEquals(ladder.keys));
    for (final (i, a) in bombs.indexed) {
      for (final (j, b) in bombs.indexed) {
        expect(a.beats(b, rules), i > j, reason: '${a.bomb} vs ${b.bomb}');
      }
      for (final normal in [
        'X',
        'XX',
        '222',
        'KKAA',
        'QQKKAA',
        'KKKAAA',
        'QQQKKKAAA',
      ]) {
        expect(a.beats(play(normal), rules), isTrue);
        expect(play(normal).beats(a, rules), isFalse);
      }
    }
  });
  test('所有64种510K花色组合，杂色互不压制', () {
    for (final a in Suit.values) {
      for (final b in Suit.values) {
        for (final c in Suit.values) {
          final p = Play.recognize([
            ...cards('5', suit: a),
            ...cards('T', suit: b),
            ...cards('K', suit: c),
          ])!;
          final suited = a == b && b == c;
          expect(p.bomb, suited ? play('5TK', suit: a).bomb : Bomb.mixed510k);
          expect(p.beats(mixedPlay, rules), suited);
          expect(mixedPlay.beats(p, rules), isFalse);
        }
      }
    }
  });
  test('默认喜钱、可选顺序、配置防篡改', () {
    expect(ladder.keys.map(rules.bonus), [
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      100,
      200,
      400,
      400,
    ]);
    final order = ladder.keys.toList().reversed.toList();
    final reversed = RuleConfig(
      bombOrder: order,
      pairOrder: Rank.values.reversed.toList(),
    );
    order.clear();
    expect(mixedPlay.beats(play('xX'), reversed), isTrue);
    expect(play('xx').beats(play('XX'), reversed), isTrue);
    expect(() => reversed.bombOrder.clear(), throwsUnsupportedError);
    expect(() => RuleConfig(bombOrder: []), throwsArgumentError);
    expect(() => RuleConfig(sixBonus: -1), throwsArgumentError);
    expect(() => RuleConfig(targetGames: 0), throwsArgumentError);
    expect(RuleConfig(eightBonus: 0).bonus(Bomb.eight), 0);
  });
}
