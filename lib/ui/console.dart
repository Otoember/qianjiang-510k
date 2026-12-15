import 'package:flutter/services.dart';

import '../local/session.dart';
import '../qianjiang_510k.dart';
import 'kit.dart';
import 'cards.dart';
import 'rule_order.dart';
import 'sound.dart';
import '../audio/game_audio.dart';

void console(BuildContext c, LocalSession s) {
  sheet<void>(
    c,
    s.canEdit
        ? '玩法设置'
        : s.locked
        ? '本场规则 · 已锁定'
        : '本场规则 · 仅房主可改',
    _Config(s),
    width: 810,
    fixed: true,
  );
}

enum QuickRule {
  direction('出牌方向'),
  games('比赛局数'),
  seconds('出牌限时');

  const QuickRule(this.title);
  final String title;
}

Future<void> quickRule(BuildContext c, LocalSession s, QuickRule field) async {
  if (!s.canEdit) return;
  final current = s.rules;
  final room = s.code;
  final direction = field == QuickRule.direction;
  final games = field == QuickRule.games;
  final value = direction
      ? 0
      : await sheet<int>(
          c,
          field.title,
          _RulePicker(
            games: games,
            selected: games ? current.targetGames ?? 0 : current.turnSeconds,
          ),
          width: 402,
        );
  if (value == null || !s.canEdit || s.scene != Scene.room || s.code != room) {
    return;
  }
  final r = s.rules;
  final target = games ? (value == 0 ? null : value) : r.targetGames;
  final seconds = field == QuickRule.seconds ? value : r.turnSeconds;
  if (!direction && target == r.targetGames && seconds == r.turnSeconds) return;
  s.configure(
    RuleConfig(
      direction: direction
          ? (r.direction == Direction.clockwise
                ? Direction.counterclockwise
                : Direction.clockwise)
          : r.direction,
      targetGames: target,
      turnSeconds: seconds,
      teamMode: r.teamMode,
      sixBonus: r.sixBonus,
      sevenBonus: r.sevenBonus,
      eightBonus: r.eightBonus,
      fourJokersBonus: r.fourJokersBonus,
      bonusEnabled: r.bonusEnabled,
      countLeftovers: r.countLeftovers,
      disabledBombs: r.disabledBombs,
      disabledPlays: r.disabledPlays,
      bombOrder: r.bombOrder,
      pairOrder: r.pairOrder,
    ),
  );
}

class _RulePicker extends StatefulWidget {
  const _RulePicker({required this.games, required this.selected});
  final bool games;
  final int selected;
  @override
  State<_RulePicker> createState() => _RulePickerState();
}

class _RulePickerState extends State<_RulePicker> {
  String input = '';
  String? error;
  void apply() {
    final n = int.tryParse(input);
    if (n == null ||
        (widget.games
            ? n < 1
            : n < RuleConfig.minTurnSeconds || n > RuleConfig.maxTurnSeconds)) {
      setState(
        () => error = widget.games
            ? '局数至少为 1'
            : '请输入 ${RuleConfig.minTurnSeconds} 至 ${RuleConfig.maxTurnSeconds} 秒',
      );
      return;
    }
    Navigator.pop(context, n);
  }

  @override
  Widget build(BuildContext context) {
    final games = widget.games;
    final options = games
        ? const [1, 3, 5, 8, 10, 0]
        : const [5, 10, 15, 30, 60, 90];
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final row in [options.take(3), options.skip(3)])
          Padding(
            padding: const EdgeInsets.only(bottom: 9),
            child: Row(
              children: [
                for (final n in row)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: Command(
                        games
                            ? switch (n) {
                                0 => '手动结束',
                                1 => '单局',
                                _ => '$n 局',
                              }
                            : '$n 秒',
                        () => Navigator.pop(context, n),
                        tone: widget.selected == n ? Tone.amber : Tone.glass,
                        height: 40,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        const Divider(color: line, height: 15),
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const ValueKey('quick-number'),
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onChanged: (x) => input = x,
                onSubmitted: (_) => apply(),
                style: type(17, color: gold, bold: true),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: games ? '自定义局数' : '5 – 300 秒',
                  suffixText: games ? '局' : '秒',
                ),
              ),
            ),
            const SizedBox(width: 10),
            Command('确定', apply, width: 86, height: 40),
          ],
        ),
        if (error != null) label(error!, color: gold),
      ],
    );
  }
}

class _Config extends StatefulWidget {
  const _Config(this.session);
  final LocalSession session;
  @override
  State<_Config> createState() => _ConfigState();
}

class _ConfigState extends State<_Config> {
  late final s = widget.session;
  late final r = s.rules;
  int page = 0;
  late bool bonus = r.bonusEnabled, leftovers = r.countLeftovers;
  late final bombs = r.bombOrder.toList(), pairs = r.pairOrder.toList();
  late final banned = r.disabledBombs.toSet(),
      disabled = r.disabledPlays.toSet();
  late Direction direction = r.direction;
  late TeamMode teams = r.teamMode;
  late int mode = r.targetGames == 1
      ? 0
      : r.targetGames == null
      ? 2
      : 1;
  late final nums = [
    r.sixBonus,
    r.sevenBonus,
    r.eightBonus,
    r.fourJokersBonus,
    (r.targetGames ?? 1) > 1 ? r.targetGames! : 5,
    r.turnSeconds,
  ].map((v) => TextEditingController(text: '$v')).toList();
  String? error;
  @override
  void dispose() {
    for (final n in nums) {
      n.dispose();
    }
    super.dispose();
  }

  void save() {
    final values = [for (final c in nums) int.tryParse(c.text) ?? -1];
    if (!s.canEdit) return;
    if (!bonus) {
      final saved = [r.sixBonus, r.sevenBonus, r.eightBonus, r.fourJokersBonus];
      for (var i = 0; i < 4; i++) {
        if (values[i] < 0) values[i] = saved[i];
      }
    }
    if (values.take(4).any((x) => x < 0)) {
      page = 0;
      setState(() => error = '请填写四项喜钱，可设为 0');
      return;
    }
    if (mode == 1 && values[4] < 2) {
      page = 0;
      setState(() => error = '累计局数至少为 2');
      return;
    }
    if (values[5] < RuleConfig.minTurnSeconds ||
        values[5] > RuleConfig.maxTurnSeconds) {
      page = 0;
      setState(
        () => error =
            '出牌限时请填 ${RuleConfig.minTurnSeconds} 至 ${RuleConfig.maxTurnSeconds} 秒',
      );
      return;
    }
    s.configure(
      RuleConfig(
        direction: direction,
        turnSeconds: values[5],
        teamMode: teams,
        targetGames: mode == 2
            ? null
            : mode == 0
            ? 1
            : values[4],
        sixBonus: values[0],
        sevenBonus: values[1],
        eightBonus: values[2],
        fourJokersBonus: values[3],
        bonusEnabled: bonus,
        countLeftovers: leftovers,
        disabledBombs: banned,
        disabledPlays: disabled,
        bombOrder: bombs,
        pairOrder: pairs,
      ),
    );
    Navigator.pop(context);
  }

  Widget field(int index) => TextField(
    key: ValueKey('number$index'),
    controller: nums[index],
    scrollPadding: const EdgeInsets.symmetric(vertical: 16),
    readOnly: !s.canEdit,
    textAlign: TextAlign.center,
    keyboardType: TextInputType.number,
    style: type(17, color: gold, bold: true),
    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
    decoration: const InputDecoration(
      isDense: true,
      contentPadding: EdgeInsets.symmetric(horizontal: 6, vertical: 10),
    ),
  );
  Widget choices(
    String title,
    List<String> options,
    int index,
    ValueChanged<int> onChange,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 5),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        label(title, color: muted, size: 13),
        const SizedBox(height: 4),
        Row(
          children: [
            for (final (i, option) in options.indexed)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(right: 5),
                  child: Command(
                    option,
                    s.canEdit ? () => setState(() => onChange(i)) : null,
                    tone: i == index ? Tone.amber : Tone.glass,
                    height: 35,
                    size: 14,
                  ),
                ),
              ),
          ],
        ),
      ],
    ),
  );
  Widget section(String title, IconData icon, List<Widget> body) => Container(
    decoration: panel(
      color: const Color(0xff0a282c),
      border: const Color(0x4461ab97),
    ),
    padding: const EdgeInsets.all(13),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(icon, size: 19, color: mint),
            const SizedBox(width: 7),
            label(title, color: mint, bold: true, size: 16),
          ],
        ),
        const SizedBox(height: 10),
        ...body,
      ],
    ),
  );

  Widget toggle(String title, String subtitle, bool on, VoidCallback change) =>
      InkWell(
        onTap: s.canEdit ? () => setState(change) : null,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    label(title, bold: true, size: 15),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: type(12, color: muted).copyWith(height: 1.4),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              RuleSwitch(title, on, s.canEdit ? () => setState(change) : null),
            ],
          ),
        ),
      );

  Widget basics() {
    final left = section('对局安排', Icons.tune_rounded, [
      choices('比赛模式', ['单局', '累计', '手动结束'], mode, (i) => mode = i),
      if (mode == 1)
        Row(
          children: [
            label('目标局数'),
            const Spacer(),
            SizedBox(width: 78, child: field(4)),
          ],
        ),
      choices(
        '出牌方向',
        ['顺时针', '逆时针'],
        direction.index,
        (i) => direction = Direction.values[i],
      ),
      choices(
        '组队方式',
        ['自由选座', '随机组队'],
        teams.index,
        (i) => teams = TeamMode.values[i],
      ),
      const SizedBox(height: 6),
      Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                label('出牌限时（秒）', bold: true, size: 15),
                label(
                  '每人 ${RuleConfig.minTurnSeconds}–${RuleConfig.maxTurnSeconds} 秒',
                  size: 12,
                  color: muted,
                ),
              ],
            ),
          ),
          SizedBox(width: 78, child: field(5)),
        ],
      ),
    ]);
    final right = section('计分方式', Icons.calculate_outlined, [
      toggle(
        '同队余牌计分',
        '终局时，无论剩一人还是两人，手里的 5、10、K 都计入本队。',
        leftovers,
        () => leftovers = !leftovers,
      ),
      const Divider(color: line, height: 16),
      toggle(
        '计算喜钱',
        bonus ? '出牌即得，被压仍保留。单位为分。' : '关闭后保留分值，本场不加喜钱。',
        bonus,
        () => bonus = !bonus,
      ),
      if (bonus)
        for (var row = 0; row < 2; row++)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              children: [
                for (var i = row * 2; i < row * 2 + 2; i++) ...[
                  if (i.isOdd) const SizedBox(width: 12),
                  Expanded(
                    child: Row(
                      children: [
                        SizedBox(
                          width: 48,
                          child: label(['六炸', '七炸', '八炸', '双王炸'][i], size: 14),
                        ),
                        Expanded(child: field(i)),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
      if (bonus &&
          banned.any(
            const {Bomb.six, Bomb.seven, Bomb.eight, Bomb.fourJokers}.contains,
          ))
        Text('禁用的炸弹不会产生喜钱。', style: type(12, color: gold)),
    ]);
    return Column(
      children: [
        LayoutBuilder(
          builder: (c, box) => box.maxWidth < 585
              ? Column(children: [left, const SizedBox(height: 10), right])
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: left),
                    const SizedBox(width: 14),
                    Expanded(child: right),
                  ],
                ),
        ),
        if (GameAudio.current != null)
          const Align(alignment: Alignment.centerLeft, child: SoundButton()),
        if (s.p2p)
          ExpansionTile(
            title: const Text('连接记录'),
            children: [
              for (final event in s.networkLog.reversed)
                Text(event, style: type(13, color: muted)),
            ],
          ),
      ],
    );
  }

  Widget ordinary() {
    const examples = [
      '如 88',
      '如 777',
      '如 3344，只能升一级',
      '如 334455，可跳级',
      '如 333444，可跳级',
      '如 333444555，可跳级',
    ];
    return section('普通牌型', Icons.style_outlined, [
      Text('各牌型独立开关。单张始终可用，保证每个人都能出完牌。', style: type(13, color: muted)),
      const SizedBox(height: 8),
      LayoutBuilder(
        builder: (c, box) => Wrap(
          spacing: 12,
          runSpacing: 10,
          children: [
            for (final item in OptionalPlay.values)
              Container(
                width: box.maxWidth < 500
                    ? box.maxWidth
                    : (box.maxWidth - 12) / 2,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 7,
                ),
                decoration: panel(
                  color: disabled.contains(item) ? deep : ink,
                  border: disabled.contains(item)
                      ? const Color(0x55ff9977)
                      : line,
                ),
                child: toggle(
                  optionName(item),
                  examples[item.index],
                  !disabled.contains(item),
                  () {
                    if (!disabled.remove(item)) disabled.add(item);
                  },
                ),
              ),
          ],
        ),
      ),
    ]);
  }

  void resetPage() => setState(() {
    if (page == 1) {
      bombs.setAll(0, RuleConfig.defaultBombOrder);
      banned.clear();
    } else if (page == 2) {
      disabled.clear();
    } else {
      pairs.setAll(0, Rank.values);
    }
  });

  @override
  Widget build(BuildContext context) {
    final editable = s.canEdit;

    final tabs = ['对局与计分', '炸弹排序', '普通牌型', '对子排序'];
    final note = s.locked
        ? '本场结束后可返回房间修改规则'
        : !editable
        ? (s.online ? '仅房主可在开局前修改规则' : '请切换至房主座位修改规则')
        : page == 0
        ? '超时自动过牌，先出时自动出最小单张。'
        : page == 1
        ? '已启用 ${bombs.length - banned.length} / ${bombs.length} 种炸弹'
        : page == 2
        ? '已禁用 ${disabled.length} 种普通牌型'
        : disabled.contains(OptionalPlay.pair)
        ? '对子已禁用，启用后排序生效。'
        : '仅影响对子，不改变连对和单张。';
    return SizedBox(
      height: 461,
      child: LayoutBuilder(
        builder: (context, box) => Column(
          children: [
            if (box.maxHeight >= 155) ...[
              Container(
                padding: const EdgeInsets.all(4),
                decoration: panel(
                  color: deep,
                  border: Colors.transparent,
                  radius: 12,
                ),
                child: Row(
                  children: [
                    for (final (i, title) in tabs.indexed)
                      Expanded(
                        child: Material(
                          color: page == i ? jade : Colors.transparent,
                          borderRadius: BorderRadius.circular(9),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(9),
                            onTap: () => setState(() {
                              page = i;
                              error = null;
                            }),
                            child: SizedBox(
                              height: 39,
                              child: Center(
                                child: label(
                                  title,
                                  color: page == i ? paper : muted,
                                  bold: page == i,
                                  size: 15,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
            Expanded(
              child: ActionBody(
                key: ValueKey(page),
                pinAction: true,
                action: Row(
                  children: [
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: label(
                          error ?? note,
                          color: error == null ? muted : gold,
                          size: 13,
                        ),
                      ),
                    ),
                    if (editable) ...[
                      if (page != 0) ...[
                        Command(
                          '本页恢复默认',
                          resetPage,
                          tone: Tone.glass,
                          width: 123,
                          height: 40,
                          size: 14,
                        ),
                        const SizedBox(width: 10),
                      ],
                      Command('保存规则', save, width: 132, tone: Tone.flame),
                    ],
                  ],
                ),
                children: [
                  switch (page) {
                    0 => basics(),
                    1 => RuleOrder<Bomb>(
                      items: bombs,
                      name: bombName,
                      disabled: banned,
                      changed: editable ? () => setState(() {}) : null,
                    ),
                    2 => ordinary(),
                    _ => RuleOrder<Rank>(
                      items: pairs,
                      name: pairName,
                      changed: editable ? () => setState(() {}) : null,
                    ),
                  },
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
