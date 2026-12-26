import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/l10n/locale_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/glass_surface.dart';
import '../../../core/widgets/press_scale.dart';

/// Quick access shortcut row/grid for Tests, Study Materials, Notes, and AI.
class QuickAccessGrid extends StatelessWidget {
  const QuickAccessGrid({
    super.key,
    required this.onTestsTap,
    required this.onStudyTap,
    required this.onNotesTap,
    required this.onAiTap,
    this.compact = false,
  });

  final VoidCallback onTestsTap;
  final VoidCallback onStudyTap;
  final VoidCallback onNotesTap;
  final VoidCallback onAiTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final shortcuts = [
      _ShortcutSpec(
        title: l10n.t('home.onlineTests', 'Online Tests'),
        subtitle: l10n.t('home.onlineTestsSub', 'Mock exams & results'),
        icon: CupertinoIcons.doc_checkmark_fill,
        accent: AppColors.lightAccent,
        onTap: onTestsTap,
      ),
      _ShortcutSpec(
        title: l10n.t('home.studyMaterials', 'Study Materials'),
        subtitle: l10n.t('home.studyMaterialsSub', 'Chapters & guides'),
        icon: CupertinoIcons.book_fill,
        accent: AppColors.chemistry,
        onTap: onStudyTap,
      ),
      _ShortcutSpec(
        title: l10n.t('home.notes', 'Notes'),
        subtitle: l10n.t('home.notesSub', 'Saved summaries'),
        icon: CupertinoIcons.square_pencil_fill,
        accent: AppColors.hindi,
        onTap: onNotesTap,
      ),
      _ShortcutSpec(
        title: 'AARTAV AI',
        subtitle: l10n.t('home.aiSub', 'Ask doubts anytime'),
        icon: CupertinoIcons.sparkles,
        accent: AppColors.mathematics,
        onTap: onAiTap,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final crossAxisCount = constraints.maxWidth >= 680 ? 4 : 2;
        final spacing = compact ? 10.0 : 12.0;
        final itemWidth =
            (constraints.maxWidth - (spacing * (crossAxisCount - 1))) /
                crossAxisCount;

        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: shortcuts.map((item) {
            final iconColor = context.isDark
                ? Color.lerp(item.accent, Colors.white, 0.22)
                : item.accent;

            return SizedBox(
              width: itemWidth,
              child: PressScale(
                onTap: item.onTap,
                enableHaptics: true,
                child: ElevatedSurfaceCard(
                  borderRadius: compact ? 18 : 22,
                  padding: EdgeInsets.all(compact ? 11 : 15),
                  child: compact
                      ? Row(
                          children: [
                            Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: item.accent.withValues(
                                  alpha: context.isDark ? 0.20 : 0.11,
                                ),
                                borderRadius: BorderRadius.circular(11),
                              ),
                              child: Icon(
                                item.icon,
                                size: 17,
                                color: iconColor,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    item.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style:
                                        context.textStyles.titleSmall?.copyWith(
                                      fontSize: 13.5,
                                    ),
                                  ),
                                  Text(
                                    item.subtitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style:
                                        context.textStyles.bodySmall?.copyWith(
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: item.accent.withValues(
                                  alpha: context.isDark ? 0.20 : 0.11,
                                ),
                                borderRadius: BorderRadius.circular(13),
                              ),
                              child: Icon(
                                item.icon,
                                size: 19,
                                color: iconColor,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              item.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.textStyles.titleSmall?.copyWith(
                                fontSize: 14.5,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              item.subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.textStyles.bodySmall?.copyWith(
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                ),
              ),
            );
          }).toList(),
        );
      },
    );
  }
}

class _ShortcutSpec {
  const _ShortcutSpec({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.accent,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final Color accent;
  final VoidCallback onTap;
}
