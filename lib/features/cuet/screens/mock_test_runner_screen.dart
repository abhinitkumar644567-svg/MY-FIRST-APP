import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/app_notifier.dart';
import '../../../core/widgets/glass_surface.dart';
import '../../../core/widgets/press_scale.dart';
import '../../../core/widgets/primary_button.dart';
import '../../../models/mock_test_models.dart';
import '../../../services/cuet_mock_test_repository.dart';
import '../../../services/firestore_service.dart';
import '../../../services/points_queue_service.dart';

/// Modern Mock Test Runner with fixed 60-minute (3600s) countdown timer,
/// question palette/navigator, clear option cards, submit confirmation,
/// auto-submit at 00:00, full post-submit review screen, daily time tracking,
/// and duplicate-guarded +50 Leaderboard points award.
class MockTestRunnerScreen extends StatefulWidget {
  const MockTestRunnerScreen({
    super.key,
    required this.uid,
    required this.test,
    this.initialDurationSeconds = MockTestDefinition.fixedDurationSeconds,
    this.pointsQueue = const PointsQueueService(),
    this.repository,
  });

  final String uid;
  final MockTestDefinition test;
  final int initialDurationSeconds;
  final PointsQueueService pointsQueue;
  final CuetMockTestRepository? repository;

  @override
  State<MockTestRunnerScreen> createState() => _MockTestRunnerScreenState();
}

class _MockTestRunnerScreenState extends State<MockTestRunnerScreen> {
  final Map<String, int> _answers = {};
  final Set<String> _markedForReview = {};
  late int _remainingSeconds;
  late final int _totalDurationSeconds;
  late final String _attemptId;
  late final CuetMockTestRepository _repo;

  int _currentIndex = 0;
  Timer? _timer;
  bool _submitting = false;
  MockTestResultSummary? _result;

  @override
  void initState() {
    super.initState();
    _totalDurationSeconds = widget.initialDurationSeconds > 0
        ? widget.initialDurationSeconds
        : MockTestDefinition.fixedDurationSeconds;
    _remainingSeconds = _totalDurationSeconds;
    _attemptId = '${widget.test.id}_${DateTime.now().millisecondsSinceEpoch}';
    _repo = widget.repository ?? CuetMockTestRepository();
    _startTimer();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _result != null || _submitting) return;
      if (_remainingSeconds <= 1) {
        setState(() => _remainingSeconds = 0);
        unawaited(_finalizeSubmission(autoSubmitted: true));
      } else {
        setState(() => _remainingSeconds--);
      }
    });
  }

  int get _elapsedSeconds =>
      (_totalDurationSeconds - _remainingSeconds).clamp(0, _totalDurationSeconds);

  String _formatTimer(int seconds) {
    final s = seconds.clamp(0, 86400);
    final hrs = s ~/ 3600;
    final mins = (s % 3600) ~/ 60;
    final secs = s % 60;
    if (hrs > 0) {
      return '${hrs.toString().padLeft(2, '0')}:${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
    }
    return '${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
  }

  Future<void> _confirmAndSubmit() async {
    if (_submitting || _result != null) return;
    final total = widget.test.questions.length;
    final answered = _answers.length;
    final unanswered = (total - answered).clamp(0, total);
    final marked = _markedForReview.length;

    final ok = await showDialog<bool>(
      context: context,
      builder: (dlgCtx) => AlertDialog(
        title: const Text('Submit Mock Test?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _SummaryStatRow(label: 'Answered', value: '$answered / $total'),
            const SizedBox(height: 6),
            _SummaryStatRow(label: 'Unanswered', value: '$unanswered'),
            const SizedBox(height: 6),
            _SummaryStatRow(label: 'Marked for review', value: '$marked'),
            const SizedBox(height: 6),
            _SummaryStatRow(
              label: 'Time remaining',
              value: _formatTimer(_remainingSeconds),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dlgCtx).pop(false),
            child: const Text('Keep Reviewing'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dlgCtx).pop(true),
            child: const Text('Submit Test'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      await _finalizeSubmission(autoSubmitted: false);
    }
  }

  Future<void> _finalizeSubmission({required bool autoSubmitted}) async {
    if (_submitting || _result != null) return;
    _timer?.cancel();
    setState(() => _submitting = true);

    final questions = widget.test.questions;
    var correct = 0;
    var wrong = 0;
    var unanswered = 0;
    var score = 0.0;
    var maxScore = 0;

    for (final q in questions) {
      maxScore += q.marks;
      final picked = _answers[q.id];
      if (picked == null) {
        unanswered++;
        continue;
      }
      if (q.hasAnswerKey) {
        if (picked == q.correctIndex) {
          correct++;
          score += q.marks;
        } else {
          wrong++;
          score -= q.negativeMarks;
        }
      }
    }

    final accuracy = questions.isEmpty ? 0.0 : (correct / questions.length) * 100;
    final elapsed = _elapsedSeconds;

    FirestoreService? firestore;
    try {
      firestore = context.read<FirestoreService>();
    } catch (_) {}

    final awarded = await widget.pointsQueue.recordMockTestAndEnqueuePoints(
      uid: widget.uid,
      testId: widget.test.id,
      attemptId: _attemptId,
      title: widget.test.title,
      subjectId: widget.test.subjectId,
      correctCount: correct,
      totalQuestions: questions.length,
      timeSpentSeconds: elapsed,
      firestore: firestore,
    );

    final summary = MockTestResultSummary(
      attemptId: _attemptId,
      testId: widget.test.id,
      title: widget.test.title,
      subjectId: widget.test.subjectId,
      correctCount: correct,
      wrongCount: wrong,
      unansweredCount: unanswered,
      totalQuestions: questions.length,
      score: score,
      maxScore: maxScore,
      accuracyPercent: accuracy,
      timeSpentSeconds: elapsed,
      pointsAwarded: awarded ? PointsQueueService.mockTestCompleteBonus : 0,
      alreadyClaimed: !awarded,
      autoSubmitted: autoSubmitted,
      completedAt: DateTime.now(),
      answers: Map<String, int>.from(_answers),
    );

    await _repo.saveResult(widget.uid, summary);

    if (!mounted) return;
    setState(() {
      _submitting = false;
      _result = summary;
    });

    if (autoSubmitted) {
      AppNotifier.showOnce(
        context,
        key: 'mock_test_auto_submitted_${widget.test.id}',
        message: 'Time is up — your mock test was submitted automatically.',
        duration: AppNotifier.actionDuration,
      );
    }
  }

  Future<bool> _confirmExit() async {
    if (_result != null) return true;
    final leave = await showDialog<bool>(
      context: context,
      builder: (dlgCtx) => AlertDialog(
        title: const Text('Leave mock test?'),
        content: const Text(
          'Your active timer and answers will not be submitted if you exit now.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dlgCtx).pop(false),
            child: const Text('Stay'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dlgCtx).pop(true),
            child: Text(
              'Exit',
              style: TextStyle(color: dlgCtx.colors.error),
            ),
          ),
        ],
      ),
    );
    return leave ?? false;
  }

  void _openPaletteSheet() {
    final questions = widget.test.questions;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetCtx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 26),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Question Navigator',
              style: sheetCtx.textStyles.headlineMedium,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 6,
              children: [
                _LegendDot(
                  color: sheetCtx.colors.primary,
                  label: 'Answered (${_answers.length})',
                ),
                _LegendDot(
                  color: const Color(0xFFD97706),
                  label: 'Review (${_markedForReview.length})',
                ),
                _LegendDot(
                  color: sheetCtx.glass.cardMuted,
                  label:
                      'Left (${(questions.length - _answers.length).clamp(0, questions.length)})',
                ),
              ],
            ),
            const SizedBox(height: 16),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 340),
              child: GridView.builder(
                shrinkWrap: true,
                itemCount: questions.length,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 6,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                ),
                itemBuilder: (_, idx) {
                  final q = questions[idx];
                  final answered = _answers.containsKey(q.id);
                  final marked = _markedForReview.contains(q.id);
                  final isCurrent = idx == _currentIndex;

                  Color bg = sheetCtx.glass.cardMuted;
                  Color fg = sheetCtx.colors.onSurface;
                  if (marked) {
                    bg = const Color(0xFFD97706);
                    fg = Colors.white;
                  } else if (answered) {
                    bg = sheetCtx.colors.primary;
                    fg = Colors.white;
                  }

                  return InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () {
                      Navigator.of(sheetCtx).pop();
                      setState(() => _currentIndex = idx);
                    },
                    child: Container(
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: bg,
                        borderRadius: BorderRadius.circular(12),
                        border: isCurrent
                            ? Border.all(
                                color: sheetCtx.colors.onSurface,
                                width: 2,
                              )
                            : null,
                      ),
                      child: Text(
                        '${idx + 1}',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                          color: fg,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    return PopScope(
      canPop: result != null,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final leave = await _confirmExit();
        if (leave && context.mounted) {
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: AmbientBackdrop(
          child: SafeArea(
            child: result != null
                ? _buildReviewScreen(context, result)
                : _buildExamScreen(context),
          ),
        ),
      ),
    );
  }

  Widget _buildExamScreen(BuildContext context) {
    final questions = widget.test.questions;
    if (questions.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ElevatedSurfaceCard(
            borderRadius: 22,
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'No questions found in this test.',
                  style: context.textStyles.titleMedium,
                ),
                const SizedBox(height: 12),
                PrimaryButton(
                  label: 'Go Back',
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final current = questions[_currentIndex];
    final selectedOption = _answers[current.id];
    final isMarked = _markedForReview.contains(current.id);
    final progress = (_answers.length / questions.length).clamp(0.0, 1.0);
    final isUrgent = _remainingSeconds <= 120;
    final isWarning = !isUrgent && _remainingSeconds <= 600;
    final timerColor = isUrgent
        ? const Color(0xFFDC2626)
        : isWarning
            ? const Color(0xFFD97706)
            : context.colors.primary;

    return Column(
      children: [
        // Sticky Top Header
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 14, 6),
          child: Row(
            children: [
              IconButton(
                onPressed: () async {
                  if (await _confirmExit() && context.mounted) {
                    Navigator.of(context).pop();
                  }
                },
                icon: const Icon(CupertinoIcons.chevron_back),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.test.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.textStyles.titleMedium,
                    ),
                    Text(
                      'Q ${_currentIndex + 1} of ${questions.length} · ${_answers.length} answered',
                      style: context.textStyles.labelSmall,
                    ),
                  ],
                ),
              ),
              Container(
                key: const ValueKey('mock_test_timer'),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: timerColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: timerColor.withValues(alpha: 0.35)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(CupertinoIcons.timer, size: 14, color: timerColor),
                    const SizedBox(width: 4),
                    Text(
                      _formatTimer(_remainingSeconds),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: timerColor,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              IconButton(
                tooltip: 'Question palette',
                onPressed: _openPaletteSheet,
                icon: const Icon(CupertinoIcons.square_grid_2x2),
              ),
            ],
          ),
        ),
        // Progress Bar
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 5,
              backgroundColor: context.glass.cardMuted,
              valueColor: AlwaysStoppedAnimation<Color>(context.colors.primary),
            ),
          ),
        ),
        const SizedBox(height: 10),
        // Horizontal quick question strip
        SizedBox(
          height: 36,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 18),
            itemCount: questions.length,
            separatorBuilder: (_, _) => const SizedBox(width: 6),
            itemBuilder: (_, idx) {
              final q = questions[idx];
              final answered = _answers.containsKey(q.id);
              final marked = _markedForReview.contains(q.id);
              final active = idx == _currentIndex;

              Color bg = context.glass.cardSurface;
              Color fg = context.colors.onSurface;
              if (marked) {
                bg = const Color(0xFFD97706);
                fg = Colors.white;
              } else if (answered) {
                bg = context.colors.primary;
                fg = Colors.white;
              }

              return GestureDetector(
                onTap: () => setState(() => _currentIndex = idx),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  width: 34,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: active
                          ? context.colors.onSurface
                          : context.glass.cardBorder,
                      width: active ? 1.8 : 1.0,
                    ),
                  ),
                  child: Text(
                    '${idx + 1}',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: fg,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 12),
        // Question Body
        Expanded(
          child: ListView(
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 20),
            children: [
              ElevatedSurfaceCard(
                borderRadius: 24,
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: context.glass.accentSoft,
                            borderRadius: BorderRadius.circular(9),
                          ),
                          child: Text(
                            'Question ${_currentIndex + 1}',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: context.colors.primary,
                            ),
                          ),
                        ),
                        const Spacer(),
                        if (current.marks > 0)
                          Text(
                            '+${current.marks} / -${current.negativeMarks % 1 == 0 ? current.negativeMarks.toInt() : current.negativeMarks}',
                            style: context.textStyles.labelSmall,
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text(
                      current.prompt,
                      style: context.textStyles.titleMedium?.copyWith(
                        height: 1.45,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              ...List.generate(current.options.length, (optIdx) {
                final letter = String.fromCharCode(65 + optIdx);
                final isSelected = selectedOption == optIdx;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: PressScale(
                    onTap: () {
                      setState(() {
                        _answers[current.id] = optIdx;
                      });
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? context.glass.accentSoft
                            : context.glass.cardSurface,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: isSelected
                              ? context.colors.primary
                              : context.glass.cardBorder,
                          width: isSelected ? 1.8 : 1.0,
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 32,
                            height: 32,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? context.colors.primary
                                  : context.glass.cardMuted,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              letter,
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 13,
                                color: isSelected
                                    ? Colors.white
                                    : context.colors.onSurface,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              current.options[optIdx],
                              style: context.textStyles.bodyMedium?.copyWith(
                                color: context.colors.onSurface,
                                fontWeight: isSelected
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }),
              const SizedBox(height: 6),
              Wrap(
                spacing: 10,
                children: [
                  TextButton.icon(
                    onPressed: () {
                      setState(() {
                        if (isMarked) {
                          _markedForReview.remove(current.id);
                        } else {
                          _markedForReview.add(current.id);
                        }
                      });
                    },
                    icon: Icon(
                      isMarked
                          ? CupertinoIcons.bookmark_fill
                          : CupertinoIcons.bookmark,
                      size: 16,
                      color: isMarked ? const Color(0xFFD97706) : null,
                    ),
                    label: Text(
                      isMarked ? 'Marked for Review' : 'Mark for Review',
                    ),
                  ),
                  if (selectedOption != null)
                    TextButton.icon(
                      onPressed: () {
                        setState(() => _answers.remove(current.id));
                      },
                      icon: const Icon(CupertinoIcons.clear_circled, size: 16),
                      label: const Text('Clear'),
                    ),
                ],
              ),
            ],
          ),
        ),
        // Bottom Navigation Bar
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
          child: GlassSurface(
            borderRadius: 22,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                OutlinedButton(
                  onPressed: _currentIndex > 0
                      ? () => setState(() => _currentIndex--)
                      : null,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: const Text('Prev'),
                ),
                const SizedBox(width: 10),
                if (_currentIndex < questions.length - 1)
                  Expanded(
                    child: FilledButton(
                      onPressed: () => setState(() => _currentIndex++),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 44),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: const Text('Next'),
                    ),
                  )
                else
                  Expanded(
                    child: FilledButton(
                      onPressed: _submitting ? null : _confirmAndSubmit,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 44),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: Text(_submitting ? 'Submitting...' : 'Submit'),
                    ),
                  ),
                const SizedBox(width: 10),
                if (_currentIndex < questions.length - 1)
                  TextButton(
                    onPressed: _submitting ? null : _confirmAndSubmit,
                    child: const Text('Finish'),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildReviewScreen(
    BuildContext context,
    MockTestResultSummary result,
  ) {
    final questions = widget.test.questions;
    final hasAnyKeys = questions.any((q) => q.hasAnswerKey);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 16, 6),
          child: Row(
            children: [
              IconButton(
                onPressed: () => Navigator.of(context).pop(result),
                icon: const Icon(CupertinoIcons.chevron_back),
              ),
              Expanded(
                child: Text(
                  'Test Review',
                  style: context.textStyles.headlineMedium,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(18, 6, 18, 28),
            children: [
              GlassSurface(
                borderRadius: 24,
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    Icon(
                      CupertinoIcons.checkmark_seal_fill,
                      size: 42,
                      color: context.colors.primary,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      result.title,
                      textAlign: TextAlign.center,
                      style: context.textStyles.titleLarge,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      result.autoSubmitted
                          ? 'Auto-submitted when the 60-min timer ended'
                          : 'Submitted in ${DailyActivityLog.formatDuration(result.timeSpentSeconds)}',
                      style: context.textStyles.bodySmall,
                    ),
                    const SizedBox(height: 16),
                    if (result.pointsAwarded > 0)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF059669).withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '+${result.pointsAwarded} Leaderboard Points Added',
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF059669),
                          ),
                        ),
                      )
                    else
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: context.glass.cardMuted,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          'Points already claimed for this test',
                          style: context.textStyles.labelSmall,
                        ),
                      ),
                    const SizedBox(height: 18),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        _ResultMetric(
                          label: hasAnyKeys ? 'Score' : 'Answered',
                          value: hasAnyKeys
                              ? '${result.score % 1 == 0 ? result.score.toInt() : result.score.toStringAsFixed(1)}/${result.maxScore}'
                              : '${result.totalQuestions - result.unansweredCount}/${result.totalQuestions}',
                        ),
                        _ResultMetric(
                          label: 'Accuracy',
                          value: hasAnyKeys
                              ? '${result.accuracyPercent.round()}%'
                              : '—',
                        ),
                        _ResultMetric(
                          label: 'Time',
                          value: DailyActivityLog.formatDuration(
                            result.timeSpentSeconds,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        _ResultPill(
                          label: 'Correct',
                          value: '${result.correctCount}',
                          color: const Color(0xFF059669),
                        ),
                        _ResultPill(
                          label: 'Wrong',
                          value: '${result.wrongCount}',
                          color: const Color(0xFFDC2626),
                        ),
                        _ResultPill(
                          label: 'Skipped',
                          value: '${result.unansweredCount}',
                          color: context.glass.textSecondary,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Text(
                'Answer Review',
                style: context.textStyles.titleMedium,
              ),
              const SizedBox(height: 10),
              ...List.generate(questions.length, (i) {
                final q = questions[i];
                final picked = result.answers[q.id];
                final isCorrect =
                    q.hasAnswerKey && picked != null && picked == q.correctIndex;
                final isWrong =
                    q.hasAnswerKey && picked != null && picked != q.correctIndex;

                final statusColor = isCorrect
                    ? const Color(0xFF059669)
                    : isWrong
                        ? const Color(0xFFDC2626)
                        : context.glass.textSecondary;

                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: ElevatedSurfaceCard(
                    borderRadius: 20,
                    padding: const EdgeInsets.all(15),
                    borderColor: q.hasAnswerKey && picked != null
                        ? statusColor.withValues(alpha: 0.4)
                        : null,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              'Q${i + 1}',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                color: statusColor,
                              ),
                            ),
                            const Spacer(),
                            Text(
                              picked == null
                                  ? 'Skipped'
                                  : isCorrect
                                      ? 'Correct'
                                      : isWrong
                                          ? 'Wrong'
                                          : 'Recorded',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: statusColor,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          q.prompt,
                          style: context.textStyles.titleSmall?.copyWith(
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: 8),
                        if (picked != null && picked < q.options.length)
                          Text(
                            'Your answer: ${String.fromCharCode(65 + picked)}. ${q.options[picked]}',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: isWrong
                                  ? const Color(0xFFDC2626)
                                  : context.colors.onSurface,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        if (q.hasAnswerKey)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              'Correct answer: ${String.fromCharCode(65 + q.correctIndex!)}. ${q.options[q.correctIndex!]}',
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: Color(0xFF059669),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        if (q.explanation != null &&
                            q.explanation!.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: context.glass.cardMuted,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              q.explanation!,
                              style: context.textStyles.bodySmall,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              }),
              const SizedBox(height: 8),
              PrimaryButton(
                label: 'Done',
                onPressed: () => Navigator.of(context).pop(result),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SummaryStatRow extends StatelessWidget {
  const _SummaryStatRow({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: Text(label, style: context.textStyles.bodySmall)),
        Text(value, style: context.textStyles.titleSmall),
      ],
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(4),
          ),
        ),
        const SizedBox(width: 5),
        Text(label, style: context.textStyles.labelSmall),
      ],
    );
  }
}

class _ResultMetric extends StatelessWidget {
  const _ResultMetric({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          value,
          style: context.textStyles.headlineMedium?.copyWith(
            color: context.colors.primary,
          ),
        ),
        const SizedBox(height: 2),
        Text(label, style: context.textStyles.labelSmall),
      ],
    );
  }
}

class _ResultPill extends StatelessWidget {
  const _ResultPill({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          value,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
        Text(label, style: context.textStyles.labelSmall),
      ],
    );
  }
}
