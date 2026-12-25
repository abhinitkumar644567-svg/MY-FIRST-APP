import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_subjects.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/app_notifier.dart';
import '../../../core/widgets/glass_surface.dart';
import '../../../core/widgets/primary_button.dart';
import '../../../models/study_models.dart';
import '../../../services/auth_service.dart';
import '../../../services/test_backend_service.dart';

/// Thin backend-only test runner:
/// - Fetches sanitized questions (no answer keys or explanations in APK).
/// - Submits `{ attemptId, subjectId, testId, responses }` to the backend.
/// - Displays only the server-verified result summary.
class TestDetailScreen extends StatefulWidget {
  const TestDetailScreen({
    super.key,
    required this.uid,
    required this.test,
  });

  final String uid;
  final OnlineTest test;

  @override
  State<TestDetailScreen> createState() => _TestDetailScreenState();
}

class _TestDetailScreenState extends State<TestDetailScreen> {
  final _backend = TestBackendService();
  final Map<String, int> _selectedAnswers = {};

  StartedTestSession? _session;
  TestAttemptResult? _result;
  Timer? _timer;
  int _elapsedSeconds = 0;
  bool _starting = false;
  bool _submitting = false;

  @override
  void dispose() {
    _timer?.cancel();
    _backend.dispose();
    super.dispose();
  }

  Future<void> _startTest() async {
    if (_starting || _session != null) return;
    setState(() => _starting = true);
    try {
      final token = await context.read<AuthService>().getIdToken();
      final session = await _backend.startAttempt(
        subjectId: widget.test.subjectId,
        testId: widget.test.id,
        idToken: token,
      );
      if (!mounted) return;
      setState(() {
        _session = session;
        _elapsedSeconds = 0;
      });
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() => _elapsedSeconds++);
        if (_elapsedSeconds >= session.durationMinutes * 60) {
          unawaited(_submitTest());
        }
      });
    } on TestBackendException catch (e) {
      if (mounted) {
        AppNotifier.showOnce(
          context,
          key: 'test_start_error',
          isError: true,
          message: e.message,
        );
      }
    } catch (e) {
      if (mounted) {
        AppNotifier.showOnce(
          context,
          key: 'test_start_error',
          isError: true,
          message: AppNotifier.sanitizeErrorMessage(
            e,
            fallback: 'Could not start this test right now.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  Future<void> _submitTest() async {
    final session = _session;
    if (session == null || _result != null || _submitting) return;
    _timer?.cancel();
    setState(() => _submitting = true);

    try {
      final token = await context.read<AuthService>().getIdToken();
      final result = await _backend.submitAttempt(
        attemptId: session.attemptId,
        subjectId: session.subjectId,
        testId: session.testId,
        responses: Map<String, int>.from(_selectedAnswers),
        idToken: token,
      );
      if (!mounted) return;
      setState(() => _result = result);
    } on TestBackendException catch (e) {
      if (mounted) {
        AppNotifier.showOnce(
          context,
          key: 'test_submit_error',
          isError: true,
          message: e.message,
        );
      }
    } catch (e) {
      if (mounted) {
        AppNotifier.showOnce(
          context,
          key: 'test_submit_error',
          isError: true,
          message: AppNotifier.sanitizeErrorMessage(
            e,
            fallback: 'Could not submit your answers right now.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  String _formatClock(int seconds) {
    final mins = (seconds ~/ 60).toString().padLeft(2, '0');
    final secs = (seconds % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  @override
  Widget build(BuildContext context) {
    final subject = AppSubjects.byId(widget.test.subjectId);
    final durationMins = _session?.durationMinutes ?? widget.test.durationMinutes;
    final remaining = (durationMins * 60 - _elapsedSeconds).clamp(0, 99999);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AmbientBackdrop(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 16, 8),
                child: Row(
                  children: [
                    IconButton(
                      icon: const Icon(CupertinoIcons.chevron_back),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                    Expanded(
                      child: Text(
                        widget.test.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.textStyles.titleMedium,
                      ),
                    ),
                    if (_session != null && _result == null)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: context.glass.cardSurface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: context.glass.cardBorder),
                        ),
                        child: Text(
                          _formatClock(remaining),
                          style: context.textStyles.labelMedium?.copyWith(
                            color: remaining < 60
                                ? context.colors.error
                                : context.colors.primary,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: _result != null
                    ? _buildResultView(context, _result!)
                    : _session != null
                        ? _buildQuestionsView(context, _session!)
                        : _buildOverviewView(context, subject),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildOverviewView(BuildContext context, SubjectDefinition subject) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        GlassSurface(
          borderRadius: 26,
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: subject.accentColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '${subject.name} · ${widget.test.difficulty}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: subject.accentColor,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(widget.test.title, style: context.textStyles.displayMedium),
              const SizedBox(height: 8),
              Text(
                widget.test.description.isNotEmpty
                    ? widget.test.description
                    : 'Timed assessment ready when you are.',
                style: context.textStyles.bodyMedium,
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  _StatTile(
                    label: 'Duration',
                    value: '${widget.test.durationMinutes} min',
                  ),
                  const SizedBox(width: 10),
                  _StatTile(
                    label: 'Marks',
                    value: '${widget.test.totalMarks}',
                  ),
                  const SizedBox(width: 10),
                  _StatTile(
                    label: 'Questions',
                    value: widget.test.questionCount > 0
                        ? '${widget.test.questionCount}'
                        : '—',
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        if (!widget.test.isActive)
          ElevatedSurfaceCard(
            borderRadius: 20,
            padding: const EdgeInsets.all(16),
            child: Text(
              'This assessment is currently closed.',
              style: context.textStyles.bodyMedium,
            ),
          )
        else
          PrimaryButton(
            label: 'Start Test',
            icon: CupertinoIcons.play_fill,
            isLoading: _starting,
            onPressed: _starting ? null : _startTest,
          ),
      ],
    );
  }

  Widget _buildQuestionsView(
    BuildContext context,
    StartedTestSession session,
  ) {
    final questions = session.questions;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      children: [
        ...List.generate(questions.length, (qIndex) {
          final q = questions[qIndex];
          final selected = _selectedAnswers[q.id];
          return Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: ElevatedSurfaceCard(
              borderRadius: 22,
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Question ${qIndex + 1} of ${questions.length}',
                    style: context.textStyles.labelSmall?.copyWith(
                      color: context.colors.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(q.prompt, style: context.textStyles.titleSmall),
                  const SizedBox(height: 12),
                  ...List.generate(q.options.length, (oIndex) {
                    final isSelected = selected == oIndex;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: _submitting
                            ? null
                            : () =>
                                setState(() => _selectedAnswers[q.id] = oIndex),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? context.glass.accentSoft
                                : context.glass.cardMuted,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: isSelected
                                  ? context.colors.primary
                                  : Colors.transparent,
                              width: 1.2,
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                isSelected
                                    ? CupertinoIcons.checkmark_circle_fill
                                    : CupertinoIcons.circle,
                                size: 18,
                                color: isSelected
                                    ? context.colors.primary
                                    : context.glass.textTertiary,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  q.options[oIndex],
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
                ],
              ),
            ),
          );
        }),
        const SizedBox(height: 8),
        PrimaryButton(
          label: 'Submit Test',
          isLoading: _submitting,
          onPressed: _submitting ? null : _submitTest,
        ),
      ],
    );
  }

  Widget _buildResultView(BuildContext context, TestAttemptResult result) {
    final pct = result.accuracyPercent.round();
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        GlassSurface(
          borderRadius: 28,
          padding: const EdgeInsets.all(26),
          child: Column(
            children: [
              Icon(
                CupertinoIcons.checkmark_seal_fill,
                size: 52,
                color: context.glass.success,
              ),
              const SizedBox(height: 14),
              Text('Result Ready', style: context.textStyles.headlineMedium),
              const SizedBox(height: 6),
              Text(
                'Your responses have been evaluated and saved.',
                style: context.textStyles.bodySmall,
              ),
              const SizedBox(height: 22),
              Text(
                '$pct%',
                style: context.textStyles.displayLarge?.copyWith(
                  fontSize: 48,
                  color: context.colors.primary,
                ),
              ),
              Text(
                '${result.correctAnswers} of ${result.totalQuestions} correct · ${_formatClock(result.durationSeconds)}',
                style: context.textStyles.bodyMedium,
              ),
              if (result.pointsAwarded > 0) ...[
                const SizedBox(height: 10),
                Text(
                  '+${result.pointsAwarded} points earned',
                  style: context.textStyles.labelMedium?.copyWith(
                    color: context.glass.success,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 22),
        PrimaryButton(
          label: 'Done',
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
        decoration: BoxDecoration(
          color: context.glass.cardMuted,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          children: [
            Text(value, style: context.textStyles.titleMedium),
            const SizedBox(height: 2),
            Text(label, style: context.textStyles.labelSmall),
          ],
        ),
      ),
    );
  }
}
