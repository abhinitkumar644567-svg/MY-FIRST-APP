import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/constants/app_subjects.dart';
import '../../../core/l10n/app_strings.dart';
import '../../../core/l10n/locale_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/glass_surface.dart';
import '../../../core/widgets/press_scale.dart';
import '../../../models/mock_test_models.dart';
import '../../../models/study_models.dart';
import '../../../models/user_profile.dart';
import '../../../services/firestore_service.dart';
import '../../cuet/screens/cuet_hub_screen.dart';
import '../../simulations/screens/simulations_hub_screen.dart';
import 'notes_screen.dart';
import 'subject_detail_screen.dart';

class StudyScreen extends StatelessWidget {
  const StudyScreen({super.key, required this.profile});

  final UserProfile profile;

  @override
  Widget build(BuildContext context) {
    final firestore = context.read<FirestoreService>();
    final l10n = context.l10n;
    final bottomClearance =
        MediaQuery.paddingOf(context).bottom + AppConstants.bottomNavContentClearance;

    return StreamBuilder<Map<String, SubjectProgress>>(
      stream: firestore.streamSubjectProgress(profile.uid),
      builder: (context, snapshot) {
        final progressMap = snapshot.data ?? const {};

        return SafeArea(
          bottom: false,
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: AppConstants.maxContentWidth,
              ),
              child: ListView(
                physics: const BouncingScrollPhysics(),
                padding: EdgeInsets.fromLTRB(20, 14, 20, bottomClearance),
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              l10n.t('study.title', 'Study'),
                              style: context.textStyles.displayMedium,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              l10n.t(
                                'study.subtitle',
                                'Subjects, chapter tracking & personal notes.',
                              ),
                              style: context.textStyles.bodyMedium,
                            ),
                          ],
                        ),
                      ),
                      PressScale(
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => NotesScreen(uid: profile.uid),
                            ),
                          );
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: context.glass.accentSoft,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                CupertinoIcons.square_pencil,
                                size: 16,
                                color: context.colors.primary,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                l10n.t('study.notes', 'Notes'),
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: context.colors.primary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  PressScale(
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const SimulationsHubScreen(),
                        ),
                      );
                    },
                    child: GlassSurface(
                      borderRadius: 22,
                      padding: const EdgeInsets.all(16),
                      child: Row(
                        children: [
                          Container(
                            width: 46,
                            height: 46,
                            decoration: BoxDecoration(
                              color: context.glass.accentSoft,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Icon(
                              CupertinoIcons.lab_flask_solid,
                              size: 22,
                              color: context.colors.primary,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  l10n.t(
                                    'study.interactiveLabs',
                                    'Interactive Labs',
                                  ),
                                  style: context.textStyles.titleMedium,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  l10n.t(
                                    'study.interactiveLabsSub',
                                    'Simulations & step-by-step derivations',
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: context.textStyles.bodySmall,
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            CupertinoIcons.chevron_right,
                            size: 16,
                            color: context.glass.textTertiary,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  PressScale(
                    key: const ValueKey('study_cuet_test_card'),
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => CuetHubScreen(uid: profile.uid),
                        ),
                      );
                    },
                    child: GlassSurface(
                      borderRadius: 22,
                      padding: const EdgeInsets.all(16),
                      child: Row(
                        children: [
                          Container(
                            width: 46,
                            height: 46,
                            decoration: BoxDecoration(
                              color: const Color(0xFF7C3AED).withValues(
                                alpha: context.isDark ? 0.24 : 0.12,
                              ),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: const Icon(
                              CupertinoIcons.folder_fill,
                              size: 22,
                              color: Color(0xFF7C3AED),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'CUET टेस्ट',
                                  style: context.textStyles.titleMedium,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  l10n.t(
                                    'study.cuetTestsSub',
                                    '6 subjects · 60-min mock tests',
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: context.textStyles.bodySmall,
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            CupertinoIcons.chevron_right,
                            size: 16,
                            color: context.glass.textTertiary,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  PressScale(
                    key: const ValueKey('study_class12_test_card'),
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => CuetHubScreen(
                            uid: profile.uid,
                            examType: TestExamType.class12,
                          ),
                        ),
                      );
                    },
                    child: GlassSurface(
                      borderRadius: 22,
                      padding: const EdgeInsets.all(16),
                      child: Row(
                        children: [
                          Container(
                            width: 46,
                            height: 46,
                            decoration: BoxDecoration(
                              color: const Color(0xFF0284C7).withValues(
                                alpha: context.isDark ? 0.24 : 0.12,
                              ),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: const Icon(
                              CupertinoIcons.book_fill,
                              size: 22,
                              color: Color(0xFF0284C7),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  l10n.t(
                                    'study.class12Tests',
                                    'Class 12th Tests',
                                  ),
                                  style: context.textStyles.titleMedium,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  l10n.t(
                                    'study.class12TestsSub',
                                    '6 subjects · 60-min mock tests',
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: context.textStyles.bodySmall,
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            CupertinoIcons.chevron_right,
                            size: 16,
                            color: context.glass.textTertiary,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  ...AppSubjects.all.map((subject) {
                    final progress = progressMap[subject.id];
                    final completed = progress?.completedChapters ?? 0;
                    final total =
                        progress?.totalChapters ?? subject.totalChapters;
                    final ratio = progress?.ratio ?? 0.0;
                    final accent = context.isDark
                        ? Color.lerp(subject.accentColor, Colors.white, 0.2)!
                        : subject.accentColor;

                    return Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: PressScale(
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => SubjectDetailScreen(
                                uid: profile.uid,
                                subject: subject,
                              ),
                            ),
                          );
                        },
                        child: ElevatedSurfaceCard(
                          borderRadius: 22,
                          padding: const EdgeInsets.all(16),
                          child: Row(
                            children: [
                              Container(
                                width: 48,
                                height: 48,
                                decoration: BoxDecoration(
                                  color: subject.accentColor.withValues(
                                    alpha: context.isDark ? 0.2 : 0.11,
                                  ),
                                  borderRadius: BorderRadius.circular(15),
                                ),
                                child: Icon(
                                  subject.icon,
                                  size: 22,
                                  color: accent,
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            AppStrings.subjectName(
                                              subject.id,
                                              l10n.languageCode,
                                              subject.name,
                                            ),
                                            style: context.textStyles.titleMedium,
                                          ),
                                        ),
                                        Text(
                                          '${(ratio * 100).round()}%',
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                            color: accent,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      AppStrings.subjectTagline(
                                        subject.id,
                                        l10n.languageCode,
                                        subject.tagline,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: context.textStyles.bodySmall,
                                    ),
                                    const SizedBox(height: 9),
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(6),
                                      child: LinearProgressIndicator(
                                        value: ratio,
                                        minHeight: 5,
                                        backgroundColor: context.glass.cardMuted,
                                        valueColor: AlwaysStoppedAnimation<Color>(
                                          accent,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 5),
                                    Text(
                                      l10n.t(
                                        'study.chaptersCompleted',
                                        '$completed of $total chapters completed',
                                        params: {
                                          'done': '$completed',
                                          'total': '$total',
                                        },
                                      ),
                                      style: context.textStyles.labelSmall,
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Icon(
                                CupertinoIcons.chevron_right,
                                size: 16,
                                color: context.glass.textTertiary,
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
