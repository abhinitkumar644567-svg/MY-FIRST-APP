import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/constants/app_subjects.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/glass_surface.dart';
import '../../../core/widgets/press_scale.dart';
import '../../../core/widgets/shimmer_skeleton.dart';
import '../../../models/study_models.dart';
import '../../../models/user_profile.dart';
import '../../../services/cuet_mock_test_repository.dart';
import '../../../services/firestore_service.dart';
import '../../cuet/screens/mock_test_runner_screen.dart';
import '../../../models/mock_test_models.dart';
import 'test_detail_screen.dart';

class TestsScreen extends StatefulWidget {
  const TestsScreen({super.key, required this.profile});

  final UserProfile profile;

  @override
  State<TestsScreen> createState() => _TestsScreenState();
}

class _TestsScreenState extends State<TestsScreen> {
  int _selectedSegment = 0; // 0 = All, 1 = Upcoming, 2 = History

  @override
  Widget build(BuildContext context) {
    final firestore = context.read<FirestoreService>();
    final bottomClearance =
        MediaQuery.paddingOf(context).bottom + AppConstants.bottomNavContentClearance;

    return SafeArea(
      bottom: false,
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: AppConstants.maxContentWidth,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Tests', style: context.textStyles.displayMedium),
                const SizedBox(height: 4),
                Text(
                  'Assessments, mock exams, and recorded results.',
                  style: context.textStyles.bodyMedium,
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: CupertinoSlidingSegmentedControl<int>(
                    groupValue: _selectedSegment,
                    backgroundColor: context.glass.cardMuted,
                    thumbColor: context.glass.cardSurface,
                    onValueChanged: (value) {
                      if (value != null) setState(() => _selectedSegment = value);
                    },
                    children: {
                      0: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Text(
                          'All Tests',
                          style: context.textStyles.labelMedium?.copyWith(
                            color: _selectedSegment == 0
                                ? context.colors.onSurface
                                : context.glass.textSecondary,
                          ),
                        ),
                      ),
                      1: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Text(
                          'Upcoming',
                          style: context.textStyles.labelMedium?.copyWith(
                            color: _selectedSegment == 1
                                ? context.colors.onSurface
                                : context.glass.textSecondary,
                          ),
                        ),
                      ),
                      2: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Text(
                          'History',
                          style: context.textStyles.labelMedium?.copyWith(
                            color: _selectedSegment == 2
                                ? context.colors.onSurface
                                : context.glass.textSecondary,
                          ),
                        ),
                      ),
                    },
                  ),
                ),
                const SizedBox(height: 16),
                Expanded(
                  child: _selectedSegment == 2
                      ? _AttemptsList(
                          uid: widget.profile.uid,
                          firestore: firestore,
                          bottomClearance: bottomClearance,
                        )
                      : _TestsList(
                          uid: widget.profile.uid,
                          trackKey: widget.profile.normalizedTrackKey,
                          firestore: firestore,
                          onlyUpcoming: _selectedSegment == 1,
                          bottomClearance: bottomClearance,
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TestsList extends StatelessWidget {
  const _TestsList({
    required this.uid,
    required this.trackKey,
    required this.firestore,
    required this.onlyUpcoming,
    required this.bottomClearance,
  });

  final String uid;
  final String trackKey;
  final FirestoreService firestore;
  final bool onlyUpcoming;
  final double bottomClearance;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<OnlineTest>>(
      stream: firestore.streamTests(track: trackKey),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return ListView(
            children: const [
              CardSkeleton(height: 108),
              SizedBox(height: 12),
              CardSkeleton(height: 108),
            ],
          );
        }

        final allTests = snapshot.data ?? const [];
        final tests = onlyUpcoming
            ? allTests.where((t) => t.isUpcoming).toList()
            : allTests;

        if (tests.isEmpty) {
          return ListView(
            padding: EdgeInsets.only(bottom: bottomClearance),
            children: [
              ElevatedSurfaceCard(
                borderRadius: 24,
                padding: const EdgeInsets.all(24),
                child: Column(
                  children: [
                    Icon(
                      CupertinoIcons.doc_checkmark,
                      size: 36,
                      color: context.glass.textTertiary,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      onlyUpcoming
                          ? 'No upcoming tests scheduled'
                          : 'No tests published yet',
                      style: context.textStyles.titleMedium,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'New assessments will appear here as soon as they are published.',
                      textAlign: TextAlign.center,
                      style: context.textStyles.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          );
        }

        return ListView.separated(
          physics: const BouncingScrollPhysics(),
          padding: EdgeInsets.only(bottom: bottomClearance),
          itemCount: tests.length,
          separatorBuilder: (_, _) => const SizedBox(height: 12),
          itemBuilder: (context, index) {
            final test = tests[index];
            final subject = AppSubjects.byId(test.subjectId);
            final accent = context.isDark
                ? Color.lerp(subject.accentColor, Colors.white, 0.2)!
                : subject.accentColor;

            return PressScale(
              onTap: () async {
                if (test.hasInlineQuestions) {
                  try {
                    final parsed = MockTestParser.parseDecoded(
                      {
                        'id': test.id,
                        'title': test.title,
                        'subjectId': test.subjectId,
                        'description': test.description,
                        'durationMinutes': test.durationMinutes,
                        'questions': test.rawQuestions,
                      },
                      fallbackSubjectId: test.subjectId,
                      fallbackTitle: test.title,
                      fallbackId: test.id,
                      slotNumber: test.order > 0 ? test.order : null,
                      source: 'firebase',
                    );
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => MockTestRunnerScreen(
                          uid: uid,
                          test: parsed,
                        ),
                      ),
                    );
                    return;
                  } catch (_) {
                    // Fall back to TestDetailScreen if question payload is malformed.
                  }
                } else if (test.isCuetSubcollectionTest) {
                  try {
                    final repo = CuetMockTestRepository();
                    final parsed = await repo.loadQuestionsForTest(
                      uid: uid,
                      summary: CuetTestSummary(
                        id: test.id,
                        title: test.title,
                        subjectId: test.subjectId,
                        chapter: test.chapter ?? '',
                        description: test.description,
                        exam: test.exam ?? 'CUET UG',
                        totalQuestions: test.questionCount,
                        order: test.order,
                        sourceCollection:
                            test.sourceCollection ?? 'cuetTests',
                      ),
                    );
                    if (!context.mounted) return;
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => MockTestRunnerScreen(
                          uid: uid,
                          test: parsed,
                          repository: repo,
                        ),
                      ),
                    );
                    return;
                  } catch (_) {
                    if (!context.mounted) return;
                  }
                }
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => TestDetailScreen(uid: uid, test: test),
                  ),
                );
              },
              child: ElevatedSurfaceCard(
                borderRadius: 22,
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            color: subject.accentColor.withValues(
                              alpha: context.isDark ? 0.2 : 0.11,
                            ),
                            borderRadius: BorderRadius.circular(13),
                          ),
                          child: Icon(subject.icon, size: 19, color: accent),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                test.title,
                                style: context.textStyles.titleMedium,
                              ),
                              Text(
                                '${subject.name} · ${test.difficulty}',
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
                    if (test.description.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(
                        test.description,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: context.textStyles.bodySmall,
                      ),
                    ],
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        _MetaPill(
                          icon: CupertinoIcons.clock,
                          text: '${test.durationMinutes} min',
                        ),
                        _MetaPill(
                          icon: CupertinoIcons.star,
                          text: '${test.totalMarks} marks',
                        ),
                        _MetaPill(
                          icon: CupertinoIcons.calendar,
                          text: DateFormat('MMM d, h:mm a')
                              .format(test.scheduledAt),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _AttemptsList extends StatelessWidget {
  const _AttemptsList({
    required this.uid,
    required this.firestore,
    required this.bottomClearance,
  });

  final String uid;
  final FirestoreService firestore;
  final double bottomClearance;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<TestAttempt>>(
      stream: firestore.streamTestAttempts(uid),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const CardSkeleton(height: 92);
        }

        final attempts = snapshot.data ?? const [];
        if (attempts.isEmpty) {
          return ListView(
            padding: EdgeInsets.only(bottom: bottomClearance),
            children: [
              ElevatedSurfaceCard(
                borderRadius: 24,
                padding: const EdgeInsets.all(24),
                child: Column(
                  children: [
                    Icon(
                      CupertinoIcons.chart_bar,
                      size: 36,
                      color: context.glass.textTertiary,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'No attempts recorded yet',
                      style: context.textStyles.titleMedium,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Complete an online test and your score breakdown will '
                      'be saved here automatically.',
                      textAlign: TextAlign.center,
                      style: context.textStyles.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          );
        }

        return ListView.separated(
          physics: const BouncingScrollPhysics(),
          padding: EdgeInsets.only(bottom: bottomClearance),
          itemCount: attempts.length,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (context, index) {
            final attempt = attempts[index];
            final pct = attempt.scorePercent.round();
            final scoreColor = pct >= 75
                ? context.glass.success
                : pct >= 50
                    ? context.glass.warning
                    : context.colors.error;

            return ElevatedSurfaceCard(
              borderRadius: 20,
              padding: const EdgeInsets.all(15),
              child: Row(
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: scoreColor.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(15),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      '$pct%',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                        color: scoreColor,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          attempt.title,
                          style: context.textStyles.titleSmall,
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${attempt.correctAnswers}/${attempt.totalQuestions} correct · ${DateFormat('MMM d, h:mm a').format(attempt.completedAt)}',
                          style: context.textStyles.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _MetaPill extends StatelessWidget {
  const _MetaPill({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: context.glass.cardMuted,
        borderRadius: BorderRadius.circular(9),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: context.glass.textSecondary),
          const SizedBox(width: 5),
          Text(
            text,
            style: context.textStyles.labelSmall?.copyWith(
              color: context.colors.onSurface,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}
