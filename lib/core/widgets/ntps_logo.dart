import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Branded Mebai emblem using the official uploaded logo asset paired with an
/// optional stylized `Mebai` typographic wordmark.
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
                .withValues(alpha: isDark ? 0.26 : 0.16),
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
            MebaiWordmark(fontSize: size * 0.48),
            if (wordmarkSubtitle != null)
              Text(
                wordmarkSubtitle!,
                style: TextStyle(
                  fontSize: (size * 0.24).clamp(10.0, 13.0),
                  fontWeight: FontWeight.w500,
                  letterSpacing: 0.15,
                  color: context.glass.textSecondary,
                  height: 1.15,
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// Editorial typographic arrangement for the `Mebai` brand wordmark:
/// crisp slate `Meb` transitioning smoothly into a refined sky-mint-violet `ai`.
class MebaiWordmark extends StatelessWidget {
  const MebaiWordmark({
    super.key,
    this.fontSize = 22,
  });

  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final textColor = context.colors.onSurface;

    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Text(
          'Me',
          style: TextStyle(
            fontSize: fontSize,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.6,
            height: 1.0,
            color: textColor,
          ),
        ),
        Text(
          'b',
          style: TextStyle(
            fontSize: fontSize * 1.02,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.4,
            height: 1.0,
            color: textColor.withValues(alpha: 0.88),
          ),
        ),
        ShaderMask(
          blendMode: BlendMode.srcIn,
          shaderCallback: (bounds) => const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xFF38BDF8),
              Color(0xFF2DD4BF),
              Color(0xFFA855F7),
            ],
          ).createShader(bounds),
          child: Text(
            'ai',
            style: TextStyle(
              fontSize: fontSize,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.2,
              height: 1.0,
              color: Colors.white,
            ),
          ),
        ),
        Container(
          width: (fontSize * 0.17).clamp(3.2, 5.5),
          height: (fontSize * 0.17).clamp(3.2, 5.5),
          margin: EdgeInsets.only(left: fontSize * 0.08, bottom: fontSize * 0.06),
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(
              colors: [Color(0xFF2DD4BF), Color(0xFFA855F7)],
            ),
          ),
        ),
      ],
    );
  }
}
