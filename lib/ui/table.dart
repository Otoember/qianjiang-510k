import 'dart:async';

import 'turn_glow.dart';

import '../edition.dart';
import 'move_history.dart';
import 'surrender.dart';

import '../audio/game_audio.dart';

import '../local/session.dart';
import '../players/turn_clock.dart';
import '../qianjiang_510k.dart';
import 'cards.dart';
import 'bomb_effect.dart';
import 'console.dart';
import 'info.dart';
import 'kit.dart';
import 'lan.dart';
import 'result.dart';
import 'play_banner.dart';
import 'table_score.dart';

Future<void> quitTable(BuildContext c, LocalSession s) =>
    s.online ? leaveNetwork(c, s) : leaveLocal(c, s);

class TablePause extends StatelessWidget {
  const TablePause(this.s, {super.key});
  final LocalSession s;

  @override
  Widget build(BuildContext c) {
    final v = s.view;
    final seconds = (s.remainingMs + 999) ~/ 1000;
    return BlockSemantics(
      child: ColoredBox(
        color: const Color(0xb403191c),
        child: SafeArea(
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 26,
                  vertical: 22,
                ),
                decoration: panel(radius: 20, border: gold, color: deep),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.pause_circle_outline,
                      color: gold,
                      size: 42,
                    ),
                    const SizedBox(height: 6),
                    label(
                      s.canPause ? '对局已暂停' : '房主已暂停对局',
                      size: 27,
                      brush: true,
                      color: gold,
                    ),
                    const SizedBox(height: 8),
                    label(
                      '第 ${v.game} 局 · 第 ${v.trick} 轮 · 剩余 $seconds 秒',
                      size: 15,
                      color: muted,
                    ),
                    const SizedBox(height: 20),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Command(
                          s.online ? (s.isHost ? '解散房间' : '退出房间') : '退出牌局',
                          () => quitTable(c, s),
                          width: 105,
                          tone: Tone.glass,
                        ),
                        const SizedBox(width: 12),
                        if (s.canPause)
                          Command(
                            '继续游戏',
                            () => s.setPaused(false),
                            icon: Icons.play_arrow_rounded,
                            width: 142,
                            tone: Tone.amber,
                          )
                        else
                          label('等待房主继续', size: 16, color: gold),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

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
  bool showTotals = false;
  bool manualReveal = false;
  RoundScore? recent;
  ScoreEntry? bonus;
  TablePlay? announced;
  // Listen to each public move, even when a fast lead and the preceding
  // finish arrive before Flutter builds the next frame. No hands are cached.
  final _finishes = <TablePlay>[];
  late int _seenFinishers;
  bool get holding => _finishes.isNotEmpty;
  GameView? beforeScore;

  @override
  void initState() {
    super.initState();
    previousView = s.view;
    _seenFinishers = previousView.finishOrder.length;
    s.addListener(_captureFinish);
  }

  void _captureFinish() {
    final last = s.lastPlay;
    if (last == null || (s.scene != Scene.table && s.scene != Scene.result)) {
      return;
    }
    final order = s.view.finishOrder;
    if (order.length > _seenFinishers && order.last == last.player) {
      _finishes.add(last);
      _seenFinishers = order.length;
    }
  }

  @override
  void dispose() {
    s.removeListener(_captureFinish);
    super.dispose();
  }

  void clearEffects() {
    finisher = null;
    recent = null;
    bonus = null;
    announced = null;
    beforeScore = null;
  }

  @override
  void didUpdateWidget(GameTable oldWidget) {
    super.didUpdateWidget(oldWidget);
    final v = s.view;
    final old = previousView;
    previousView = v;
    if (oldWidget.s != s || old.game != v.game) {
      if (oldWidget.s != s) {
        oldWidget.s.removeListener(_captureFinish);
        s.addListener(_captureFinish);
      }
      showTotals = false;
      manualReveal = false;
      _finishes.clear();
      _seenFinishers = v.finishOrder.length;
      clearEffects();
      return;
    }
    if (v.surrendered != null) {
      _finishes.clear();
      clearEffects();
      return;
    }
    final ending = old.gameOutcome == null && v.gameOutcome != null;
    final closed = ending || v.trick != old.trick;
    final paid = Team.values.any(
      (t) => v.scores[t]!.bombBonus > old.scores[t]!.bombBonus,
    );
    final play = v.table.lastOrNull;
    final newPlay =
        play != null &&
        play.cards.first.id != old.table.lastOrNull?.cards.first.id;
    if (paid ||
        (bonus != null &&
            (newPlay || v.finishOrder.length > old.finishOrder.length))) {
      clearEffects();
    }
    if (paid) {
      bonus = s.ledger.reversed
          .where((e) => e.source == ScoreSource.bomb && e.game == v.game)
          .firstOrNull;
      // A previous finisher's reward may arrive in the same frame as
      // the next lead. Never attach its burst to the next player's cards.
      if (play != null && bonus?.cardIds.firstOrNull != play.cards.first.id) {
        bonus = null;
      } else {
        beforeScore = old;
      }
    }
    // Several snapshots can arrive in one frame. Prefer the new lead over
    // replaying the previous trick's award on top of those cards.
    if (newPlay) {
      announced = bonus == null ? play : null;
    }
    if (closed && play == null) {
      announced = null;
      recent = RoundScore.closed(old, v, s.ledger);
      finisher =
          v.finishOrder.length > old.finishOrder.length && v.table.isEmpty
          ? v.finishOrder.last
          : null;
      beforeScore ??= old;
    } else if (v.table.isNotEmpty && recent != null) {
      // A human may lead early. Keep the small round reminder with the new play.
      finisher = null;
      beforeScore = null;
    }
  }

  Widget effect(
    Widget child,
    Object key,
    Duration duration,
    VoidCallback done,
  ) => Positioned.fill(
    key: ValueKey(key),
    child: IgnorePointer(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: duration,
        onEnd: () => setState(done),
        builder: (_, t, content) => Opacity(
          opacity: ((1 - t) * 8).clamp(0, 1),
          child: Transform.scale(
            scale:
                .91 + .09 * Curves.easeOutCubic.transform((t * 9).clamp(0, 1)),
            child: content,
          ),
        ),
        child: child,
      ),
    ),
  );

  @override
  Widget build(BuildContext c) {
    final option = s.surrenderOption;
    final active =
        desktopTable &&
        s.scene == Scene.table &&
        s.myMove &&
        !s.covered &&
        !s.autoPassing;
    final finished = finisher;
    final award = recent;
    final money = bonus;
    final result = s.scene == Scene.result;
    final v = s.view;
    final reveal =
        result &&
        finished == null &&
        !holding &&
        money == null &&
        award == null;
    if (reveal && (v.leftovers.isEmpty || showTotals)) {
      return Settlement(
        s,
        onViewLeftovers: v.leftovers.isEmpty
            ? null
            : () => setState(() {
                showTotals = false;
                manualReveal = true;
              }),
      );
    }
    void settle() => setState(() => showTotals = true);
    final index = v.seats.indexOf(v.player);
    String id(int offset) => v.seats[(index + offset) % 4];
    final held = _finishes.firstOrNull;
    final previous =
        !holding &&
        v.freeLead &&
        s.covered &&
        s.lastPlay != null &&
        !v.finishOrder.contains(s.lastPlay!.player);
    final last = held ?? (previous ? s.lastPlay : v.table.lastOrNull);
    final showAward =
        award != null && v.table.isEmpty && !holding && money == null;
    final highlight =
        held?.player ?? finished ?? (showAward ? award.player : last?.player);
    Widget sideSeat(String player) {
      final hand = result ? v.leftovers[player] : null;
      final seat = _Seat(s, v, player, highlight == player, wide: hand != null);
      if (hand == null) return seat;
      return SizedBox(
        width: 176,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            seat,
            const SizedBox(height: 5),
            _RevealedCards(
              player,
              hand,
              side: true,
              highlightPoints: v.rules.countLeftovers,
            ),
          ],
        ),
      );
    }

    final flash = held ?? announced;
    // The final hand gets its burst with the cards. Its later payout
    // only announces points, never the same combination a second time.
    final burst = holding || finished != null
        ? flash?.play.bomb
        : money?.bomb ?? flash?.play.bomb;
    final bannerAtBottom = last?.player == id(2);
    Widget ribbon(Widget child) => Align(
      alignment: bannerAtBottom ? Alignment.bottomCenter : Alignment.topCenter,
      child: SizedBox(height: 50, child: child),
    );
    return Column(
      children: [
        SizedBox(
          height: 60,
          child: Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: SizedBox(
                    width: 303,
                    child: Row(
                      children: [
                        Expanded(
                          child: IgnorePointer(
                            ignoring: beforeScore != null,
                            child: TableScoreboard(
                              beforeScore ?? v,
                              showAward ? award : null,
                              () => bill(c, s),
                            ),
                          ),
                        ),
                        const SizedBox(width: 7),
                        PotScore(v.pendingScore),
                      ],
                    ),
                  ),
                ),
              ),
              _Seat(s, v, id(2), highlight == id(2), wide: true),
              Expanded(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Flexible(
                      child: Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: desktopTable
                              ? 3
                              : s.canPause
                              ? 5
                              : 12,
                          vertical: 6,
                        ),
                        decoration: panel(
                          radius: 12,
                          color: active ? const Color(0xff44341c) : deep,
                          border: active ? gold : line,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (result)
                              label(
                                reveal
                                    ? '本局结束'
                                    : holding
                                    ? '最后一手'
                                    : money != null
                                    ? '喜钱到账'
                                    : '本轮结算',
                                color: gold,
                                bold: true,
                                size: 18,
                              )
                            else
                              _TurnTime(s),
                            if (!result)
                              label(
                                '第 ${v.game} 局 · ${v.trick} 轮',
                                color: muted,
                                size: 14,
                              ),
                          ],
                        ),
                      ),
                    ),
                    if (desktopTable) ...[
                      const SizedBox(width: 4),
                      Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Command(
                            '出牌记录',
                            () => reviewMoves(c, s),
                            width: 76,
                            height: option == null ? 36 : 27,
                            size: 14,
                          ),
                          if (option != null) ...[
                            const SizedBox(height: 4),
                            SurrenderButton(s, option),
                          ],
                        ],
                      ),
                    ],
                    const SizedBox(width: 5),
                    Flex(
                      direction: desktopTable ? Axis.vertical : Axis.horizontal,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (s.canPause) ...[
                          RoundKey(
                            Icons.pause_rounded,
                            '暂停游戏',
                            () => s.setPaused(true),
                            diameter: desktopTable ? 28 : 40,
                          ),
                          SizedBox(
                            width: desktopTable ? 0 : 7,
                            height: desktopTable ? 3 : 0,
                          ),
                        ],
                        RoundKey(
                          Icons.tune,
                          '查看规则',
                          () => console(c, s),
                          diameter: desktopTable && s.canPause ? 28 : 36,
                        ),
                      ],
                    ),
                    const SizedBox(width: 5),
                    Command(
                      '回大厅',
                      () => quitTable(c, s),
                      width: desktopTable ? 58 : 67,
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
        if (result && v.leftovers.containsKey(id(2)))
          _RevealedCards(
            id(2),
            v.leftovers[id(2)]!,
            highlightPoints: v.rules.countLeftovers,
          ),
        Expanded(
          child: Row(
            children: [
              sideSeat(id(1)),
              const SizedBox(width: 7),
              Expanded(
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    if (burst != null)
                      Positioned.fill(
                        key: ValueKey((
                          'burst',
                          v.game,
                          flash?.cards.first.id ?? money?.cardIds.firstOrNull,
                        )),
                        child: BombEffect(burst),
                      ),
                    // Keep the card entrance mounted when siblings (burst,
                    // reward, banner) appear or expire on either side.
                    if (reveal)
                      manualReveal
                          ? Command(
                              '查看结算',
                              settle,
                              tone: Tone.amber,
                              width: 144,
                              height: 43,
                            )
                          : TweenAnimationBuilder<double>(
                              duration: const Duration(milliseconds: 2500),
                              tween: Tween(begin: 1, end: 0),
                              onEnd: settle,
                              builder: (_, value, child) => SizedBox(
                                width: 144,
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    child!,
                                    const SizedBox(height: 9),
                                    LinearProgressIndicator(
                                      value: value,
                                      minHeight: 3,
                                      color: gold,
                                      backgroundColor: deep,
                                    ),
                                  ],
                                ),
                              ),
                              child: Command(
                                '查看结算',
                                settle,
                                tone: Tone.amber,
                                width: 144,
                                height: 43,
                              ),
                            ),
                    if (!reveal &&
                        !holding &&
                        !showAward &&
                        (money == null || v.table.isNotEmpty))
                      Positioned.fill(
                        key: const ValueKey('trick-cards'),
                        child: _Trick(v, last, previous: previous),
                      ),
                    if (held != null)
                      effect(
                        _Trick(v, held),
                        ('last', v.game, held.cards.first.id),
                        lastPlayDuration,
                        () {
                          _finishes.removeAt(0);
                        },
                      )
                    else if (money != null) ...[
                      effect(
                        v.table.isEmpty
                            ? BonusNotice(
                                money,
                                compact: false,
                                pointsOnly: finished != null,
                              )
                            : ribbon(BonusNotice(money, compact: true)),
                        ('bonus', money),
                        bonusNoticeDuration,
                        () {
                          bonus = null;
                          if (recent == null) beforeScore = null;
                        },
                      ),
                    ] else ...[
                      if (award != null)
                        effect(
                          !showAward
                              ? const SizedBox.shrink()
                              : finished == null
                              ? RoundNotice(award)
                              : _FinishNotice(s, v, finished, award),
                          ('award', v.game, award.trick),
                          scoreNoticeDuration,
                          () {
                            recent = null;
                            finisher = null;
                            beforeScore = null;
                          },
                        ),
                    ],
                    if (flash != null &&
                        (holding || money == null && !showAward && !previous))
                      effect(
                        ribbon(PlayBanner(flash.play)),
                        ('played', v.game, flash.cards.first.id),
                        switch (flash.play.pattern) {
                          Pattern.single => const Duration(milliseconds: 600),
                          Pattern.pair ||
                          Pattern.triple => const Duration(milliseconds: 850),
                          Pattern.bomb
                              when burst == Bomb.eight ||
                                  burst == Bomb.fourJokers =>
                            lastPlayDuration,
                          _ => playNoticeDuration,
                        },
                        () {
                          if (flash == announced) announced = null;
                        },
                      ),
                    if (award != null &&
                        !showAward &&
                        !holding &&
                        money == null &&
                        v.table.isNotEmpty)
                      Positioned(
                        left: 0,
                        bottom: 4,
                        child: label(
                          '上轮 ${award.team.label} ${award.amount}',
                          size: 15,
                          bold: true,
                          color: award.color,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 7),
              sideSeat(id(3)),
            ],
          ),
        ),
        if (result && v.leftovers.containsKey(v.player))
          _RevealedCards(
            v.player,
            v.leftovers[v.player]!,
            highlightPoints: v.rules.countLeftovers,
          ),
        SizedBox(
          height: result ? 62 : 172,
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

/// A seat keeps its own cards throughout the last play and settlement.
class _RevealedCards extends StatelessWidget {
  const _RevealedCards(
    this.player,
    this.hand, {
    this.side = false,
    this.highlightPoints = false,
  });
  final String player;
  final List<PlayingCard> hand;
  final bool side, highlightPoints;

  @override
  Widget build(BuildContext context) {
    final cards = hand.toList()
      ..sort((a, b) {
        final rank = b.rank.index.compareTo(a.rank.index);
        if (rank != 0) return rank;
        return (b.suit?.index ?? 0).compareTo(a.suit?.index ?? 0);
      });
    final dense = side && cards.length > 18;
    final width = switch (cards.length) {
      > 18 when side => 17.5,
      > 12 when side => 22.0,
      > 22 => 23.0,
      _ => 28.0,
    };
    return Wrap(
      key: ValueKey('leftovers-$player'),
      alignment: WrapAlignment.center,
      spacing: 2,
      runSpacing: 3,
      children: [
        for (final card in cards)
          Semantics(
            label: cardName(card),
            child: SizedBox(
              width: width,
              height: dense ? 36 : 46,
              child: Face(
                card,
                selected: highlightPoints && card.points > 0,
                full: false,
                corner: width - 2,
              ),
            ),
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
      if (s.myMove &&
          !s.covered &&
          !s.autoPassing &&
          s.remainingMs > 0 &&
          s.remainingMs <= 3000) {
        GameAudio.current?.effect(Cue.tick);
      }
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
  const _Trick(this.v, this.last, {this.previous = false});
  final GameView v;
  final TablePlay? last;
  final bool previous;
  @override
  Widget build(BuildContext context) {
    final play = last;
    if (play == null) {
      if (desktopTable && v.turn == v.player) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.style_rounded, color: gold, size: 42),
              const SizedBox(height: 5),
              RotatedBox(
                quarterTurns: 1,
                child: CustomPaint(
                  size: const Size(35, 29),
                  painter: const _Pointer(),
                ),
              ),
            ],
          ),
        );
      }
      return Center(
        child: label(
          v.turn == v.player ? '自由出牌' : '${v.turn} 先出',
          size: 29,
          brush: true,
          space: 2,
        ),
      );
    }
    final side = (v.seats.indexOf(play.player) - v.seats.indexOf(v.player)) % 4;
    final origin = const [
      Offset(0, 1),
      Offset(-1, 0),
      Offset(0, -1),
      Offset(1, 0),
    ][side];
    final cards = play.cards.toList()
      ..sort((a, b) => a.rank.index.compareTo(b.rank.index));
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth;
        final horizontal = side.isOdd;
        final area = width - (horizontal ? 110 : 20);
        final dx = origin.dx * 10;
        final cardY = side == 2 ? box.maxHeight - 68 - 51 : 51.0;
        return Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: [
            Positioned(
              top: cardY,
              left: (width - area) / 2 + dx,
              width: area,
              height: 68,
              child: previous
                  ? Spread(cards, height: 68, maxStep: 48)
                  : TweenAnimationBuilder<double>(
                      key: ValueKey((v.game, play.player, play.cards.first.id)),
                      tween: Tween(begin: 0, end: 1),
                      duration: const Duration(milliseconds: 300),
                      curve: Curves.easeOutCubic,
                      builder: (_, k, child) => Transform.translate(
                        offset:
                            Offset(origin.dx * width * .26, origin.dy * 48) *
                            (1 - k),
                        child: Transform.scale(
                          scale: .67 + .33 * k,
                          child: child,
                        ),
                      ),
                      child: Spread(cards, height: 68, maxStep: 48),
                    ),
            ),
            if (previous)
              Align(
                alignment: side == 2
                    ? Alignment.bottomCenter
                    : Alignment.topCenter,
                child: label('上轮', size: 19, bold: true, color: muted),
              ),
            Align(
              alignment: Alignment(origin.dx, horizontal ? 0.18 : origin.dy),
              child: Semantics(
                label: '出牌人：${play.player}',
                child: RotatedBox(
                  key: ValueKey('play-direction-$side'),
                  quarterTurns: const [1, 2, 3, 0][side],
                  child: CustomPaint(
                    size: Size(
                      horizontal
                          ? ((width - (48 * cards.length).clamp(0, area)) / 2 -
                                    dx.abs() -
                                    3)
                                .clamp(35.0, 90.0)
                          : 23,
                      horizontal ? 32 : 26,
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
    final tail = Rect.fromLTWH(0, h * .40, w * .8, h * .20);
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
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    label: '仅剩 $count 张',
    child: CallBadge(count == 1 ? HandCall.single : HandCall.pair),
  );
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
    final discarded = n == 0 && !v.finishOrder.contains(id);
    final left = v.leftovers[id]?.length;
    final edge = played
        ? gold
        : active
        ? mint
        : tint;
    final name = ai ? id.replaceFirst('AI·', '') : id;
    final avatar = Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.center,
      children: [
        if (active || played)
          Container(
            width: wide ? 55 : 64,
            height: wide ? 55 : 64,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: edge, width: 2.3),
              boxShadow: [
                BoxShadow(color: edge.withValues(alpha: .46), blurRadius: 13),
              ],
            ),
          ),
        Portrait(s.face(id), ai: ai, tint: tint, d: wide ? 46 : 55),
        if (v.passed.contains(id))
          Positioned(
            left: -9,
            top: -4,
            child: Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: deep,
                border: Border.all(color: muted),
              ),
              child: label('过', size: 15, bold: true),
            ),
          ),
      ],
    );
    final title = label(
      '$name · ${team.label}',
      size: 15,
      color: tint,
      bold: true,
    );
    final leftoverPts = discarded && v.rules.countLeftovers && left != null
        ? v.leftovers[id]!.fold<int>(0, (a, c) => a + c.points)
        : null;
    final count = n == 1 || n == 2
        ? _Warning(n)
        : FittedBox(
            fit: BoxFit.scaleDown,
            child: label(
              discarded
                  ? (left == null
                        ? '未走完'
                        : leftoverPts == null
                        ? '余牌 $left 张'
                        : '余牌 $left 张 · ${leftoverPts > 0 ? '+$leftoverPts' : '0'} 分')
                  : n == 0
                  ? '第 ${v.finishOrder.indexOf(id) + 1} 名'
                  : '$n 张',
              size: leftoverPts == null ? 18 : 15,
              color: (!discarded && n == 0) || (leftoverPts ?? 0) > 0
                  ? gold
                  : paper,
              bold: true,
            ),
          );
    return Semantics(
      label: active ? '轮到 $id 出牌' : null,
      child: SizedBox(
        width: wide ? (desktopTable ? 165 : 193) : 99,
        height: wide ? 58 : 132,
        child: wide
            ? Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SizedBox(width: 56, child: avatar),
                  const SizedBox(width: 9),
                  Flexible(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        title,
                        const SizedBox(height: 3),
                        Flexible(child: count),
                      ],
                    ),
                  ),
                ],
              )
            : Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SizedBox(height: 66, child: Center(child: avatar)),
                  const SizedBox(height: 6),
                  title,
                  const SizedBox(height: 4),
                  count,
                ],
              ),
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
      height: 100,
      decoration: panel(
        color: const Color(0xff09272b),
        border: gold,
        radius: 21,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 23, vertical: 10),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            children: [
              Portrait(s.face(v.player), d: 42),
              if (v.callFor(v.player) != null) ...[
                const SizedBox(width: 6),
                _Warning(v.remaining[v.player]!),
              ],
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
    final removed = pick.remove(id);
    if (!removed) pick.add(id);
    GameAudio.current?.effect(removed ? Cue.drop : Cue.pick);
  });

  void pass() {
    if (pick.isNotEmpty && !confirmingPass) {
      setState(() => confirmingPass = true);
      return;
    }
    if (widget.s.myMove && !widget.s.view.freeLead) widget.s.act(null);
  }

  void hint() {
    GameAudio.current?.effect(Cue.hint);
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
        play.allowed(v.rules) &&
        (v.freeLead || play.beats(v.table.last.play, v.rules));
    final description = !s.myMove || s.autoPassing || pick.isEmpty
        ? null
        : play == null
        ? '牌型无效'
        : !play.allowed(v.rules)
        ? '本场已禁用${playName(play)}'
        : valid
        ? playName(play)
        : '这手牌不够大';
    final team = Team.values[v.seats.indexOf(v.player) % 2];
    final split = large && cards.length > 14;
    final n = (cards.length / 2).ceil();
    return Column(
      children: [
        TurnGlow(
          avatar: true,
          active: desktopTable && s.myMove && !s.autoPassing,
          child: SizedBox(
            height: 48,
            child: Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Portrait(s.face(v.player), d: 40, tint: teamColor(team)),
                      const SizedBox(width: 7),
                      Flexible(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (cards.length == 1 || cards.length == 2)
                              Flexible(child: _Warning(cards.length))
                            else
                              label(
                                '${team.label} · ${cards.length} 张',
                                bold: true,
                                color: teamColor(team),
                                size: 17,
                              ),
                            if (description != null)
                              Flexible(
                                child: label(
                                  description,
                                  size: 16,
                                  bold: true,
                                  color: valid
                                      ? paper
                                      : const Color(0xffffaf89),
                                ),
                              )
                            else if (!desktopTable &&
                                s.myMove &&
                                !s.autoPassing &&
                                cards.length > 2)
                              label('轮到你', color: mint, bold: true, size: 15),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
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
                Expanded(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      if (s.counter != null) ...[
                        Command(
                          '记牌',
                          s.toggleCounter,
                          width: 55,
                          height: 35,
                          size: 15,
                          tone: s.showCounter ? Tone.amber : Tone.teal,
                        ),
                        const SizedBox(width: 5),
                      ],
                      RoundKey(
                        Icons.visibility_off_outlined,
                        '隐藏手牌',
                        () => s.cover(),
                        diameter: 36,
                      ),
                      const SizedBox(width: 8),
                      RoundKey(
                        large
                            ? Icons.view_stream_outlined
                            : Icons.view_agenda_outlined,
                        '切换单双排',
                        () => setState(() => large = !large),
                        diameter: 36,
                      ),
                    ],
                  ),
                ),
              ],
            ),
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
