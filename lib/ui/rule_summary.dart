import '../qianjiang_510k.dart';
import 'cards.dart';
import 'kit.dart';

void rulesDialog(BuildContext c, RuleConfig rules, {String title = '潜江玩法'}) {
  final extras = [
    for (final b in [Bomb.six, Bomb.seven, Bomb.eight, Bomb.fourJokers])
      if (rules.bonus(b) > 0) '${bombName(b)} +${rules.bonus(b)}',
  ];
  final combos = [
    for (final p in OptionalPlay.values)
      if (!rules.disabledPlays.contains(p)) optionName(p),
  ];
  final direction = rules.direction == Direction.clockwise ? '顺时针' : '逆时针';
  final team = rules.teamMode == TeamMode.random ? '随机组队' : '自由选座';
  final games = rules.targetGames == null ? '手动结束' : '${rules.targetGames} 局';
  final bombs = rules.bombOrder
      .where((b) => !rules.disabledBombs.contains(b))
      .map(bombName);
  final disabled = [
    ...rules.disabledBombs.map(bombName),
    ...rules.disabledPlays.map(optionName),
  ];
  final sections = [
    ('对局设置', '$team  ·  $direction  ·  $games  ·  每手 ${rules.turnSeconds} 秒'),
    ('开局与组队', '四人玩两副牌，每人 27 张。坐对面的是队友，每局随机选一人先出。'),
    (
      '计分方式',
      [
        rules.countLeftovers ? '余牌计分，剩一人或两人时，分牌都归持有人所在队。' : '余牌不计分。',
        if (!rules.bonusEnabled)
          '本场不计喜钱。'
        else if (extras.isEmpty)
          '已启用的炸弹均无喜钱。'
        else
          '喜钱出牌即得，被压仍保留。\n${extras.join('  ·  ')}',
      ].join('\n'),
    ),
    ('普通牌型', ['单张', ...combos].join('、')),
    (
      '出牌顺序',
      [
        '点数从小到大为 3 到 A、2、小王、大王。同型同组数才能跟牌，炸弹可压普通牌。',
        if (!rules.disabledPlays.contains(OptionalPlay.twoPairs)) '两组连对只能升一级。',
        if ([
          OptionalPlay.threePairs,
          OptionalPlay.twoTriples,
          OptionalPlay.threeTriples,
        ].any((p) => !rules.disabledPlays.contains(p)))
          '其他连牌可跳级。',
        if (combos.any((s) => s.contains('连'))) '连牌不含 2 和王。',
      ].join(),
    ),
    if (!rules.disabledPlays.contains(OptionalPlay.pair))
      ('对子 · 从小到大', rules.pairOrder.map(pairName).join(' ＜ ')),
    if (disabled.isNotEmpty) ('本场禁用', disabled.join('、')),
    (
      '炸弹 · 从小到大',
      bombs.isEmpty ? '全部禁用' : '${bombs.join(' ＜ ')}。普通炸弹同张数比点数。允许拆炸。',
    ),
    (
      '拿分与接风',
      '5 计 5 分，10 和 K 各计 10 分。其余玩家都过后由最后出牌者收分再领出。过后可重新跟牌。有人出完立即收分，队友接风，不可再压。',
    ),
    ('胜负', '同队两人走完即结束。12 走加 50，13 走加 20，23 走不加分。按总分定胜负。'),
  ];
  sheet<void>(
    c,
    title,
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (name, body) in sections) ...[
          label(name, color: gold, bold: true, size: 16),
          const SizedBox(height: 5),
          Text(body, style: type(14).copyWith(height: 1.55)),
          const SizedBox(height: 13),
        ],
      ],
    ),
    width: 540,
  );
}
