import 'dart:math' show pi, sin;

import 'kit.dart';

/// One sweep per turn. Keep the controls mounted and their hit targets still.
class TurnGlow extends StatelessWidget {
  const TurnGlow({
    super.key,
    required this.active,
    required this.child,
    this.avatar = false,
  });
  final bool active, avatar;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final animate = active && !MediaQuery.disableAnimationsOf(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: animate ? 1 : 0),
      duration: Duration(milliseconds: animate ? 1550 : 0),
      child: child,
      builder: (c, t, controls) {
        final progress = animate ? t : 1.0;
        final pulse = sin(pi * progress * 2).abs();
        return DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            color: active ? const Color(0xff40391c) : null,
            border: active ? Border.all(color: gold, width: 1.4 + pulse) : null,
            boxShadow: active
                ? [
                    BoxShadow(
                      color: gold.withValues(alpha: .22 + .4 * pulse),
                      blurRadius: 8 + 13 * pulse,
                      spreadRadius: pulse * 3,
                    ),
                  ]
                : null,
          ),
          child: CustomPaint(
            painter: active && progress < 1 ? _Sweep(progress) : null,
            foregroundPainter: active && avatar ? _Halo(progress) : null,
            child: controls,
          ),
        );
      },
    );
  }
}

class _Sweep extends CustomPainter {
  const _Sweep(this.t);
  final double t;
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final x = size.width * (1.6 * t - .3);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(18)),
      Paint()
        ..shader =
            const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment(.9, -.2),
              colors: [Color(0x00ffbb42), Color(0x77ffe18b), Color(0x00ffbb42)],
            ).createShader(
              Rect.fromCenter(
                center: Offset(x, size.height / 2),
                width: size.width * .42,
                height: size.height,
              ),
            ),
    );
  }

  @override
  bool shouldRepaint(_Sweep old) => old.t != t;
}

class _Halo extends CustomPainter {
  const _Halo(this.t);
  final double t;
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(20, size.height / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    canvas.drawCircle(center, 21, paint..color = gold);
    if (t >= 1) return;
    final wave = (t * 2) % 1;
    canvas.drawCircle(
      center,
      22 + wave * 12,
      paint..color = paper.withValues(alpha: 1 - wave),
    );
  }

  @override
  bool shouldRepaint(_Halo old) => old.t != t;
}
