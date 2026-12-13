import 'package:flutter/services.dart';

import '../local/session.dart';
import '../qianjiang_510k.dart';
import 'kit.dart';

void console(BuildContext c, LocalSession s) {
  sheet<void>(
    c,
    s.canEdit
        ? '玩法设置'
        : s.locked
        ? '本场规则 · 已锁定'
        : '本场规则 · 仅房主可改',
    _Config(s),
    width: 690,
    fixed: true,
  );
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
    if (values.take(4).any((x) => x < 0)) {
      setState(() => error = '请填写四项喜钱，可设为 0');
      return;
    }
    if (mode == 1 && values[4] < 2) {
      setState(() => error = '累计局数至少为 2');
      return;
    }
    if (values[5] < RuleConfig.minTurnSeconds ||
        values[5] > RuleConfig.maxTurnSeconds) {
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
        bombOrder: r.bombOrder,
        pairOrder: r.pairOrder,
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
  @override
  Widget build(BuildContext context) {
    final left = Column(
      children: [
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
        choices('比赛模式', ['单局', '累计', '手动结束'], mode, (i) => mode = i),
        if (mode == 1)
          Row(
            children: [
              label('目标局数'),
              const SizedBox(width: 12),
              Expanded(child: field(4)),
            ],
          ),
      ],
    );
    final right = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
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
            const SizedBox(width: 8),
            SizedBox(width: 78, child: field(5)),
          ],
        ),
        const SizedBox(height: 8),
        label('喜钱设置  ·  分', color: muted, size: 13),
        for (final (i, title) in ['六炸', '七炸', '八炸', '双王炸'].indexed)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              children: [
                SizedBox(width: 65, child: label(title, size: 15)),
                Expanded(child: field(i)),
              ],
            ),
          ),
      ],
    );
    return ActionBody(
      action: s.canEdit
          ? Row(
              children: [
                Expanded(
                  child: Text(
                    error ?? '超时自动过牌，先出时自动出最小单张。',
                    style: type(13, color: error == null ? muted : gold),
                  ),
                ),
                Command('保存规则', save, width: 140, tone: Tone.flame),
              ],
            )
          : label(
              s.locked
                  ? '本场结束后可返回房间修改规则'
                  : s.online
                  ? '仅房主可在开局前修改规则'
                  : '请切换至房主座位修改规则',
              color: gold,
            ),
      children: [
        LayoutBuilder(
          builder: (c, box) => box.maxWidth < 410
              ? Column(children: [left, right])
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 6, child: left),
                    const SizedBox(width: 20),
                    Expanded(flex: 5, child: right),
                  ],
                ),
        ),
        if (!s.canEdit) label('超时自动过牌，先出时自动出最小单张。', color: muted),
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
}
