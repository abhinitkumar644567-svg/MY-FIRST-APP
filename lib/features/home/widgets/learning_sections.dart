import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../../core/constants/app_subjects.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/glass_surface.dart';
import '../../../core/widgets/press_scale.dart';
import '../../../models/study_models.dart';

/// Shared section heading with optional trailing action.
class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.title,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: context.textStyles.titleLarge?.copyWith(
              fontSize: 18.5,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.35,
            ),
          ),
        ),
        if (actionLabel != null && onAction != null)
          GestureDetector(
            onTap: onAction,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
              child: Text(
                actionLabel!,
                style: context.textStyles.bodySmall?.copyWith(
                  color: context.colors.primary,
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Horizontal scrollable section of recently accessed subjects & progress.
class ContinueLearningSection extends StatelessWidget {
  const ContinueLearningSection({
    super.key,
    required this.progressMap,
    required this.onSubjectTap,
  });

  final Map<String, SubjectProgress> progressMap;
  final ValueChanged<SubjectDefinition> onSubjectTap;

  @override
  Widget build(BuildContext context) {
    // Sort subjects with Firestore progress most recently updated first.
    final ordered = [...AppSubjects.all]..sort((a, b) {
        final pa = progressMap[a.id];
        final pb = progressMap[b.id];
        if (pa != null && pb != null) {
          return pb.updatedAt.compareTo(pa.updatedAt);
        }
        if (pa != null) return -1;
        if (pb != null) return 1;
        return AppSubjects.all.indexOf(a).compareTo(AppSubjects.all.indexOf(b));
      });

    final display = ordered.take(4).toList();

    return SizedBox(
      height: 142,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        itemCount: display.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (context, index) {
          final subject = display[index];
          final progress = progressMap[subject.id];
          final ratio = progress?.ratio ?? 0.0;
          final completed = progress?.completedChapters ?? 0;
          final total = progress?.totalChapters ?? subject.totalChapters;
          final lastTopic = (progress?.lastTopic.isNotEmpty ?? false)
              ? progress!.lastTopic
              : subject.focusAreas.first;
          final accent = context.isDark
              ? Color.lerp(subject.accentColor, Colors.white, 0.2)!
              : subject.accentColor;

          return SizedBox(
            width: 236,
            child: PressScale(
              onTap: () => onSubjectTap(subject),
              enableHaptics: true,
              child: ElevatedSurfaceCard(
                borderRadius: 22,
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: subject.accentColor.withValues(
                              alpha: context.isDark ? 0.20 : 0.11,
                            ),
                            borderRadius: BorderRadius.circular(11),
                          ),
                          child: Icon(subject.icon, size: 18, color: accent),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            subject.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.textStyles.titleSmall,
                          ),
                        ),
                        Text(
                          '${(ratio * 100).round()}%',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: accent,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      lastTopic,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.textStyles.bodySmall?.copyWith(
                        fontSize: 12.5,
                      ),
                    ),
                    const Spacer(),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: ratio,
                        minHeight: 5.5,
                        backgroundColor: context.glass.cardMuted,
                        valueColor: AlwaysStoppedAnimation<Color>(accent),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      completed == 0
                          ? 'Tap to begin chapter tracking'
                          : '$completed of $total chapters completed',
                      style: context.textStyles.labelSmall?.copyWith(
                        fontSize: 11,
                      ),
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

/// Responsive grid displaying all six NTPS subjects.
class SubjectsGrid extends StatelessWidget {
  const SubjectsGrid({
    super.key,
    required this.progressMap,
    required this.onSubjectTap,
  });

  final Map<String, SubjectProgress> progressMap;
  final ValueChanged<SubjectDefinition> onSubjectTap;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final crossAxisCount = constraints.maxWidth >= 660 ? 3 : 2;
        const spacing = 12.0;
        final width = (constraints.maxWidth - (spacing * (crossAxisCount - 1))) /
            crossAxisCount;

        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: AppSubjects.all.map((subject) {
            final progress = progressMap[subject.id];
            final ratio = progress?.ratio ?? 0.0;
            final completed = progress?.completedChapters ?? 0;
            final accent = context.isDark
                ? Color.lerp(subject.accentColor, Colors.white, 0.22)!
                : subject.accentColor;

            return SizedBox(
              width: width,
              child: PressScale(
                onTap: () => onSubjectTap(subject),
                enableHaptics: true,
                child: ElevatedSurfaceCard(
                  borderRadius: 22,
                  padding: const EdgeInsets.all(15),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: subject.accentColor.withValues(
                                alpha: context.isDark ? 0.20 : 0.11,
                              ),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(
                              subject.icon,
                              size: 18,
                              color: accent,
                            ),
                          ),
                          const Spacer(),
                          Icon(
                            CupertinoIcons.chevron_right,
                            size: 14,
                            color: context.glass.textTertiary,
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(
                        subject.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.textStyles.titleSmall?.copyWith(
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '$completed/${subject.totalChapters} chapters',
                        style: context.textStyles.bodySmall?.copyWith(
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(height: 10),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: ratio,
                          minHeight: 4,
                          backgroundColor: context.glass.cardMuted,
                          valueColor: AlwaysStoppedAnimation<Color>(accent),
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
