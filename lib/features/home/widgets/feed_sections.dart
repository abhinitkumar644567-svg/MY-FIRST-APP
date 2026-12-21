import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/constants/app_subjects.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/glass_surface.dart';
import '../../../core/widgets/press_scale.dart';
import '../../../models/study_models.dart';

/// Upcoming Tests section driven directly by Firestore `tests` collection.
class UpcomingTestsSection extends StatelessWidget {
  const UpcomingTestsSection({
    super.key,
    required this.tests,
    required this.onTestTap,
    required this.onViewAll,
  });

  final List<OnlineTest> tests;
  final ValueChanged<OnlineTest> onTestTap;
  final VoidCallback onViewAll;

  @override
  Widget build(BuildContext context) {
    if (tests.isEmpty) {
      return _MinimalEmptyCard(
        icon: CupertinoIcons.doc_checkmark,
        title: 'No upcoming tests scheduled',
        subtitle:
            'Published tests in your Firestore `tests` collection will appear here automatically.',
        actionLabel: 'Open Tests',
        onAction: onViewAll,
      );
    }

    return Column(
      children: tests.take(3).map((test) {
        final subject = AppSubjects.byId(test.subjectId);
        final accent = context.isDark
            ? Color.lerp(subject.accentColor, Colors.white, 0.2)!
            : subject.accentColor;

        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: PressScale(
            onTap: () => onTestTap(test),
            child: ElevatedSurfaceCard(
              borderRadius: 20,
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      color: subject.accentColor.withValues(
                        alpha: context.isDark ? 0.2 : 0.11,
                      ),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(subject.icon, color: accent, size: 20),
                  ),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          test.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.textStyles.titleSmall,
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${DateFormat('MMM d · h:mm a').format(test.scheduledAt)} · ${test.durationMinutes} min',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.textStyles.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: context.glass.cardMuted,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Text(
                      '${test.totalMarks} m',
                      style: context.textStyles.labelSmall?.copyWith(
                        color: context.colors.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }).toList(),
    );
  }
}

/// Recent Activity section driven by `users/{uid}/activity`.
class RecentActivitySection extends StatelessWidget {
  const RecentActivitySection({super.key, required this.items});

  final List<ActivityItem> items;

  IconData _iconFor(String type) => switch (type) {
        'test' => CupertinoIcons.doc_checkmark_fill,
        'note' => CupertinoIcons.square_pencil_fill,
        'progress' => CupertinoIcons.chart_bar_fill,
        'account' => CupertinoIcons.person_crop_circle_fill,
        _ => CupertinoIcons.clock_fill,
      };

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return const _MinimalEmptyCard(
        icon: CupertinoIcons.clock,
        title: 'No recent activity yet',
        subtitle:
            'Your study progress, created notes, and completed tests will sync here.',
      );
    }

    return ElevatedSurfaceCard(
      borderRadius: 22,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      child: Column(
        children: List.generate(items.length.clamp(0, 5), (index) {
          final item = items[index];
          final subject = item.subjectId != null
              ? AppSubjects.byId(item.subjectId!)
              : null;
          final tint = subject?.accentColor ?? context.colors.primary;

          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: tint.withValues(
                          alpha: context.isDark ? 0.18 : 0.10,
                        ),
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child: Icon(_iconFor(item.type), size: 16, color: tint),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.textStyles.titleSmall?.copyWith(
                              fontSize: 13.5,
                            ),
                          ),
                          if (item.subtitle.isNotEmpty)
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
                    const SizedBox(width: 8),
                    Text(
                      _relativeTime(item.timestamp),
                      style: context.textStyles.labelSmall,
                    ),
                  ],
                ),
              ),
              if (index < items.length.clamp(0, 5) - 1) const Divider(),
            ],
          );
        }),
      ),
    );
  }

  String _relativeTime(DateTime date) {
    final diff = DateTime.now().difference(date);
    if (diff.inMinutes < 1) return 'Now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m';
    if (diff.inHours < 24) return '${diff.inHours}h';
    if (diff.inDays < 7) return '${diff.inDays}d';
    return DateFormat('MMM d').format(date);
  }
}

/// Announcements section driven by Firestore `announcements`.
class AnnouncementsSection extends StatelessWidget {
  const AnnouncementsSection({
    super.key,
    required this.announcements,
    required this.onTap,
  });

  final List<AnnouncementItem> announcements;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    if (announcements.isEmpty) {
      return const _MinimalEmptyCard(
        icon: CupertinoIcons.bell,
        title: 'All caught up',
        subtitle:
            'New school announcements and exam notices will appear here.',
      );
    }

    return Column(
      children: announcements.take(3).map((item) {
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: PressScale(
            onTap: onTap,
            child: ElevatedSurfaceCard(
              borderRadius: 20,
              padding: const EdgeInsets.all(15),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: item.isPinned
                              ? context.glass.accentSoft
                              : context.glass.cardMuted,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          item.isPinned ? 'Pinned · ${item.category}' : item.category,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: item.isPinned
                                ? context.colors.primary
                                : context.glass.textSecondary,
                          ),
                        ),
                      ),
                      const Spacer(),
                      Text(
                        DateFormat('MMM d').format(item.publishedAt),
                        style: context.textStyles.labelSmall,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    item.title,
                    style: context.textStyles.titleSmall?.copyWith(fontSize: 14.5),
                  ),
                  if (item.body.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      item.body,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: context.textStyles.bodySmall,
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      }).toList(),
    );
  }
}

/// Recommended study resources driven by Firestore `resources`.
class RecommendedResourcesSection extends StatelessWidget {
  const RecommendedResourcesSection({
    super.key,
    required this.resources,
    required this.onResourceTap,
  });

  final List<StudyResource> resources;
  final ValueChanged<StudyResource> onResourceTap;

  @override
  Widget build(BuildContext context) {
    if (resources.isEmpty) {
      return const _MinimalEmptyCard(
        icon: CupertinoIcons.layers_alt,
        title: 'Curated resources coming soon',
        subtitle:
            'Add documents to the Firestore `resources` collection to surface recommendations here.',
      );
    }

    return SizedBox(
      height: 126,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        itemCount: resources.take(6).length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (context, index) {
          final resource = resources[index];
          final subject = AppSubjects.byId(resource.subjectId);
          final accent = context.isDark
              ? Color.lerp(subject.accentColor, Colors.white, 0.2)!
              : subject.accentColor;

          return SizedBox(
            width: 242,
            child: PressScale(
              onTap: () => onResourceTap(resource),
              child: ElevatedSurfaceCard(
                borderRadius: 20,
                padding: const EdgeInsets.all(15),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: subject.accentColor.withValues(
                              alpha: context.isDark ? 0.2 : 0.11,
                            ),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            resource.type,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: accent,
                            ),
                          ),
                        ),
                        const Spacer(),
                        Text(
                          resource.durationLabel,
                          style: context.textStyles.labelSmall,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      resource.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.textStyles.titleSmall,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      resource.subtitle,
                      maxLines: 2,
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
        },
      ),
    );
  }
}

class _MinimalEmptyCard extends StatelessWidget {
  const _MinimalEmptyCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return ElevatedSurfaceCard(
      borderRadius: 22,
      padding: const EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: context.glass.cardMuted,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, size: 18, color: context.glass.textSecondary),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: context.textStyles.titleSmall),
                const SizedBox(height: 3),
                Text(subtitle, style: context.textStyles.bodySmall),
                if (actionLabel != null && onAction != null) ...[
                  const SizedBox(height: 10),
                  GestureDetector(
                    onTap: onAction,
                    child: Text(
                      actionLabel!,
                      style: context.textStyles.bodySmall?.copyWith(
                        color: context.colors.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
