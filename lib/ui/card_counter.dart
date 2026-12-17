import 'dart:async';
import 'dart:math' show min, max;

import 'package:flutter/services.dart'
    show OptionalMethodChannel, PlatformException;
import 'package:flutter/gestures.dart' show DragStartBehavior;

import '../local/session.dart';
import '../mods/card_counter.dart';
import '../qianjiang_510k.dart';
import 'cards.dart';
import 'kit.dart';

/// Prefer the Windows tool window. Older runners can still draw the overlay.
class FloatingCounter extends StatefulWidget {
  const FloatingCounter(this.session, {super.key});
  final LocalSession session;

  @override
  State<FloatingCounter> createState() => _FloatingCounterState();
}

class _FloatingCounterState extends State<FloatingCounter> {
  static const _width = 660.0;
  final _anchor = ValueNotifier<Offset?>(null);
  bool? _compact;

  static const _channel = OptionalMethodChannel('qianjiang/card-counter');
  bool _native = false;
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    unawaited(_connect());
  }

  Future<void> _connect() async {
    var ready = false;
    try {
      ready = await _channel.invokeMethod<bool>('prepare') == true;
    } on PlatformException {
      // Keep the in-game fallback available if window creation fails.
    }
    if (!mounted || !ready) return;
    setState(() => _native = true);
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'closed' && mounted && widget.session.showCounter) {
        widget.session.toggleCounter();
      }
    });
    widget.session.addListener(_sync);
    _sync();
  }

  void _sync() {
    final s = widget.session;
    if (!s.showCounter && !_visible) return;
    _visible = s.showCounter;
    unawaited(
      _channel.invokeMethod<void>(
        _visible ? 'show' : 'hide',
        _visible ? counterGrid(s.counter!, s.view) : null,
      ),
    );
  }

  @override
  void dispose() {
    if (_native) {
      widget.session.removeListener(_sync);
      _channel.setMethodCallHandler(null);
      if (_visible) unawaited(_channel.invokeMethod<void>('hide'));
    }
    _anchor.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    if (_native || !session.showCounter) {
      return const SizedBox.shrink();
    }
    final mod = session.counter!;
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxHeight > box.maxWidth || box.biggest.shortestSide <= 12) {
          return const SizedBox.shrink();
        }
        final tableScale = min(box.maxWidth / 710, box.maxHeight / 385);
        final compact = _compact ?? tableScale < 1.48;
        final height = 30.0 + 20 * (compact ? 1 : mod.rows.length);
        final panel = RepaintBoundary(
          child: SizedBox(
            width: _width,
            height: height,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: deep,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xdeb7cdaf)),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x75000d10),
                    blurRadius: 12,
                    offset: Offset(0, 4),
                  ),
                ],
              ),
              child: Row(
                children: [
                  const SizedBox(
                    width: 24,
                    child: Icon(
                      Icons.drag_indicator_rounded,
                      size: 19,
                      color: muted,
                    ),
                  ),
                  Expanded(
                    child: CardCounterPanel(
                      mod,
                      session.view,
                      compact: compact,
                    ),
                  ),
                  const VerticalDivider(
                    width: 6,
                    color: line,
                    indent: 6,
                    endIndent: 6,
                  ),
                  SizedBox(
                    width: 30,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        _tool(
                          '关闭记牌器',
                          Icons.close_rounded,
                          session.toggleCounter,
                        ),
                        if (mod.rows.length > 1)
                          _tool(
                            compact ? '展开全部统计' : '只看其余三家',
                            compact
                                ? Icons.unfold_more_rounded
                                : Icons.unfold_less_rounded,
                            () => setState(() => _compact = !compact),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        // Default to the gap just below the scoreboard. The counter has its own
        // scale and always fits, including after restoring a maximized window.
        final scale = min(
          min((box.maxWidth - 12) / _width, (box.maxHeight - 12) / height),
          (tableScale * .54).clamp(.81, 1.45).toDouble(),
        );
        final width = _width * scale, h = height * scale;
        final dx = max(0.0, box.maxWidth - width - 12);
        final dy = max(0.0, box.maxHeight - h - 12);
        final initialY =
            (box.maxHeight - 385 * tableScale) / 2 + 65 * tableScale;
        final initial = Offset(
          .5,
          dy == 0 ? 0 : ((initialY - 6) / dy).clamp(0, 1),
        );
        return ValueListenableBuilder<Offset?>(
          valueListenable: _anchor,
          child: FittedBox(child: panel),
          builder: (_, saved, content) {
            final position = saved ?? initial;
            return Stack(
              children: [
                Positioned(
                  left: 6 + position.dx * dx,
                  top: 6 + position.dy * dy,
                  width: width,
                  height: h,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.move,
                    child: GestureDetector(
                      key: const ValueKey('counter-window'),
                      behavior: HitTestBehavior.opaque,
                      dragStartBehavior: DragStartBehavior.down,
                      onPanUpdate: (event) {
                        final p = _anchor.value ?? initial;
                        _anchor.value = Offset(
                          dx == 0
                              ? p.dx
                              : (p.dx + event.delta.dx / dx).clamp(0, 1),
                          dy == 0
                              ? p.dy
                              : (p.dy + event.delta.dy / dy).clamp(0, 1),
                        );
                      },
                      child: content,
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _tool(String tip, IconData icon, VoidCallback onPressed) => IconButton(
    constraints: const BoxConstraints.tightFor(width: 26, height: 24),
    padding: EdgeInsets.zero,
    iconSize: 18,
    tooltip: tip,
    onPressed: onPressed,
    icon: Icon(icon, color: paper),
  );
}

class CardCounterPanel extends StatelessWidget {
  const CardCounterPanel(
    this.mod,
    this.view, {
    super.key,
    this.compact = false,
  });
  final bool compact;
  final CardCounterMod mod;
  final GameView view;

  @override
  Widget build(BuildContext context) {
    final counts = mod.count(view);
    final order = mod.descending ? Rank.values.reversed : Rank.values;
    return counts == null
        ? Center(child: label('本局出牌记录不完整，暂时无法统计', color: gold))
        : Row(
            children: [
              SizedBox(
                width: 68,
                child: _column('点数', _rowName, summary: true),
              ),
              for (final rank in order) Expanded(child: _rank(counts, rank)),
              const VerticalDivider(
                width: 8,
                color: line,
                indent: 3,
                endIndent: 3,
              ),
              SizedBox(
                width: 43,
                child: _column('张数', (row) => '${counts.total(row)}'),
              ),
              SizedBox(
                width: 48,
                child: Tooltip(
                  message: '各行分牌的面值之和',
                  child: _column(
                    '牌分',
                    (row) => '${counts.points(row)}',
                    tint: gold,
                  ),
                ),
              ),
            ],
          );
  }

  Widget _rank(CardCounts counts, Rank rank) {
    final name = _rankName(rank);
    final point = _highlight(mod, rank);
    final tint = rank == Rank.bigJoker
        ? const Color(0xffff9c86)
        : point
        ? gold
        : paper;
    return Tooltip(
      message: _detail(counts, rank),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 1),
        decoration: BoxDecoration(
          color: point ? const Color(0x24f3b858) : const Color(0x0cffffff),
          borderRadius: BorderRadius.circular(6),
        ),
        child: _column(
          name,
          (row) => '${counts.cards(row, rank).length}',
          tint: tint,
        ),
      ),
    );
  }

  Widget _column(
    String title,
    String Function(CountRow) read, {
    Color tint = paper,
    bool summary = false,
  }) {
    Widget cell(String text, double size, Color color, {bool bold = false}) =>
        SizedBox(
          height: 20,
          child: Center(
            child: label(text, size: size, color: color, bold: bold),
          ),
        );
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        cell(title, title.endsWith('王') ? 12 : 15, tint, bold: true),
        const SizedBox(height: 2),
        for (final row in compact ? const [CountRow.outside] : mod.rows)
          Builder(
            builder: (_) {
              final text = read(row);
              final highlight = row == CountRow.outside;
              return cell(
                text,
                summary
                    ? 13
                    : highlight
                    ? 17
                    : 14,
                text == '0'
                    ? const Color(0xff6b8985)
                    : highlight
                    ? mint
                    : row == CountRow.hand
                    ? paper
                    : muted,
                bold: highlight,
              );
            },
          ),
      ],
    );
  }
}

String _rowName(CountRow row) => switch (row) {
  CountRow.outside => '其余三家',
  CountRow.hand => '手中',
  CountRow.played => '已出',
};

String _rankName(Rank rank) => switch (rank) {
  Rank.bigJoker => '大王',
  Rank.smallJoker => '小王',
  _ => ranks[rank.index],
};

bool _highlight(CardCounterMod mod, Rank rank) =>
    mod.highlightPoints &&
    Deck.cards.any((c) => c.rank == rank && c.points > 0);

String _detail(CardCounts counts, Rank rank) {
  final outside = counts.cards(CountRow.outside, rank);
  return [
    '其余三家 · ${_rankName(rank)} 共 ${outside.length} 张',
    for (final suit in Suit.values)
      if (outside.any((c) => c.suit == suit))
        '${suits[suit.index]} ×${outside.where((c) => c.suit == suit).length}',
  ].join('  ');
}

/// Send only display text and column styles to the native tool window.
List<List<String>> counterGrid(CardCounterMod mod, GameView view) {
  final counts = mod.count(view);
  if (counts == null) return [];
  final order = mod.descending ? Rank.values.reversed : Rank.values;
  return [
    ['heading', '点数', ...order.map(_rankName), '张数', '牌分'],
    [
      'tips',
      '',
      for (final rank in order) _detail(counts, rank),
      '',
      '各行分牌的面值之和',
    ],
    [
      'style',
      '',
      for (final rank in order)
        rank == Rank.bigJoker
            ? 'red'
            : _highlight(mod, rank)
            ? 'point'
            : '',
      '',
      '',
    ],
    for (final row in mod.rows)
      [
        row.name,
        _rowName(row),
        for (final rank in order) '${counts.cards(row, rank).length}',
        '${counts.total(row)}',
        '${counts.points(row)}',
      ],
  ];
}
