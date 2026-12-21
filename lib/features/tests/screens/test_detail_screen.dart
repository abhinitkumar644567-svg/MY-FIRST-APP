import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_subjects.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/glass_surface.dart';
import '../../../core/widgets/primary_button.dart';
import '../../../models/study_models.dart';
import '../../../services/firestore_service.dart';

/// Interactive test runner that records results directly into Firestore.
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
  final Map<int, int> _selectedAnswers = {};
  Timer? _timer;
  int _elapsedSeconds = 0;
  bool _started = false;
  bool _submitted = false;
  bool _saving = false;
  int _correctCount = 0;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _startTest() {
    setState(() {
      _started = true;
      _elapsedSeconds = 0;
    });
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _elapsedSeconds++);
      if (_elapsedSeconds >= widget.test.durationMinutes * 60) {
        _submitTest();
      }
    });
  }

  Future<void> _submitTest() async {
    if (_submitted || _saving) return;
    _timer?.cancel();
    var correct = 0;
    for (var i = 0; i < widget.test.questions.length; i++) {
      if (_selectedAnswers[i] == widget.test.questions[i].correctIndex) {
        correct++;
      }
    }

    setState(() {
      _saving = true;
      _correctCount = correct;
    });

    try {
      await context.read<FirestoreService>().saveTestAttempt(
            uid: widget.uid,
            test: widget.test,
            correctAnswers: correct,
            totalQuestions: widget.test.questions.length,
            durationSeconds: _elapsedSeconds,
          );
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
          _submitted = true;
        });
      }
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
    final remaining =
        (widget.test.durationMinutes * 60 - _elapsedSeconds).clamp(0, 99999);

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
                    if (_started && !_submitted)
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
                child: _submitted
                    ? _buildResultView(context)
                    : _started
                        ? _buildQuestionsView(context)
                        : _buildOverviewView(context, subject),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildOverviewView(BuildContext context, SubjectDefinition subject) {
    final hasQuestions = widget.test.questions.isNotEmpty;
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
                    : 'Timed assessment synchronized with Cloud Firestore.',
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
                    value: '${widget.test.questions.length}',
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        if (!hasQuestions)
          ElevatedSurfaceCard(
            borderRadius: 20,
            padding: const EdgeInsets.all(16),
            child: Text(
              'Questions have not been uploaded to this Firestore test document yet.',
              style: context.textStyles.bodyMedium,
            ),
          )
        else
          PrimaryButton(
            label: 'Start Test',
            icon: CupertinoIcons.play_fill,
            onPressed: _startTest,
          ),
      ],
    );
  }

  Widget _buildQuestionsView(BuildContext context) {
    final questions = widget.test.questions;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      children: [
        ...List.generate(questions.length, (qIndex) {
          final q = questions[qIndex];
          final selected = _selectedAnswers[qIndex];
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
                        onTap: () =>
                            setState(() => _selectedAnswers[qIndex] = oIndex),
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
          isLoading: _saving,
          onPressed: _submitTest,
        ),
      ],
    );
  }

  Widget _buildResultView(BuildContext context) {
    final total = widget.test.questions.length;
    final pct = total == 0 ? 0 : ((_correctCount / total) * 100).round();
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
              Text('Attempt Saved', style: context.textStyles.headlineMedium),
              const SizedBox(height: 6),
              Text(
                'Your result has been saved to Cloud Firestore.',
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
                '$_correctCount of $total correct · ${_formatClock(_elapsedSeconds)}',
                style: context.textStyles.bodyMedium,
              ),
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
