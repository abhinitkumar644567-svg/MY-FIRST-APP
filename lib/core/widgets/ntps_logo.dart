import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Minimal geometric brand mark for NTPS Study & Test Hub.
class NtpsLogo extends StatelessWidget {
  const NtpsLogo({
    super.key,
    this.size = 40,
    this.showWordmark = false,
    this.wordmarkSubtitle,
  });

  final double size;
  final bool showWordmark;
  final String? wordmarkSubtitle;

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDark;
    final mark = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.28),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? const [Color(0xFF2D7FF9), Color(0xFF0A4BA6)]
              : const [Color(0xFF1A82F7), Color(0xFF005EC4)],
        ),
        boxShadow: [
          BoxShadow(
            color: (isDark ? const Color(0xFF2997FF) : const Color(0xFF0071E3))
                .withValues(alpha: isDark ? 0.30 : 0.26),
            blurRadius: size * 0.36,
            offset: Offset(0, size * 0.14),
          ),
        ],
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Subtle inner glass arc
          Positioned(
            top: 1,
            left: 1,
            right: 1,
            height: size * 0.48,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.vertical(
                  top: Radius.circular(size * 0.26),
                ),
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.white.withValues(alpha: 0.28),
                    Colors.white.withValues(alpha: 0.0),
                  ],
                ),
              ),
            ),
          ),
          CustomPaint(
            size: Size(size * 0.56, size * 0.56),
            painter: _NtpsMarkPainter(),
          ),
        ],
      ),
    );

    if (!showWordmark) return mark;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        mark,
        const SizedBox(width: 11),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'NTPS',
              style: TextStyle(
                fontSize: size * 0.44,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.4,
                height: 1.05,
                color: context.colors.onSurface,
              ),
            ),
            if (wordmarkSubtitle != null)
              Text(
                wordmarkSubtitle!,
                style: TextStyle(
                  fontSize: size * 0.26,
                  fontWeight: FontWeight.w500,
                  letterSpacing: 0.1,
                  color: context.glass.textSecondary,
                  height: 1.2,
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _NtpsMarkPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * 0.145
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final w = size.width;
    final h = size.height;

    // Clean geometric "N" rising into an open book/checkmark peak
    final path = Path()
      ..moveTo(w * 0.14, h * 0.82)
      ..lineTo(w * 0.14, h * 0.20)
      ..lineTo(w * 0.72, h * 0.80)
      ..lineTo(w * 0.72, h * 0.28);
    canvas.drawPath(path, stroke);

    final accentDot = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill;
    canvas.drawCircle(Offset(w * 0.88, h * 0.18), w * 0.085, accentDot);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
