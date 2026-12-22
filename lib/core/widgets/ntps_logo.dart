import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Branded AARTAV emblem pairing the official uploaded rounded icon with an
/// architectural sculptural `AARTAV` wordmark.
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
        borderRadius: BorderRadius.circular(size * 0.27),
        boxShadow: [
          BoxShadow(
            color: (isDark ? const Color(0xFF4F8EF7) : const Color(0xFF0071E3))
                .withValues(alpha: isDark ? 0.28 : 0.17),
            blurRadius: size * 0.34,
            offset: Offset(0, size * 0.12),
            spreadRadius: -2,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(size * 0.26),
        child: Image.asset(
          'assets/images/mebai_logo.png',
          width: size,
          height: size,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.medium,
        ),
      ),
    );

    if (!showWordmark) return mark;

    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        mark,
        SizedBox(width: size * 0.26),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            AartavWordmark(fontSize: size * 0.42),
            if (wordmarkSubtitle != null) ...[
              const SizedBox(height: 2),
              Text(
                wordmarkSubtitle!,
                style: TextStyle(
                  fontSize: (size * 0.22).clamp(10.0, 12.5),
                  fontWeight: FontWeight.w500,
                  letterSpacing: 0.35,
                  color: context.glass.textSecondary,
                  height: 1.15,
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

/// Sculptural luxury wordmark for **AARTAV**:
/// wide-tracked geometric uppercase lettering with custom gradient chevron
/// peaks (`Λ`) replacing plain `A` bars and a sleek iridescent accent hairline.
class AartavWordmark extends StatelessWidget {
  const AartavWordmark({
    super.key,
    this.fontSize = 20,
    this.showUnderline = true,
  });

  final double fontSize;
  final bool showUnderline;

  static const _brandGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [
      Color(0xFF0EA5E9),
      Color(0xFF14B8A6),
      Color(0xFF9333EA),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final textColor = context.colors.onSurface;
    final letterGap = fontSize * 0.14;

    final solidStyle = TextStyle(
      fontSize: fontSize,
      fontWeight: FontWeight.w800,
      height: 1.0,
      letterSpacing: 0.4,
      color: textColor,
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            _ChevronA(size: fontSize * 0.86, gradient: _brandGradient),
            SizedBox(width: letterGap),
            _ChevronA(size: fontSize * 0.86, gradient: _brandGradient),
            SizedBox(width: letterGap * 1.1),
            Text('R', style: solidStyle),
            SizedBox(width: letterGap),
            Text('T', style: solidStyle),
            SizedBox(width: letterGap),
            _ChevronA(size: fontSize * 0.86, gradient: _brandGradient),
            SizedBox(width: letterGap),
            ShaderMask(
              blendMode: BlendMode.srcIn,
              shaderCallback: (bounds) => _brandGradient.createShader(bounds),
              child: Text(
                'V',
                style: solidStyle.copyWith(color: Colors.white),
              ),
            ),
            Container(
              width: (fontSize * 0.2).clamp(3.2, 5.2),
              height: (fontSize * 0.2).clamp(3.2, 5.2),
              margin: EdgeInsets.only(
                left: fontSize * 0.14,
                bottom: fontSize * 0.36,
              ),
              transform: Matrix4.rotationZ(0.785398),
              transformAlignment: Alignment.center,
              decoration: const BoxDecoration(
                gradient: _brandGradient,
              ),
            ),
          ],
        ),
        if (showUnderline)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Container(
              height: (fontSize * 0.09).clamp(1.6, 2.4),
              width: fontSize * 2.45,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(4),
                gradient: _brandGradient,
              ),
            ),
          ),
      ],
    );
  }
}

/// Custom-painted architectural `Λ` chevron with floating center vertex dot.
class _ChevronA extends StatelessWidget {
  const _ChevronA({required this.size, required this.gradient});

  final double size;
  final LinearGradient gradient;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size(size * 0.92, size),
      painter: _ChevronAPainter(gradient: gradient),
    );
  }
}

class _ChevronAPainter extends CustomPainter {
  _ChevronAPainter({required this.gradient});

  final LinearGradient gradient;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final stroke = Paint()
      ..shader = gradient.createShader(rect)
      ..style = PaintingStyle.stroke
      ..strokeWidth = (size.height * 0.18).clamp(2.2, 4.4)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final path = Path()
      ..moveTo(size.width * 0.08, size.height * 0.92)
      ..lineTo(size.width * 0.50, size.height * 0.10)
      ..lineTo(size.width * 0.92, size.height * 0.92);
    canvas.drawPath(path, stroke);

    // Subtle geometric inner diamond dot (replaces flat crossbar)
    final dot = Paint()
      ..shader = gradient.createShader(rect)
      ..style = PaintingStyle.fill;
    canvas.drawCircle(
      Offset(size.width * 0.50, size.height * 0.76),
      (size.height * 0.095).clamp(1.2, 2.4),
      dot,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Backward-compatible alias pointing to [AartavWordmark].
typedef MebaiWordmark = AartavWordmark;
