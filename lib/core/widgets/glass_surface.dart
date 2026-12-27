import 'dart:ui';

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Soft ambient canvas background giving Liquid Glass surfaces subtle depth
/// and refraction without introducing noisy or neon gradients.
class AmbientBackdrop extends StatelessWidget {
  const AmbientBackdrop({
    super.key,
    required this.child,
  });

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    final isDark = context.isDark;

    return DecoratedBox(
      decoration: BoxDecoration(gradient: glass.ambientGradient),
      child: Stack(
        children: [
          Positioned.fill(
            child: RepaintBoundary(
              child: IgnorePointer(
                child: Stack(
                  children: [
                    Positioned(
                      top: -110,
                      left: -80,
                      child: Container(
                        width: 280,
                        height: 280,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(
                            colors: [
                              isDark
                                  ? const Color(0xFF1A355B)
                                      .withValues(alpha: 0.24)
                                  : const Color(0xFFBFDBFE)
                                      .withValues(alpha: 0.34),
                              Colors.transparent,
                            ],
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      top: 90,
                      right: -120,
                      child: Container(
                        width: 260,
                        height: 260,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(
                            colors: [
                              isDark
                                  ? const Color(0xFF163D3B)
                                      .withValues(alpha: 0.18)
                                  : const Color(0xFFCCFBF1)
                                      .withValues(alpha: 0.28),
                              Colors.transparent,
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          child,
        ],
      ),
    );
  }
}

/// Translucent Liquid Glass-inspired container with subtle top specular sheen,
/// rounded corners, hairline border, and soft elevation shadow.
class GlassSurface extends StatelessWidget {
  const GlassSurface({
    super.key,
    required this.child,
    this.borderRadius = 24,
    this.padding,
    this.margin,
    this.blurSigma,
    this.fillColor,
    this.borderColor,
    this.showShadow = true,
    this.enableBlur = true,
  });

  final Widget child;
  final double borderRadius;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final double? blurSigma;
  final Color? fillColor;
  final Color? borderColor;
  final bool showShadow;
  final bool enableBlur;

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    final radius = BorderRadius.circular(borderRadius);
    final effectiveSigma = blurSigma ?? glass.blurSigma;
    final effectiveFill = fillColor ?? glass.glassFill;
    final effectiveBorder = borderColor ?? glass.glassBorder;

    final inner = Container(
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.alphaBlend(glass.glassHighlight, effectiveFill),
            effectiveFill,
          ],
        ),
        border: Border.all(
          color: effectiveBorder,
          width: 0.9,
        ),
      ),
      child: child,
    );

    return RepaintBoundary(
      child: Container(
        margin: margin,
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: showShadow
              ? [
                  BoxShadow(
                    color: glass.glassShadow,
                    blurRadius: 24,
                    offset: const Offset(0, 10),
                    spreadRadius: -4,
                  ),
                ]
              : null,
        ),
        child: ClipRRect(
          borderRadius: radius,
          child: enableBlur
              ? BackdropFilter(
                  filter: ImageFilter.blur(
                    sigmaX: effectiveSigma,
                    sigmaY: effectiveSigma,
                  ),
                  child: inner,
                )
              : inner,
        ),
      ),
    );
  }
}

/// Crisp elevated surface card used across scrolling content lists for smooth
/// 60/120fps scrolling performance on mid-range Android devices.
class ElevatedSurfaceCard extends StatelessWidget {
  const ElevatedSurfaceCard({
    super.key,
    required this.child,
    this.borderRadius = 22,
    this.padding = const EdgeInsets.all(16),
    this.color,
    this.borderColor,
    this.showShadow = true,
  });

  final Widget child;
  final double borderRadius;
  final EdgeInsetsGeometry padding;
  final Color? color;
  final Color? borderColor;
  final bool showShadow;

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color ?? glass.cardSurface,
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(
          color: borderColor ?? glass.cardBorder,
          width: 0.85,
        ),
        boxShadow: showShadow
            ? [
                BoxShadow(
                  color: glass.cardShadow,
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                  spreadRadius: -4,
                ),
              ]
            : null,
      ),
      child: Padding(
        padding: padding,
        child: child,
      ),
    );
  }
}
