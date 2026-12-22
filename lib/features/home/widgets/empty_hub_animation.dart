import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/glass_surface.dart';
import '../../../core/widgets/press_scale.dart';

/// Compact, lightweight animated empty-state card shown on the Home screen
/// while no cloud content is loaded yet. Uses pure Flutter Canvas/transforms
/// (no Lottie/Rive bloat) to keep the APK small and scrolling silky smooth.
class EmptyHubAnimation extends StatefulWidget {
  const EmptyHubAnimation({
    super.key,
    required this.onBrowseSubjects,
    required this.onAskAi,
  });

  final VoidCallback onBrowseSubjects;
  final VoidCallback onAskAi;

  @override
  State<EmptyHubAnimation> createState() => _EmptyHubAnimationState();
}

class _EmptyHubAnimationState extends State<EmptyHubAnimation>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3600),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    final isDark = context.isDark;

    return GlassSurface(
      borderRadius: 28,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isCompact = constraints.maxHeight < 270;
          final visualSize = isCompact ? 76.0 : 108.0;

          return Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: constraints.maxWidth > 0 ? constraints.maxWidth : 320,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
              AnimatedBuilder(
                animation: _controller,
                builder: (context, child) {
                  final t = _controller.value;
                  final floatOffset = math.sin(t * math.pi * 2) * 5.0;
                  final pulse = 0.5 + 0.5 * math.sin(t * math.pi * 2);

                  return SizedBox(
                    width: visualSize,
                    height: visualSize,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        // Subtle breathing ambient rings
                        Transform.scale(
                          scale: 0.86 + pulse * 0.14,
                          child: Container(
                            width: visualSize,
                            height: visualSize,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: RadialGradient(
                                colors: [
                                  const Color(0xFF38BDF8).withValues(
                                    alpha: isDark ? 0.22 : 0.16,
                                  ),
                                  const Color(0xFFA855F7).withValues(
                                    alpha: isDark ? 0.12 : 0.08,
                                  ),
                                  Colors.transparent,
                                ],
                              ),
                            ),
                          ),
                        ),
                        // Rotating delicate orbital arc
                        Transform.rotate(
                          angle: t * math.pi * 2,
                          child: CustomPaint(
                            size: Size(visualSize * 0.84, visualSize * 0.84),
                            painter: _OrbitalRingPainter(isDark: isDark),
                          ),
                        ),
                        // Gently floating AARTAV logo centerpiece
                        Transform.translate(
                          offset: Offset(0, floatOffset),
                          child: Container(
                            width: visualSize * 0.54,
                            height: visualSize * 0.54,
                            decoration: BoxDecoration(
                              borderRadius:
                                  BorderRadius.circular(visualSize * 0.16),
                              boxShadow: [
                                BoxShadow(
                                  color: const Color(0xFF2DD4BF).withValues(
                                    alpha: isDark ? 0.28 : 0.22,
                                  ),
                                  blurRadius: 18,
                                  offset: const Offset(0, 8),
                                  spreadRadius: -4,
                                ),
                              ],
                            ),
                            child: ClipRRect(
                              borderRadius:
                                  BorderRadius.circular(visualSize * 0.15),
                              child: Image.asset(
                                'assets/images/mebai_logo.png',
                                fit: BoxFit.contain,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
              SizedBox(height: isCompact ? 10 : 14),
              // Subtle animated shimmer indicator line
              AnimatedBuilder(
                animation: _controller,
                builder: (context, _) {
                  final phase = _controller.value;
                  return Row(
                    mainAxisSize: MainAxisSize.min,
                    children: List.generate(3, (i) {
                      final wave =
                          0.5 + 0.5 * math.sin((phase * 2 * math.pi) - i * 1.1);
                      return AnimatedContainer(
                        duration: const Duration(milliseconds: 120),
                        width: 6 + wave * 12,
                        height: 4,
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(4),
                          color: Color.lerp(
                            glass.cardMuted,
                            i == 0
                                ? const Color(0xFF38BDF8)
                                : i == 1
                                    ? const Color(0xFF2DD4BF)
                                    : const Color(0xFFA855F7),
                            0.35 + wave * 0.55,
                          ),
                        ),
                      );
                    }),
                  );
                },
              ),
              SizedBox(height: isCompact ? 10 : 14),
              Text(
                'Your space is ready',
                textAlign: TextAlign.center,
                style: context.textStyles.titleLarge?.copyWith(
                  fontSize: isCompact ? 16.5 : 18.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                isCompact
                    ? 'Tests & lessons will sync here soon.'
                    : 'No cloud content yet. When study data arrives, this feed will unlock smoothly. Until then, explore subjects or chat with AARTAV AI.',
                textAlign: TextAlign.center,
                maxLines: isCompact ? 2 : 3,
                overflow: TextOverflow.ellipsis,
                style: context.textStyles.bodySmall?.copyWith(
                  fontSize: isCompact ? 12 : 13,
                  height: 1.38,
                ),
              ),
              SizedBox(height: isCompact ? 12 : 18),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 10,
                runSpacing: 8,
                children: [
                  PressScale(
                    onTap: widget.onBrowseSubjects,
                    enableHaptics: true,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 15,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: glass.cardSurface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: glass.cardBorder),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            CupertinoIcons.book_fill,
                            size: 14,
                            color: context.colors.onSurface,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'Subjects',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: context.colors.onSurface,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  PressScale(
                    onTap: widget.onAskAi,
                    enableHaptics: true,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 15,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [
                            Color(0xFF0EA5E9),
                            Color(0xFF14B8A6),
                            Color(0xFF9333EA),
                          ],
                        ),
                        borderRadius: BorderRadius.circular(14),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF14B8A6)
                                .withValues(alpha: 0.25),
                            blurRadius: 12,
                            offset: const Offset(0, 4),
                            spreadRadius: -3,
                          ),
                        ],
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            CupertinoIcons.sparkles,
                            size: 14,
                            color: Colors.white,
                          ),
                          SizedBox(width: 6),
                          Text(
                            'Ask AARTAV AI',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _OrbitalRingPainter extends CustomPainter {
  _OrbitalRingPainter({required this.isDark});

  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;

    final trackPaint = Paint()
      ..color = isDark
          ? Colors.white.withValues(alpha: 0.08)
          : Colors.black.withValues(alpha: 0.05)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    canvas.drawCircle(center, radius, trackPaint);

    final arcPaint = Paint()
      ..shader = const SweepGradient(
        colors: [
          Color(0x0038BDF8),
          Color(0xCC38BDF8),
          Color(0xCC2DD4BF),
          Color(0xCCA855F7),
          Color(0x00A855F7),
        ],
      ).createShader(Rect.fromCircle(center: center, radius: radius))
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round;

    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      0,
      math.pi * 1.15,
      false,
      arcPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _OrbitalRingPainter oldDelegate) =>
      oldDelegate.isDark != isDark;
}
