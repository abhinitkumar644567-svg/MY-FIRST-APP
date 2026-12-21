import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Subtle animated loading skeleton placeholder.
class ShimmerSkeleton extends StatefulWidget {
  const ShimmerSkeleton({
    super.key,
    this.width,
    required this.height,
    this.borderRadius = 14,
  });

  final double? width;
  final double height;
  final double borderRadius;

  @override
  State<ShimmerSkeleton> createState() => _ShimmerSkeletonState();
}

class _ShimmerSkeletonState extends State<ShimmerSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDark;
    final base = isDark ? const Color(0xFF1F1F27) : const Color(0xFFE9ECF2);
    final highlight =
        isDark ? const Color(0xFF2B2B36) : const Color(0xFFF3F5F9);

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        return Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.borderRadius),
            color: Color.lerp(base, highlight, _controller.value),
          ),
        );
      },
    );
  }
}

/// Compact multi-row skeleton matching elevated NTPS cards.
class CardSkeleton extends StatelessWidget {
  const CardSkeleton({super.key, this.height = 84});

  final double height;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.glass.cardSurface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: context.glass.cardBorder),
      ),
      child: const Row(
        children: [
          ShimmerSkeleton(width: 44, height: 44, borderRadius: 14),
          SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                ShimmerSkeleton(width: 140, height: 14, borderRadius: 6),
                SizedBox(height: 8),
                ShimmerSkeleton(height: 11, borderRadius: 5),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
