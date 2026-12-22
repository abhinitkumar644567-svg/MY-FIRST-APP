import 'dart:ui';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../constants/app_constants.dart';
import '../theme/app_theme.dart';

/// Destination descriptor for the floating Liquid Glass bottom navigation bar.
class NavTabItem {
  const NavTabItem({
    required this.label,
    required this.icon,
    required this.activeIcon,
  });

  final String label;
  final IconData icon;
  final IconData activeIcon;
}

/// Floating pill-shaped Liquid Glass bottom navigation bar with sliding active
/// indicator, background blur, and smooth icon/label transitions.
class FloatingGlassBottomNav extends StatelessWidget {
  const FloatingGlassBottomNav({
    super.key,
    required this.items,
    required this.currentIndex,
    required this.onTap,
  });

  final List<NavTabItem> items;
  final int currentIndex;
  final ValueChanged<int> onTap;

  static const List<NavTabItem> defaultItems = [
    NavTabItem(
      label: 'Home',
      icon: CupertinoIcons.house,
      activeIcon: CupertinoIcons.house_fill,
    ),
    NavTabItem(
      label: 'Chats',
      icon: CupertinoIcons.chat_bubble_2,
      activeIcon: CupertinoIcons.chat_bubble_2_fill,
    ),
    NavTabItem(
      label: 'Study',
      icon: CupertinoIcons.book,
      activeIcon: CupertinoIcons.book_fill,
    ),
    NavTabItem(
      label: 'AARTAV AI',
      icon: CupertinoIcons.sparkles,
      activeIcon: CupertinoIcons.sparkles,
    ),
    NavTabItem(
      label: 'Profile',
      icon: CupertinoIcons.person,
      activeIcon: CupertinoIcons.person_fill,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    final accent = context.colors.primary;
    final isDark = context.isDark;
    final bottomPadding = MediaQuery.paddingOf(context).bottom;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final barHorizontalMargin = screenWidth < 360 ? 10.0 : 16.0;
    final barWidth = (screenWidth - (barHorizontalMargin * 2)).clamp(260.0, 460.0);

    return Padding(
      padding: EdgeInsets.only(
        bottom: bottomPadding > 0
            ? bottomPadding + 6
            : AppConstants.bottomNavBottomMargin,
      ),
      child: Align(
        alignment: Alignment.bottomCenter,
        child: SizedBox(
          width: barWidth,
          height: AppConstants.bottomNavHeight,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(36),
              boxShadow: [
                BoxShadow(
                  color: glass.glassShadow,
                  blurRadius: 30,
                  offset: const Offset(0, 14),
                  spreadRadius: -4,
                ),
                BoxShadow(
                  color: isDark
                      ? Colors.black.withValues(alpha: 0.28)
                      : Colors.black.withValues(alpha: 0.04),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(36),
              child: BackdropFilter(
                filter: ImageFilter.blur(
                  sigmaX: glass.blurSigma,
                  sigmaY: glass.blurSigma,
                ),
                child: Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(36),
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color.alphaBlend(
                          glass.glassHighlight,
                          glass.glassNavFill,
                        ),
                        glass.glassNavFill,
                      ],
                    ),
                    border: Border.all(
                      color: glass.glassBorder,
                      width: 0.9,
                    ),
                  ),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final itemWidth = constraints.maxWidth / items.length;
                      return Stack(
                        children: [
                          // Smoothly sliding glass pill indicator
                          AnimatedPositioned(
                            duration: const Duration(milliseconds: 280),
                            curve: Curves.easeOutCubic,
                            left: currentIndex * itemWidth,
                            top: 0,
                            bottom: 0,
                            width: itemWidth,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(28),
                                color: isDark
                                    ? Colors.white.withValues(alpha: 0.12)
                                    : accent.withValues(alpha: 0.10),
                                border: Border.all(
                                  color: isDark
                                      ? Colors.white.withValues(alpha: 0.14)
                                      : accent.withValues(alpha: 0.14),
                                  width: 0.8,
                                ),
                              ),
                            ),
                          ),
                          Row(
                            children: List.generate(items.length, (index) {
                              final item = items[index];
                              final selected = index == currentIndex;
                              final fg = selected
                                  ? accent
                                  : glass.textSecondary;

                              return Expanded(
                                child: Semantics(
                                  button: true,
                                  selected: selected,
                                  label: item.label,
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () {
                                      if (!selected) {
                                        HapticFeedback.selectionClick();
                                      }
                                      onTap(index);
                                    },
                                    child: Center(
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          AnimatedScale(
                                            scale: selected ? 1.08 : 1.0,
                                            duration: const Duration(
                                              milliseconds: 220,
                                            ),
                                            curve: Curves.easeOutBack,
                                            child: AnimatedSwitcher(
                                              duration: const Duration(
                                                milliseconds: 180,
                                              ),
                                              child: Icon(
                                                selected
                                                    ? item.activeIcon
                                                    : item.icon,
                                                key: ValueKey(
                                                  '${item.label}_$selected',
                                                ),
                                                size: 21,
                                                color: fg,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(height: 3),
                                          AnimatedDefaultTextStyle(
                                            duration: const Duration(
                                              milliseconds: 200,
                                            ),
                                            style: TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: selected
                                                  ? FontWeight.w700
                                                  : FontWeight.w500,
                                              letterSpacing: -0.1,
                                              color: fg,
                                            ),
                                            child: FittedBox(
                                              fit: BoxFit.scaleDown,
                                              child: Text(
                                                item.label,
                                                maxLines: 1,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            }),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
