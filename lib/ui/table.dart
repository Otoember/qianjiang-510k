import 'dart:async';

import '../local/session.dart';
import '../players/turn_clock.dart';
import '../qianjiang_510k.dart';
import 'cards.dart';
import 'console.dart';
import 'info.dart';
import 'kit.dart';
import 'lan.dart';
import 'result.dart';
import 'table_score.dart';

Future<void> quitTable(BuildContext c, LocalSession s) =>
    s.online ? leaveNetwork(c, s) : leaveLocal(c, s);

class GameTable extends StatefulWidget {
  const GameTable(this.s, {super.key});
  final LocalSession s;
  @override
  State<GameTable> createState() => _GameTableState();
}

class _GameTableState extends State<GameTable> {
  LocalSession get s => widget.s;
  late GameView previousView;
  String? finisher;
  RoundScore? recent;

  @override
  void initState() {
    super.initState();
    previousView = s.view;
  }

  @override
  void didUpdateWidget(GameTable oldWidget) {
    super.didUpdateWidget(oldWidget);
    final v = s.view;
    if (oldWidget.s != s || previousView.game != v.game) {
      recent = null;
      finisher = null;
    } else if (v.trick != previousView.trick ||
        (previousView.gameOutcome == null && v.gameOutcome != null)) {
      recent = RoundScore.closed(previousView, v, s.ledger);
      finisher =
          v.finishOrder.length > previousView.finishOrder.length &&
              v.table.isEmpty
          ? v.finishOrder.last
          : null;
    } else if (v.table.isNotEmpty) {
      finisher = null;
    }
    previousView = v;
  }

  @override
  Widget build(BuildContext c) {
    final finished = finisher;
    final award = recent;
    final result = s.scene == Scene.result;
    if (result && finished == null) return Settlement(s);
    final v = s.view;
    final index = v.seats.indexOf(v.player);
    String id(int offset) => v.seats[(index + offset) % 4];
    final previous = v.freeLead && s.covered && s.lastPlay != null;
    final last = previous ? s.lastPlay : v.table.lastOrNull;
    final showAward = award != null && v.table.isEmpty;
    final highlight = finished ?? (showAward ? award.player : last?.player);
    return Column(
      children: [
        SizedBox(
          height: 60,
          child: Row(
            children: [
              Expanded(child: TableScoreboard(v, award, () => bill(c, s))),
              _Seat(s, v, id(2), highlight == id(2), wide: true),
              Expanded(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: panel(radius: 12, color: deep),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (result)
                              label('本局结束', color: gold, bold: true, size: 18)
                            else
                              _TurnTime(s),
                            label(
                              '第 ${v.game} 局 · ${v.trick} 轮 · ${s.direction}',
                              size: 12,
                              color: muted,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 9),
                    RoundKey(
                      Icons.tune,
                      '查看规则',
                      () => console(c, s),
                      diameter: 36,
                    ),
                    const SizedBox(width: 7),
                    Command(
                      '回大厅',
                      () => quitTable(c, s),
                      width: 67,
                      height: 36,
                      size: 15,
                      tone: Tone.glass,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: Row(
            children: [
              _Seat(s, v, id(1), highlight == id(1)),
              const SizedBox(width: 7),
              Expanded(
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    const CustomPaint(
                      size: Size.square(138),
                      painter: Medallion(),
                    ),
                    if (!showAward)
                      Positioned.fill(
                        child: _Trick(s, v, last, previous, award),
                      ),
                    if (award != null)
                      Positioned.fill(
                        key: ValueKey((v.game, award.trick)),
                        child: IgnorePointer(
                          child: TweenAnimationBuilder<double>(
                            tween: Tween(begin: 0, end: 1),
                            duration: scoreNoticeDuration,
                            onEnd: () {
                              if (recent == award) {
                                setState(() {
                                  recent = null;
                                  finisher = null;
                                });
                              }
                            },
                            builder: (_, t, child) => Opacity(
                              opacity: ((1 - t) * 8).clamp(0, 1),
                              child: Transform.scale(
                                scale:
                                    .91 +
                                    .09 *
                                        Curves.easeOutCubic.transform(
                                          (t * 9).clamp(0, 1),
                                        ),
                                child: child,
                              ),
                            ),
                            child: !showAward
                                ? const SizedBox.shrink()
                                : finished == null
                                ? RoundNotice(award)
                                : _FinishNotice(s, v, finished, award),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 7),
              _Seat(s, v, id(3), highlight == id(3)),
            ],
          ),
        ),
        SizedBox(
          height: 172,
          child: result
              ? Center(
                  child: _Seat(
                    s,
                    v,
                    v.player,
                    finished == v.player,
                    wide: true,
                  ),
                )
              : s.botTurn && !s.solo
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      label(s.notice, size: 15, color: mint),
                      const SizedBox(height: 10),
                      label(
                        '${v.turn} 正在出牌…',
                        size: 22,
                        color: gold,
                        bold: true,
                      ),
                    ],
                  ),
                )
              : s.covered
              ? _Handoff(s, v)
              : _Hand(s, v, key: ValueKey((s, v.game, v.player))),
        ),
      ],
    );
  }
}

class _FinishNotice extends StatelessWidget {
  const _FinishNotice(this.s, this.v, this.id, this.award);
  final RoundScore award;
  final LocalSession s;
  final GameView v;
  final String id;

  @override
  Widget build(BuildContext context) {
    final side = (v.seats.indexOf(id) - v.seats.indexOf(v.player)) % 4;
    return Stack(
      alignment: Alignment.center,
      children: [
        Container(
          width: 310,
          margin: const EdgeInsets.symmetric(horizontal: 50),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: panel(radius: 18, color: deep, border: gold),
          child: Row(
            children: [
              Portrait(s.face(id), d: 46),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    label('$id 已走完', color: gold, size: 22, bold: true),
                    label(
                      '第 ${v.finishOrder.length} 名  ·  ${award.team.label} 抓分 ${award.amount}',
                      size: 16,
                      color: award.color,
                      bold: true,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Align(
          alignment: const [
            Alignment.bottomCenter,
            Alignment.centerLeft,
            Alignment.topCenter,
            Alignment.centerRight,
          ][side],
          child: RotatedBox(
            key: ValueKey('finish-direction-$side'),
            quarterTurns: const [1, 2, 3, 0][side],
            child: const CustomPaint(size: Size(42, 32), painter: _Pointer()),
          ),
        ),
      ],
    );
  }
}

class _TurnTime extends StatefulWidget {
  const _TurnTime(this.session, {this.passPrompt = false});
  final bool passPrompt;
  final LocalSession session;
  @override
  State<_TurnTime> createState() => _TurnTimeState();
}

class _TurnTimeState extends State<_TurnTime> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _scheduleTick();
  }

  @override
  void didUpdateWidget(_TurnTime oldWidget) {
    super.didUpdateWidget(oldWidget);
    _scheduleTick();
  }

  void _scheduleTick() {
    _tick?.cancel();
    final s = widget.session;
    final ms = s.remainingMs;
    if (s.paused || s.awaitingReveal || ms == 0) return;
    _tick = Timer(Duration(milliseconds: (ms - 1) % 1000 + 1), () {
      setState(_scheduleTick);
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.session;
    final seconds = (s.remainingMs + 999) ~/ 1000;
    if (widget.passPrompt) {
      return Semantics(
        liveRegion: true,
        child: Container(
          height: 39,
          alignment: Alignment.center,
          decoration: panel(
            color: const Color(0xff45321c),
            border: gold,
            radius: 12,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.timer_outlined, size: 18, color: gold),
              const SizedBox(width: 6),
              label(
                '无牌可接 · $seconds 秒后自动过牌',
                size: 16,
                bold: true,
                color: gold,
              ),
            ],
          ),
        ),
      );
    }
    final waiting = s.paused || s.awaitingReveal;
    final tint = waiting
        ? muted
        : seconds <= 5
        ? const Color(0xffff8874)
        : gold;
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            waiting ? Icons.pause_circle_outline : Icons.timer_outlined,
            color: tint,
            size: 19,
          ),
          const SizedBox(width: 5),
          label('$seconds 秒', bold: true, size: 20, color: tint),
        ],
      ),
    );
  }
}

class _Trick extends StatelessWidget {
  const _Trick(this.s, this.v, this.last, this.previous, this.recent);
  final RoundScore? recent;
  final LocalSession s;
  final GameView v;
  final TablePlay? last;
  final bool previous;

  @override
  Widget build(BuildContext context) {
    final play = last;
    final score = PotScore(v.pendingScore, recent: recent);
    if (play == null) {
      return Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          score,
          const SizedBox(height: 7),
          label(
            v.turn == v.player ? '自由出牌' : '${v.turn} 先出',
            size: 25,
            brush: true,
            color: paper,
            space: 2,
          ),
          if (!s.covered)
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: label(s.notice, color: s.winFlash ? gold : mint, size: 13),
            ),
        ],
      );
    }
    final side = (v.seats.indexOf(play.player) - v.seats.indexOf(v.player)) % 4;
    final origin = const [
      Offset(0, 1),
      Offset(-1, 0),
      Offset(0, -1),
      Offset(1, 0),
    ][side];
    final bot = s.computers.contains(play.player);
    final who = side == 0
        ? '我'
        : bot
        ? play.player.replaceFirst('AI·', '')
        : play.player;
    final cards = play.cards.toList()
      ..sort((a, b) => a.rank.index.compareTo(b.rank.index));
    final call = v.callFor(play.player);
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth;
        final horizontal = side.isOdd;
        final area = width - (horizontal ? 133 : 15);
        final dx = origin.dx * 19;
        final cardY = (box.maxHeight - 68) / 2;
        final mark = Container(
          constraints: BoxConstraints(maxWidth: width * .63),
          padding: const EdgeInsets.fromLTRB(3, 2, 12, 2),
          decoration: panel(
            radius: 20,
            color: const Color(0xf83e321d),
            border: gold,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Portrait(s.face(play.player), d: 26),
              const SizedBox(width: 7),
              Flexible(
                child: label(
                  "${previous ? '上轮 · ' : ''}${bot ? 'AI · ' : ''}$who  ·  ${playName(play.play)}",
                  size: 15,
                  color: gold,
                  bold: true,
                ),
              ),
            ],
          ),
        );
        return Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: [
            Positioned(
              top: cardY,
              left: (width - area) / 2 + dx,
              width: area,
              height: 68,
              child: TweenAnimationBuilder<double>(
                key: ValueKey((
                  v.game,
                  v.trick,
                  play.player,
                  play.cards.first.id,
                )),
                tween: Tween(begin: 0, end: 1),
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeOutCubic,
                builder: (_, k, child) => Transform.translate(
                  offset:
                      Offset(origin.dx * width * .26, origin.dy * 48) * (1 - k),
                  child: Transform.scale(scale: .67 + .33 * k, child: child),
                ),
                child: Spread(cards, height: 68, maxStep: 48),
              ),
            ),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  score,
                  if (side != 2) Flexible(child: mark),
                  if (side == 2 && call != null)
                    Flexible(child: _Warning(v.remaining[play.player]!)),
                ],
              ),
            ),
            if (side == 2) Positioned(bottom: 1, child: mark),
            if (side != 2 && side != 0)
              Positioned(
                bottom: 3,
                left: 0,
                right: 0,
                child: Center(
                  child: call != null
                      ? _Warning(v.remaining[play.player]!)
                      : label(
                          s.winFlash || v.passed.isNotEmpty
                              ? s.notice
                              : v.turn == v.player
                              ? '轮到你了'
                              : '等待 ${v.turn} 出牌',
                          color: s.winFlash ? gold : mint,
                          size: 14,
                          bold: true,
                        ),
                ),
              ),
            if (side == 0 && call != null)
              Positioned(
                left: 6,
                bottom: 4,
                child: _Warning(v.remaining[play.player]!),
              ),
            Align(
              alignment: Alignment(origin.dx, origin.dy),
              child: Semantics(
                label: '出牌人：${play.player}',
                child: RotatedBox(
                  key: ValueKey('play-direction-$side'),
                  quarterTurns: const [1, 2, 3, 0][side],
                  child: CustomPaint(
                    size: Size(
                      horizontal
                          ? (width - (48 * cards.length).clamp(0, area)) / 2 -
                                dx.abs() -
                                3
                          : 33,
                      horizontal ? 34 : 32,
                    ),
                    painter: const _Pointer(),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Two gold chevrons point outwards at the seat that owns the center cards.
class _Pointer extends CustomPainter {
  const _Pointer();
  @override
  void paint(Canvas c, Size size) {
    final w = size.width, h = size.height;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final tail = Rect.fromLTWH(0, h * .39, w * .8, h * .22);
    c.drawRRect(
      RRect.fromRectAndRadius(tail, const Radius.circular(5)),
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0x00ffd678), Color(0xa8f7a23b)],
        ).createShader(tail),
    );
    for (final x in [w - 16, w - 3]) {
      final path = Path()
        ..moveTo(x - 11, 4)
        ..lineTo(x, h * .5)
        ..lineTo(x - 11, h - 4);
      c.drawPath(
        path,
        paint
          ..color = const Color(0x90001b20)
          ..strokeWidth = 7,
      );
      c.drawPath(
        path,
        paint
          ..color = (x == w - 3
              ? const Color(0xffffec9f)
              : const Color(0xffefae53))
          ..strokeWidth = 4,
      );
    }
  }

  @override
  bool shouldRepaint(_Pointer old) => false;
}

class _Warning extends StatelessWidget {
  const _Warning(this.count);
  final int count;
  @override
  Widget build(BuildContext context) {
    final single = count == 1;
    final bg = single ? const Color(0xffbd302a) : const Color(0xffffba4e);
    final fg = single ? Colors.white : const Color(0xff432208);
    return Semantics(
      liveRegion: true,
      child: TweenAnimationBuilder<double>(
        key: ValueKey(count),
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 950),
        builder: (_, v, child) => Transform.scale(
          scale: 1 + .12 * (1 - v) * ((v * 6).round().isEven ? 1 : 0),
          child: child,
        ),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xffffe3a5)),
            boxShadow: [
              BoxShadow(color: bg.withValues(alpha: .38), blurRadius: 8),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.warning_rounded, color: fg, size: 15),
              const SizedBox(width: 3),
              Flexible(
                child: label('仅剩 $count 张', size: 14, color: fg, bold: true),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Seat extends StatelessWidget {
  const _Seat(this.s, this.v, this.id, this.played, {this.wide = false});
  final LocalSession s;
  final GameView v;
  final String id;
  final bool wide, played;
  @override
  Widget build(BuildContext c) {
    final team = Team.values[v.seats.indexOf(id) % 2];
    final tint = team == Team.a ? mint : gold;
    final n = v.remaining[id]!;
    final active = id == v.turn;
    final ai = s.computers.contains(id);
    final warning = n == 1 || n == 2;
    final edge = played
        ? gold
        : active
        ? const Color(0xff74ffcc)
        : line;
    final discarded = n == 0 && !v.finishOrder.contains(id);
    final status = discarded
        ? '本局结束'
        : n == 0
        ? '第 ${v.finishOrder.indexOf(id) + 1} 名'
        : active
        ? '轮到出牌'
        : played
        ? '刚出牌'
        : v.passed.contains(id)
        ? '已过牌'
        : wide
        ? '队友'
        : '对手';
    final avatar = Portrait(s.face(id), ai: ai, tint: tint, d: wide ? 42 : 48);
    final title = label(
      "${ai ? id.replaceFirst('AI·', '') : id} · ${team.label}",
      color: tint,
      bold: true,
      size: 14,
    );
    final count = warning
        ? _Warning(n)
        : label(
            discarded
                ? '未走完'
                : n == 0
                ? '已走完'
                : '剩 $n 张',
            size: 15,
            color: paper,
            bold: true,
          );
    final hint = label(
      status,
      color: played
          ? gold
          : active
          ? mint
          : muted,
      size: 12,
      bold: active || played,
    );
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      width: wide ? 214 : 120,
      height: wide ? 58 : 134,
      padding: EdgeInsets.symmetric(
        horizontal: wide ? 7 : 5,
        vertical: wide ? 2 : 5,
      ),
      decoration: BoxDecoration(
        color: played
            ? const Color(0xff473a23)
            : active
            ? const Color(0xff125744)
            : const Color(0xe2082c2e),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: edge, width: played || active ? 2 : 1),
        boxShadow: played || active
            ? [BoxShadow(color: edge.withValues(alpha: .24), blurRadius: 14)]
            : [],
      ),
      child: wide
          ? Row(
              children: [
                avatar,
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      title,
                      const SizedBox(height: 2),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          Flexible(flex: 2, child: count),
                          const SizedBox(width: 3),
                          Flexible(child: hint),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            )
          : Column(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [avatar, const SizedBox(height: 2), title, count, hint],
            ),
    );
  }
}

class _Handoff extends StatelessWidget {
  const _Handoff(this.s, this.v);
  final LocalSession s;
  final GameView v;
  @override
  Widget build(BuildContext c) => Center(
    child: Container(
      width: 550,
      height: 146,
      decoration: panel(
        color: const Color(0xff09272b),
        border: gold,
        radius: 21,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 23, vertical: 10),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          TweenAnimationBuilder<double>(
            duration: const Duration(milliseconds: 340),
            tween: Tween(begin: s.winFlash ? 0.6 : 1, end: 1),
            builder: (c, n, w) => Transform.scale(scale: n, child: w),
            child: label(
              s.notice,
              size: s.winFlash ? 19 : 15,
              color: s.winFlash ? gold : mint,
              bold: s.winFlash,
            ),
          ),
          const Divider(height: 20, color: line),
          Row(
            children: [
              Portrait(s.face(v.player), d: 42),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    label(
                      s.online || s.solo
                          ? '欢迎回来  ${v.player}'
                          : '请交给  ${v.player}',
                      size: 21,
                      bold: true,
                    ),
                    const SizedBox(height: 4),
                    label(
                      s.awaitingReveal ? '查看手牌后开始计时' : '轮到你时再看牌',
                      size: 13,
                      color: muted,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Command(
                '查看手牌',
                () => s.cover(false),
                tone: Tone.flame,
                width: 144,
                height: 48,
                icon: Icons.visibility_outlined,
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

class _Hand extends StatefulWidget {
  const _Hand(this.s, this.v, {super.key});
  final LocalSession s;
  final GameView v;
  @override
  State<_Hand> createState() => _HandState();
}

class _HandState extends State<_Hand> {
  final pick = <int>{};
  late bool large = widget.s.largeCards;
  int hintIndex = 0;
  bool confirmingPass = false;

  @override
  void didUpdateWidget(_Hand oldWidget) {
    super.didUpdateWidget(oldWidget);
    final before = oldWidget.v, now = widget.v;
    // Only our own completed move ends a selection. Other turns can change
    // what beats the table, but never which physical cards we picked.
    if (before.ownHand.length != now.ownHand.length ||
        (before.turn == before.player && now.turn != now.player)) {
      pick.clear();
    }
    if (before.turn != now.turn || before.trick != now.trick) {
      hintIndex = 0;
      confirmingPass = false;
    }
    if (!widget.s.myMove) confirmingPass = false;
  }

  void toggle(int id) => setState(() {
    confirmingPass = false;
    if (!pick.remove(id)) pick.add(id);
  });

  void pass() {
    if (pick.isNotEmpty && !confirmingPass) {
      setState(() => confirmingPass = true);
      return;
    }
    if (widget.s.myMove && !widget.s.view.freeLead) widget.s.act(null);
  }

  void hint() {
    final hints = suggestions(widget.v);
    if (hints.isEmpty) {
      toast(context, '没有可压的牌，可以过牌');
      return;
    }
    setState(() {
      pick
        ..clear()
        ..addAll(hints[hintIndex++ % hints.length].map((c) => c.id));
    });
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.v, s = widget.s;
    final cards = v.ownHand.toList()
      ..sort((a, b) {
        final byRank = a.rank.index.compareTo(b.rank.index);
        if (byRank == 0) {
          return (a.suit?.index ?? 0).compareTo(b.suit?.index ?? 0);
        }
        return s.ascending ? byRank : -byRank;
      });
    final chosen = cards.where((c) => pick.contains(c.id)).toList();
    final play = Play.recognize(chosen);
    final valid =
        s.myMove &&
        play != null &&
        (v.freeLead || play.beats(v.table.last.play, v.rules));
    final description = !s.myMove
        ? '等待 ${v.turn} 出牌'
        : s.autoPassing
        ? '可直接过牌'
        : pick.isEmpty
        ? (v.freeLead ? '请选择出牌' : '跟牌或过牌')
        : play == null
        ? '牌型无效'
        : valid
        ? playName(play)
        : '这手牌不够大';
    final team = Team.values[v.seats.indexOf(v.player) % 2];
    final split = large && cards.length > 14;
    final n = (cards.length / 2).ceil();
    return Column(
      children: [
        SizedBox(
          height: 48,
          child: Row(
            children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  margin: const EdgeInsets.only(right: 6),
                  decoration: panel(
                    radius: 12,
                    color: deep,
                    border: v.table.lastOrNull?.player == v.player
                        ? gold
                        : s.myMove
                        ? mint
                        : line,
                  ),
                  child: Row(
                    children: [
                      Portrait(
                        s.face(v.player),
                        d: 36,
                        tint: team == Team.a ? mint : gold,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (cards.length == 1 || cards.length == 2)
                              Flexible(child: _Warning(cards.length))
                            else
                              label(
                                '${v.player} · ${team.label}  ${cards.length} 张',
                                bold: true,
                                color: team == Team.a ? mint : gold,
                                size: 14,
                              ),
                            label(
                              description,
                              size: 13,
                              color: pick.isNotEmpty && !valid
                                  ? const Color(0xffffaf89)
                                  : paper,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              RoundKey(
                Icons.visibility_off_outlined,
                '隐藏手牌',
                () => s.cover(),
                diameter: 36,
              ),
              const SizedBox(width: 6),
              RoundKey(
                large ? Icons.view_stream_outlined : Icons.view_agenda_outlined,
                '切换单双排',
                () => setState(() => large = !large),
                diameter: 36,
              ),
              const SizedBox(width: 12),
              if (s.autoPassing) ...[
                Command(
                  '过牌',
                  () => s.act(null),
                  tone: Tone.teal,
                  width: 74,
                  height: 39,
                ),
                const SizedBox(width: 15),
                SizedBox(width: 297, child: _TurnTime(s, passPrompt: true)),
              ] else if (confirmingPass) ...[
                SizedBox(
                  width: 125,
                  child: label(
                    '已选 ${pick.length} 张，仍要过牌？',
                    size: 15,
                    color: gold,
                  ),
                ),
                const SizedBox(width: 10),
                Command(
                  '确认过牌',
                  pass,
                  tone: Tone.caution,
                  width: 102,
                  height: 39,
                ),
                const SizedBox(width: 18),
                Command(
                  '继续选牌',
                  () => setState(() => confirmingPass = false),
                  tone: Tone.amber,
                  width: 112,
                  height: 41,
                ),
              ] else ...[
                Command(
                  '过牌',
                  !s.myMove || v.freeLead ? null : pass,
                  tone: Tone.glass,
                  width: 74,
                  height: 37,
                ),
                const SizedBox(width: 15),
                Command(
                  '清除',
                  pick.isEmpty ? null : () => setState(pick.clear),
                  tone: Tone.glass,
                  width: 67,
                  height: 37,
                  size: 15,
                ),
                const SizedBox(width: 8),
                Command(
                  '提示',
                  s.myMove ? hint : null,
                  icon: Icons.lightbulb_outline_rounded,
                  tone: Tone.teal,
                  width: 88,
                  height: 37,
                  size: 15,
                ),
                const SizedBox(width: 20),
                Command(
                  '出牌',
                  valid ? () => s.act(pick.toList()) : null,
                  tone: Tone.flame,
                  icon: Icons.send_rounded,
                  width: 114,
                  height: 43,
                  size: 18,
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: split
              ? Stack(
                  children: [
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      height: 78,
                      child: Spread(
                        cards.take(n).toList(),
                        height: 66,
                        selected: pick,
                        toggle: toggle,
                      ),
                    ),
                    Positioned(
                      top: 49,
                      left: 0,
                      right: 0,
                      height: 75,
                      child: Spread(
                        cards.skip(n).toList(),
                        height: 63,
                        selected: pick,
                        toggle: toggle,
                      ),
                    ),
                  ],
                )
              : Spread(
                  cards,
                  height: 103,
                  selected: pick,
                  toggle: toggle,
                  maxStep: 59,
                ),
        ),
      ],
    );
  }
}
