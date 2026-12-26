import 'package:flutter/material.dart';

import '../../../core/l10n/locale_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/glass_surface.dart';

/// Smooth horizontal scrolling/sliding class selector bar (9th, 10th, 11th, 12th)
/// with an animated glassmorphic active pill indicator.
class ClassSelectorBar extends StatelessWidget {
  const ClassSelectorBar({
    super.key,
    required this.selectedClass,
    required this.onSelected,
  });

  final int selectedClass;
  final ValueChanged<int> onSelected;

  static const List<int> classes = [9, 10, 11, 12];

  String _label(BuildContext context, int level) => switch (level) {
        9 => context.t('sim.classLabel9', '9th'),
        10 => context.t('sim.classLabel10', '10th'),
        11 => context.t('sim.classLabel11', '11th'),
        _ => context.t('sim.classLabel12', '12th'),
      };

  @override
  Widget build(BuildContext context) {
    final activeIndex = classes.indexOf(selectedClass).clamp(0, classes.length - 1);
    final alignX = -1.0 + (2.0 * activeIndex / (classes.length - 1));

    return GlassSurface(
      borderRadius: 20,
      padding: const EdgeInsets.all(4),
      child: SizedBox(
        height: 44,
        child: Stack(
          children: [
            AnimatedAlign(
              alignment: Alignment(alignX, 0),
              duration: const Duration(milliseconds: 240),
              curve: Curves.easeOutCubic,
              child: FractionallySizedBox(
                widthFactor: 1 / classes.length,
                heightFactor: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: context.colors.primary,
                    borderRadius: BorderRadius.circular(15),
                    boxShadow: [
                      BoxShadow(
                        color: context.colors.primary.withValues(alpha: 0.22),
                        blurRadius: 10,
                        offset: const Offset(0, 3),
                        spreadRadius: -2,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Row(
              children: classes.map((level) {
                final isSelected = level == selectedClass;
                return Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onSelected(level),
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: AnimatedDefaultTextStyle(
                            duration: const Duration(milliseconds: 200),
                            style: TextStyle(
                              fontSize: 13.5,
                              height: 1.38,
                              fontWeight: isSelected
                                  ? FontWeight.w700
                                  : FontWeight.w600,
                              color: isSelected
                                  ? Colors.white
                                  : context.glass.textSecondary,
                            ),
                            child: Text(_label(context, level), maxLines: 1),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }
}
