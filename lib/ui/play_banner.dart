import '../local/session.dart' show TeamLabel;
import '../qianjiang_510k.dart';
import 'cards.dart';
import 'kit.dart';

/// The center shows only the played combination and its reward.
class PlayBanner extends StatelessWidget {
  PlayBanner(Play play, {super.key})
    : kind = playName(play),
      pattern = play.pattern,
      bomb = play.bomb,
      entry = null;
  PlayBanner.reward(ScoreEntry reward, {super.key})
    : kind = reward.bomb == null ? '炸弹' : bombName(reward.bomb!),
      pattern = Pattern.bomb,
      bomb = reward.bomb,
      entry = reward;
  final String kind;
  final Pattern pattern;
  final Bomb? bomb;
  final ScoreEntry? entry;

  @override
  Widget build(BuildContext context) {
    final money = entry;
    final rare = bomb == Bomb.eight || bomb == Bomb.fourJokers;
    final heat =
        money != null || rare || bomb == Bomb.seven || bomb == Bomb.six;
    final accent = heat
        ? gold
        : bomb != null
        ? const Color(0xffffbe55)
        : mint;
    final text = Text(
      kind,
      style:
          type(
            switch (pattern) {
              Pattern.single => 21,
              Pattern.pair || Pattern.triple => 25,
              Pattern.bomb when rare => 36,
              _ => 30,
            },
            brush: true,
            color: rare ? const Color(0xfffff3bb) : paper,
            space: 2,
          ).copyWith(
            shadows: const [
              Shadow(
                color: Colors.black54,
                blurRadius: 3,
                offset: Offset(0, 2),
              ),
            ],
          ),
    );
    final light = pattern == Pattern.pair || pattern == Pattern.triple;
    return Semantics(
      liveRegion: true,
      child: Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: pattern == Pattern.single
              ? text
              : light
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final side in [-1, 1]) ...[
                      if (side == 1)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          child: text,
                        ),
                      Container(
                        height: 1.5,
                        width: 26,
                        color: mint.withValues(alpha: .55),
                      ),
                    ],
                  ],
                )
              : CustomPaint(
                  painter: _Streamers(accent, heat, rare),
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: rare ? 87 : 41,
                      vertical: 4,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        text,
                        if (money != null) ...[
                          const SizedBox(width: 12),
                          Text(
                            '喜钱 +${money.points} 分',
                            style:
                                type(
                                  rare ? 32 : 28,
                                  bold: true,
                                  color: const Color(0xffffe586),
                                ).copyWith(
                                  shadows: const [
                                    Shadow(
                                      color: Color(0xff6e2411),
                                      blurRadius: 3,
                                      offset: Offset(0, 2),
                                    ),
                                  ],
                                ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}

class CallBadge extends StatelessWidget {
  const CallBadge(this.call, {super.key});
  final HandCall call;
  @override
  Widget build(BuildContext context) {
    final single = call == HandCall.single;
    final foreground = single ? paper : const Color(0xff582b0c);
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: single
                ? const [Color(0xffef563c), Color(0xffad2219)]
                : const [Color(0xffffea92), Color(0xfff8a842)],
          ),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: const Color(0xffffe3a5)),
          boxShadow: [
            BoxShadow(
              color: (single ? Colors.red : gold).withValues(alpha: .32),
              blurRadius: 10,
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              single ? Icons.looks_one_rounded : Icons.looks_two_rounded,
              color: foreground,
              size: 18,
            ),
            const SizedBox(width: 3),
            Text(
              single ? '报单' : '报双',
              style: type(18, bold: true, color: foreground, space: 1),
            ),
          ],
        ),
      ),
    );
  }
}

class _Streamers extends CustomPainter {
  const _Streamers(this.accent, this.hot, this.rare);
  final Color accent;
  final bool hot, rare;

  void _wings(Canvas c, Size size) {
    final h = size.height;
    final enamel = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xfffff6cd), Color(0xffffbf43), Color(0xffd96616)],
      ).createShader(Offset.zero & size);
    for (final side in [-1, 1]) {
      c.save();
      if (side == 1) {
        c.translate(size.width, 0);
        c.scale(-1, 1);
      }
      for (var i = 0; i < 3; i++) {
        final y = h * (.04 + i * .29);
        final x = i * 14.0;
        final feather = Path()
          ..moveTo(x, y)
          ..quadraticBezierTo(42, y + 9, 67, y + 5)
          ..lineTo(80.0 - i * 5, y + 15)
          ..quadraticBezierTo(x + 14, y + 18, x, y)
          ..close();
        c.drawPath(
          feather,
          Paint()
            ..color = const Color(0xff7b270e)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
        c.drawPath(feather, enamel);
      }
      c.restore();
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final box = Offset.zero & size;
    final base = hot ? const Color(0xff962c16) : const Color(0xff062526);
    canvas.drawRect(
      box,
      Paint()
        ..shader = LinearGradient(
          colors: [
            base.withValues(alpha: 0),
            base,
            base,
            base.withValues(alpha: 0),
          ],
          stops: const [0, .2, .8, 1],
        ).createShader(box),
    );
    final edge = Paint()
      ..strokeWidth = 1.3
      ..shader = LinearGradient(
        colors: [
          accent.withValues(alpha: 0),
          accent,
          const Color(0xffffe8ad),
          accent,
          accent.withValues(alpha: 0),
        ],
      ).createShader(box);
    for (final y in [1.0, size.height - 1]) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), edge);
    }
    if (rare) {
      _wings(canvas, size);
      return;
    }
    for (final x in [26.0, size.width - 26]) {
      final y = size.height / 2;
      final glint = Path()
        ..moveTo(x, y - 10)
        ..lineTo(x + 2, y - 2)
        ..lineTo(x + 9, y)
        ..lineTo(x + 2, y + 2)
        ..lineTo(x, y + 10)
        ..lineTo(x - 2, y + 2)
        ..lineTo(x - 9, y)
        ..lineTo(x - 2, y - 2)
        ..close();
      canvas.drawPath(glint, Paint()..color = gold);
    }
  }

  @override
  bool shouldRepaint(_Streamers old) =>
      accent != old.accent || hot != old.hot || rare != old.rare;
}

class BonusNotice extends StatelessWidget {
  const BonusNotice(
    this.entry, {
    required this.compact,
    this.pointsOnly = false,
    super.key,
  });
  final bool pointsOnly;
  final ScoreEntry entry;
  final bool compact;
  @override
  Widget build(BuildContext context) {
    final banner = PlayBanner.reward(entry);
    if (compact) return banner;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          label(
            '${entry.player} · ${entry.team.label}',
            color: paper,
            size: 21,
            bold: true,
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 61,
            child: pointsOnly
                ? label(
                    '喜钱 +${entry.points} 分',
                    size: 36,
                    color: gold,
                    bold: true,
                  )
                : banner,
          ),
        ],
      ),
    );
  }
}
