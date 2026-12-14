import 'dart:math' as math;

import '../qianjiang_510k.dart';
import 'kit.dart';

/// A bounded, one-shot animation painted behind the cards. No timers or
/// game events are scheduled by the painter.
class BombEffect extends StatelessWidget {
  const BombEffect(this.bomb, {super.key});
  final Bomb bomb;

  @override
  Widget build(BuildContext context) {
    final tier = switch (bomb) {
      Bomb.eight || Bomb.fourJokers => 3,
      Bomb.seven => 2,
      Bomb.six => 1,
      _ => 0,
    };
    if (MediaQuery.disableAnimationsOf(context)) return const SizedBox.shrink();
    return IgnorePointer(
      child: RepaintBoundary(
        child: ClipRect(
          child: TweenAnimationBuilder<double>(
            duration: Duration(milliseconds: [650, 950, 1250, 1550][tier]),
            tween: Tween(begin: 0, end: 1),
            builder: (_, t, _) => CustomPaint(painter: _Burst(t, tier)),
          ),
        ),
      ),
    );
  }
}

class _Burst extends CustomPainter {
  const _Burst(this.t, this.tier);
  final double t;
  final int tier;
  @override
  void paint(Canvas c, Size size) {
    if (t >= 1 || size.isEmpty) return;
    final w = size.width, h = size.height;
    c.translate(w * .5, h * .51);
    final reach = w * (.25 + tier * .075);
    final opacity = math.min(1.0, (1 - t) * 2.7);
    final paint = Paint()..strokeCap = StrokeCap.round;
    final color = tier == 0 ? gold : const Color(0xffffa326);
    if (tier > 0) {
      c.save();
      c.scale(1, h * .49 / reach);
      c.drawRect(
        Rect.fromCircle(center: Offset.zero, radius: reach),
        Paint()
          ..shader = RadialGradient(
            colors: [
              const Color(0xffffca48).withValues(alpha: opacity * .76),
              const Color(0xffe6440a).withValues(alpha: opacity * .40),
              const Color(0x00f28913),
            ],
            stops: const [0, .63, 1],
          ).createShader(Rect.fromCircle(center: Offset.zero, radius: reach)),
      );
      c.restore();
    }
    // Staggered elliptical waves spread across the felt.
    for (var i = 0; i <= (tier == 3 ? 2 : 0); i++) {
      final f = (t - i * .10) * 1.45;
      if (f < 0 || f > 1) continue;
      final r = reach * (.16 + .85 * Curves.easeOutCubic.transform(f));
      final ring = Rect.fromCenter(
        center: Offset.zero,
        width: r * 2,
        height: r / reach * h * .9,
      );
      c.drawOval(
        ring,
        paint
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6 * (1 - f)
          ..color = color.withValues(alpha: (1 - f) * .25),
      );
      c.drawOval(
        ring,
        paint
          ..strokeWidth = 2.4 * (1 - f)
          ..color = const Color(0xffffed9e).withValues(alpha: 1 - f),
      );
    }
    // Fixed phases keep the sparks stable when a new network snapshot arrives.
    final count = [12, 26, 42, 78][tier];
    for (var i = 0; i < count; i++) {
      final phase = (i * .61803399) % 1;
      final u = (t - (i % 5) * .023) * (1.05 + (i % 7) * .075);
      if (u <= 0 || u >= 1) continue;
      final angle = phase * math.pi * 2;
      final distance = reach * (.84 + .24 * ((i * 17) % 23) / 22);
      final dir = Offset(math.cos(angle), math.sin(angle) * h * .53 / reach);
      final pos =
          dir * (distance * (1 - math.pow(1 - u, 5)).toDouble()) +
          Offset(0, h * (u * u * .32 - u * .17));
      final a = opacity * math.sin(math.pi * math.sqrt(u));
      const hues = [Color(0xfffff8cd), Color(0xffffad29), Color(0xffff6a20)];
      final hue = hues[i % 3];
      c.drawLine(
        pos - dir * (5 + 21 * (1 - u)),
        pos,
        paint
          ..style = PaintingStyle.stroke
          ..color = hue.withValues(alpha: a)
          ..strokeWidth = 1 + (i % 4) * .6,
      );
      if (tier >= 2 && i % 4 == 0) {
        final r = 6 * a;
        paint
          ..strokeWidth = 1.6
          ..color = paper.withValues(alpha: a);
        c.drawLine(pos - Offset(r, 0), pos + Offset(r, 0), paint);
        c.drawLine(pos - Offset(0, r), pos + Offset(0, r), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_Burst old) => old.t != t || old.tier != tier;
}
