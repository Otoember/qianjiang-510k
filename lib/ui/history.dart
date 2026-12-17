import '../local/session.dart';
import '../qianjiang_510k.dart';
import 'kit.dart';
import 'move_history.dart';
import '../network/wire.dart';
import 'rule_summary.dart';

const _blue = Color(0xffa6d4ff);
const _teams = ['甲队', '乙队'];
const _tints = [mint, _blue];

/// Old records lack score components and player metadata. Never infer missing
/// credits from the final score, or identify a player by today's nickname.
class _Round {
  _Round(this.data);
  final Map<String, dynamic> data;
  late final RuleConfig? rules = _readRules();
  RuleConfig? _readRules() {
    final saved = data['rules'];
    if (saved is! Json) return null;
    try {
      return Wire.rules(saved);
    } on ArgumentError {
      return null;
    } on TypeError {
      return null;
    } on StateError {
      return null;
    }
  }

  late final seats = List<String>.from(data['seats']);
  late final order = List<String>.from(data['order']);
  late final scores = List<int>.from(data['scores']);
  late final totals = List<int>.from(data['totals']);
  late final players = [...order, ...seats.where((id) => !order.contains(id))];
  late final bots = Set<String>.from(data['bots'] ?? const []);
  late final credits = List<Map<String, dynamic>>.from(
    data['credits'] ?? const [],
  );
  late final parts = (data['parts'] as List?)
      ?.map((v) => List<int>.from(v))
      .toList();
  int? icon(int seat) => data['icons']?[seat];
  String name(int seat) {
    final id = seats[seat];
    return bots.contains(id) ? id.replaceFirst('AI·', '') : id;
  }

  String get when => data['time'];
  String get subtitle {
    final mode = data['mode'];
    final total = data['target'];
    final game = data['game'];
    return [
      ?mode,
      if (total == 1)
        '单局'
      else if (total != null)
        '第 $game / $total 局'
      else
        '第 $game 局',
    ].join(' · ');
  }

  int? get surrendered => data['surrendered'];
  int get winner => surrendered != null
      ? 1 - surrendered!
      : scores[0] == scores[1]
      ? -1
      : (scores[0] > scores[1] ? 0 : 1);
  String get outcome => winner < 0 ? '平局' : '${_teams[winner]}胜';
  String get totalLabel {
    if (surrendered != null) return '全场$outcome';
    if (data['ended'] != true) return '累计比分';
    return switch (Outcome.compare(totals.first, totals.last)) {
      Outcome.teamA => '全场甲队胜',
      Outcome.teamB => '全场乙队胜',
      Outcome.draw => '全场平局',
    };
  }
}

void historyDialog(BuildContext c, LocalSession s) {
  showDialog<void>(
    context: c,
    barrierColor: const Color(0xb8001015),
    builder: (_) => _History(s),
  );
}

class _History extends StatefulWidget {
  const _History(this.session);
  final LocalSession session;
  @override
  State<_History> createState() => _HistoryState();
}

class _HistoryState extends State<_History> {
  late final rounds = widget.session.records.map(_Round.new).toList();
  _Round? selected;
  bool showCredits = false;
  void back() => setState(() {
    selected = null;
    showCredits = false;
  });

  @override
  Widget build(BuildContext context) {
    final r = selected;
    return PopScope(
      canPop: r == null,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) back();
      },
      child: Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        backgroundColor: Colors.transparent,
        child: Container(
          width: 850,
          height: r != null && !showCredits ? 370 : 550,
          decoration: panel(
            radius: 20,
            color: const Color(0xff082a2e),
            border: const Color(0xffb49863),
          ),
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
          child: Column(
            children: [
              SizedBox(
                height: 45,
                child: Row(
                  children: [
                    if (r != null)
                      IconButton(
                        tooltip: '返回战绩',
                        onPressed: back,
                        icon: const Icon(Icons.arrow_back_rounded, color: gold),
                      )
                    else
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 8),
                        child: Icon(
                          Icons.emoji_events_rounded,
                          color: gold,
                          size: 24,
                        ),
                      ),
                    label(
                      r == null ? '历史战绩' : '对局详情',
                      color: gold,
                      bold: true,
                      size: 20,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: label(
                          r == null
                              ? '最近 ${rounds.length} 局'
                              : '${r.when} · 房间 ${r.data['code']}',
                          color: muted,
                          size: 13,
                        ),
                      ),
                    ),
                    if (r != null && r.data['moves'] is List) ...[
                      Command(
                        '出牌记录',
                        () => sheet<void>(
                          context,
                          '出牌记录 · 第 ${r.data['game']} 局',
                          MoveHistory(r.seats, Wire.readMoves(r.data['moves'])),
                          width: 684,
                          fixed: true,
                        ),
                        width: 86,
                        height: 32,
                        size: 13,
                        tone: Tone.glass,
                      ),
                      const SizedBox(width: 8),
                    ],
                    if (r?.rules != null) ...[
                      Command(
                        '本局规则',
                        () => rulesDialog(
                          context,
                          r!.rules!,
                          title: '本局规则 · 第 ${r.data['game']} 局',
                        ),
                        height: 32,
                        width: 90,
                        size: 13,
                        tone: Tone.glass,
                      ),
                      const SizedBox(width: 8),
                    ],
                    if (r != null && r.credits.isNotEmpty)
                      Command(
                        showCredits ? '返回概览' : '得分明细',
                        () => setState(() => showCredits = !showCredits),
                        height: 32,
                        width: 104,
                        size: 13,
                        tone: Tone.glass,
                        icon: showCredits
                            ? Icons.grid_view_rounded
                            : Icons.receipt_long_rounded,
                      ),
                    IconButton(
                      tooltip: '关闭',
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded, color: muted),
                    ),
                  ],
                ),
              ),
              if (widget.session.storageError)
                label('无法读取本机存储，仅显示本次记录。', color: gold, size: 13),
              Expanded(
                child: r != null
                    ? _Detail(r, showCredits)
                    : rounds.isEmpty
                    ? const _Empty()
                    : ListView.separated(
                        key: const PageStorageKey('history-list'),
                        itemCount: rounds.length,
                        padding: const EdgeInsets.only(bottom: 3),
                        separatorBuilder: (_, _) => const SizedBox(height: 9),
                        itemBuilder: (_, i) => _RoundCard(
                          rounds[i],
                          onTap: () => setState(() => selected = rounds[i]),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();
  @override
  Widget build(BuildContext context) => Column(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      const Icon(Icons.history_rounded, size: 50, color: mint),
      const SizedBox(height: 9),
      label('还没有完成的对局', bold: true, size: 18),
      const SizedBox(height: 5),
      label('打完一局后，就能在这里查看比分和得分明细。', color: muted, size: 14),
    ],
  );
}

class _RoundCard extends StatelessWidget {
  const _RoundCard(this.r, {this.onTap});
  final _Round r;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final detail = onTap == null;
    return Material(
      color: const Color(0xff0c3a3b),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: line),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!detail)
              Container(
                height: 29,
                color: const Color(0x5500161b),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    label(r.when, color: muted, size: 12),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: label(r.subtitle, color: paper, size: 13),
                      ),
                    ),
                    label('查看详情', color: gold, size: 13),
                    const Icon(
                      Icons.chevron_right_rounded,
                      color: gold,
                      size: 18,
                    ),
                  ],
                ),
              ),
            SizedBox(
              height: 81,
              child: Row(
                children: [
                  Expanded(flex: 4, child: _Side(r, 0)),
                  Expanded(
                    flex: 3,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(20),
                            color: r.winner < 0 ? muted : gold,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 2,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  r.winner < 0
                                      ? Icons.handshake_rounded
                                      : Icons.emoji_events_rounded,
                                  color: deep,
                                  size: 16,
                                ),
                                const SizedBox(width: 4),
                                label(
                                  r.outcome,
                                  color: deep,
                                  bold: true,
                                  size: 14,
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 3),
                        Row(
                          children: [
                            for (final i in [0, 1]) ...[
                              if (i == 1)
                                label('∶', color: muted, size: 24, bold: true),
                              Expanded(
                                child: label(
                                  '${r.scores[i]}',
                                  size: 28,
                                  color: r.winner == i ? gold : paper,
                                  bold: true,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                  Expanded(flex: 4, child: _Side(r, 1)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Side extends StatelessWidget {
  const _Side(this.r, this.team);
  final _Round r;
  final int team;
  @override
  Widget build(BuildContext c) {
    final left = team == 0, won = r.winner == team;
    final color = _tints[team];
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: left ? Alignment.centerLeft : Alignment.centerRight,
          end: left ? Alignment.centerRight : Alignment.centerLeft,
          colors: [
            (won ? gold : color).withValues(alpha: won ? .14 : .055),
            Colors.transparent,
          ],
        ),
      ),
      child: Row(
        textDirection: left ? TextDirection.ltr : TextDirection.rtl,
        children: [
          Container(width: 4, color: won ? gold : color.withValues(alpha: .50)),
          const SizedBox(width: 7),
          label(_teams[team], color: color, bold: true, size: 15),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                for (final seat in [team, team + 2])
                  _Player(r, seat, reverse: !left),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Player extends StatelessWidget {
  const _Player(this.r, this.seat, {this.reverse = false});
  final _Round r;
  final int seat;
  final bool reverse;
  @override
  Widget build(BuildContext c) {
    final id = r.seats[seat], ai = r.bots.contains(id), face = r.icon(seat);
    final color = _tints[seat % 2];
    return Row(
      textDirection: reverse ? TextDirection.rtl : TextDirection.ltr,
      children: [
        if (face != null)
          Portrait('$face', d: 29, tint: color, ai: ai)
        else
          Container(
            height: 28,
            width: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: deep,
              shape: BoxShape.circle,
              border: Border.all(color: color),
            ),
            child: label(
              ai ? 'AI' : id.characters.first,
              color: ai ? gold : color,
              size: 14,
              bold: true,
            ),
          ),
        const SizedBox(width: 7),
        Flexible(child: label(r.name(seat), size: 15, bold: true)),
        if (r.data['me'] == id) ...[
          const SizedBox(width: 4),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
            decoration: BoxDecoration(
              color: mint,
              borderRadius: BorderRadius.circular(5),
            ),
            child: label('我', size: 11, color: deep, bold: true),
          ),
        ],
      ],
    );
  }
}

class _Detail extends StatelessWidget {
  const _Detail(this.r, this.showCredits);
  final _Round r;
  final bool showCredits;
  @override
  Widget build(BuildContext c) {
    if (showCredits) {
      return ListView.separated(
        key: const ValueKey('credits'),
        itemCount: r.credits.length,
        padding: const EdgeInsets.all(5),
        separatorBuilder: (_, _) => const Divider(height: 1, color: line),
        itemBuilder: (_, i) {
          final e = r.credits[r.credits.length - 1 - i];
          final seat = e['seat'] as int;
          final reason = switch (e['kind']) {
            'bomb' => switch (e['bomb']) {
              'six' => '六炸喜钱',
              'seven' => '七炸喜钱',
              'eight' => '八炸喜钱',
              'fourJokers' => '双王炸喜钱',
              _ => '喜钱',
            },
            'leftover' => '余牌分',
            'finish' => '走牌奖励',
            _ => '抓分',
          };
          return SizedBox(
            height: 43,
            child: Row(
              children: [
                SizedBox(
                  width: 81,
                  child: label(
                    e['kind'] == 'leftover' || e['kind'] == 'finish'
                        ? '终局'
                        : "第 ${e['round']} 轮",
                    size: 13,
                    color: e['kind'] == 'leftover' || e['kind'] == 'finish'
                        ? gold
                        : muted,
                  ),
                ),
                SizedBox(
                  width: 56,
                  child: label(
                    _teams[seat % 2],
                    color: _tints[seat % 2],
                    bold: true,
                  ),
                ),
                Expanded(child: _Player(r, seat)),
                SizedBox(width: 84, child: label(reason, color: paper)),
                SizedBox(
                  width: 76,
                  child: label(
                    "+${e['points']}",
                    color: gold,
                    size: 17,
                    bold: true,
                  ),
                ),
              ],
            ),
          );
        },
      );
    }
    return SingleChildScrollView(
      child: Column(
        children: [
          _RoundCard(r),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 7),
            child: Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: label(r.subtitle, size: 13, color: muted),
                  ),
                ),
                label(
                  r.surrendered != null
                      ? '${_teams[r.surrendered!]}投降 · 全场${r.outcome}'
                      : r.data['target'] == 1
                      ? (r.winner < 0
                            ? '双方同分'
                            : '${_teams[r.winner]}领先 ${(r.scores.first - r.scores.last).abs()} 分')
                      : '${r.totalLabel}   ${r.totals.first} ∶ ${r.totals.last}',
                  size: 14,
                  color: gold,
                  bold: true,
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _Scores(r)),
              const SizedBox(width: 10),
              Expanded(child: _Order(r)),
            ],
          ),
        ],
      ),
    );
  }
}

class _Scores extends StatelessWidget {
  const _Scores(this.r);
  final _Round r;
  Widget _line(
    String title,
    List<int>? values, {
    bool emphasis = false,
    double height = 26,
  }) {
    return SizedBox(
      height: height,
      child: Row(
        children: [
          for (final i in [0, 1]) ...[
            if (i == 1)
              SizedBox(
                width: 90,
                child: label(
                  title,
                  size: 14,
                  color: emphasis ? paper : muted,
                  bold: emphasis,
                ),
              ),
            Expanded(
              child: label(
                values == null ? _teams[i] : '${values[i]}',
                size: emphasis ? 16 : 15,
                bold: true,
                color: emphasis ? _tints[i] : paper,
              ),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final parts = r.parts;
    final hasLeftover = parts != null && parts.every((p) => p.length >= 4);
    final rows = [
      ('抓分', 0),
      if (hasLeftover) ('余牌分', 3),
      if (r.rules?.bonusEnabled != false) ('喜钱', 1),
      ('走牌奖励', 2),
    ];
    return Container(
      decoration: panel(color: deep),
      padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 5),
      child: Column(
        children: [
          _line('得分对比', null, emphasis: true),
          const Divider(height: 6, color: line),
          if (parts != null)
            for (final (title, idx) in rows)
              _line(title, [
                parts[0][idx],
                parts[1][idx],
              ], height: hasLeftover ? 23.5 : 26)
          else
            const SizedBox(
              height: 78,
              child: Center(
                child: Text(
                  '旧版未记录分项得分',
                  style: TextStyle(color: muted, fontSize: 13),
                ),
              ),
            ),
          const Divider(height: 6, color: line),
          _line('本局总分', r.scores, emphasis: true),
        ],
      ),
    );
  }
}

class _Order extends StatelessWidget {
  const _Order(this.r);
  final _Round r;
  @override
  Widget build(BuildContext context) => Container(
    decoration: panel(color: deep),
    padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 10),
    child: Column(
      children: [
        SizedBox(
          height: 26,
          child: Row(
            children: [
              const Icon(Icons.flag_rounded, size: 17, color: gold),
              const SizedBox(width: 5),
              label('出完牌顺序', bold: true, size: 15),
            ],
          ),
        ),
        const Divider(height: 6, color: line),
        for (final (i, id) in r.players.indexed)
          Builder(
            builder: (_) {
              final seat = r.seats.indexOf(id);
              final finished = i < r.order.length;
              final hasLeftover =
                  r.surrendered == null &&
                  r.parts != null &&
                  r.parts!.every((p) => p.length >= 4);
              final leftPts = !finished && hasLeftover
                  ? r.credits
                        .where(
                          (e) => e['kind'] == 'leftover' && e['seat'] == seat,
                        )
                        .fold<int>(0, (a, e) => a + (e['points'] as int))
                  : null;
              return SizedBox(
                height: 27.5,
                child: Row(
                  children: [
                    SizedBox(
                      width: 24,
                      child: label(
                        finished ? '${i + 1}' : '–',
                        color: i == 0 ? gold : muted,
                        bold: true,
                      ),
                    ),
                    label(_teams[seat % 2], color: _tints[seat % 2], size: 13),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: label(id, size: 14, bold: true),
                      ),
                    ),
                    const SizedBox(width: 5),
                    label(
                      finished
                          ? (i == 0 ? '最先出完' : '已出完')
                          : leftPts == null
                          ? '未出完'
                          : leftPts > 0
                          ? '余牌 +$leftPts'
                          : '余牌 0',
                      color: i == 0 || (leftPts ?? 0) > 0 ? gold : muted,
                      size: 12,
                      bold: (leftPts ?? 0) > 0,
                    ),
                  ],
                ),
              );
            },
          ),
      ],
    ),
  );
}
