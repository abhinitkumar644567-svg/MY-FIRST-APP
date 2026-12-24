import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/glass_surface.dart';
import '../../../core/widgets/press_scale.dart';
import '../../../core/widgets/primary_button.dart';
import '../../../models/math_quiz_models.dart';
import '../../../models/user_profile.dart';
import '../../../services/firestore_service.dart';
import '../../../services/math_quiz_generator.dart';
import '../../../services/points_queue_service.dart';

enum _QuizPhase { setup, playing, summary }

/// Offline random Quick Math Test screen supporting +, -, *, /, and % (clean
/// division), selectable question count, timer tier (Short=10s, Medium=20s,
/// Hard=30s), instant score/accuracy/speed, local history, and +1 pt/correct
/// queued into the offline-first leaderboard queue.
class QuickMathTestScreen extends StatefulWidget {
  const QuickMathTestScreen({super.key, required this.profile});

  final UserProfile profile;

  @override
  State<QuickMathTestScreen> createState() => _QuickMathTestScreenState();
}

class _QuickMathTestScreenState extends State<QuickMathTestScreen> {
  final _generator = MathQuizGenerator();
  final _pointsQueue = const PointsQueueService();

  _QuizPhase _phase = _QuizPhase.setup;
  int _questionCount = 10;
  final Set<MathOp> _selectedOps = {
    MathOp.add,
    MathOp.sub,
    MathOp.mul,
    MathOp.div,
  };
  MathTimerTier _tier = MathTimerTier.short;

  List<MathQuestion> _questions = const [];
  List<MathQuizResult> _history = const [];
  int _currentIndex = 0;
  int _correctCount = 0;
  int _streak = 0;
  int _secondsLeft = 10;
  int? _pickedOption;
  bool _answered = false;
  DateTime? _startedAt;
  Timer? _timer;
  MathQuizResult? _lastResult;

  static const _counts = [5, 10, 15, 20, 25];

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _loadHistory() async {
    final hist = await _pointsQueue.loadMathHistory(widget.profile.uid);
    if (mounted) setState(() => _history = hist);
  }

  void _startQuiz() {
    final ops = _selectedOps.isEmpty ? MathOp.values.toSet() : _selectedOps;
    final generated = _generator.generate(
      count: _questionCount,
      operations: ops,
      tier: _tier,
    );
    setState(() {
      _questions = generated;
      _currentIndex = 0;
      _correctCount = 0;
      _streak = 0;
      _pickedOption = null;
      _answered = false;
      _startedAt = DateTime.now();
      _phase = _QuizPhase.playing;
    });
    _startQuestionTimer();
  }

  void _startQuestionTimer() {
    _timer?.cancel();
    _secondsLeft = _tier.secondsPerQuestion;
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      if (_secondsLeft <= 1) {
        t.cancel();
        _handleAnswer(null);
      } else {
        setState(() => _secondsLeft--);
      }
    });
  }

  void _handleAnswer(int? choice) {
    if (_answered) return;
    _timer?.cancel();
    final q = _questions[_currentIndex];
    final isCorrect = choice != null && choice == q.correctAnswer;

    setState(() {
      _answered = true;
      _pickedOption = choice;
      if (isCorrect) {
        _correctCount++;
        _streak++;
      } else {
        _streak = 0;
      }
    });

    Future<void>.delayed(const Duration(milliseconds: 520), () {
      if (!mounted || _phase != _QuizPhase.playing) return;
      if (_currentIndex + 1 < _questions.length) {
        setState(() {
          _currentIndex++;
          _answered = false;
          _pickedOption = null;
        });
        _startQuestionTimer();
      } else {
        _finishQuiz();
      }
    });
  }

  Future<void> _finishQuiz() async {
    _timer?.cancel();
    final elapsedSec = _startedAt == null
        ? 0.0
        : DateTime.now().difference(_startedAt!).inMilliseconds / 1000.0;
    final opsLabel = (_selectedOps.isEmpty ? MathOp.values : _selectedOps)
        .map((o) => o.symbol)
        .join(' ');

    final result = MathQuizResult(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      correctCount: _correctCount,
      totalQuestions: _questions.length,
      totalSeconds: elapsedSec.clamp(0.5, 3600.0),
      timerTierLabel: _tier.label,
      operationsLabel: opsLabel,
      completedAt: DateTime.now(),
    );

    // Offline-first save + queue +1 pt per correct answer
    await _pointsQueue.saveMathResultAndEnqueuePoints(
      uid: widget.profile.uid,
      result: result,
    );
    final updatedHistory =
        await _pointsQueue.loadMathHistory(widget.profile.uid);

    // Best-effort background sync if online
    if (mounted) {
      final firestore = context.read<FirestoreService>();
      unawaited(
        _pointsQueue
            .flushQueue(profile: widget.profile, firestore: firestore)
            .catchError((_) => 0),
      );
      setState(() {
        _lastResult = result;
        _history = updatedHistory;
        _phase = _QuizPhase.summary;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AmbientBackdrop(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 20, 4),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: () {
                        _timer?.cancel();
                        Navigator.of(context).pop();
                      },
                      icon: const Icon(CupertinoIcons.chevron_back),
                    ),
                    Expanded(
                      child: Text(
                        'Quick Math Test',
                        style: context.textStyles.headlineMedium,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: context.glass.accentSoft,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        'OFFLINE',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          color: context.colors.primary,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: switch (_phase) {
                  _QuizPhase.setup => _buildSetupView(context),
                  _QuizPhase.playing => _buildQuizView(context),
                  _QuizPhase.summary => _buildSummaryView(context),
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSetupView(BuildContext context) {
    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
      children: [
        GlassSurface(
          borderRadius: 26,
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Configure Your Sprint',
                style: context.textStyles.titleLarge,
              ),
              const SizedBox(height: 4),
              Text(
                'Instant random questions · Clean division · +1 Leaderboard pt per correct answer.',
                style: context.textStyles.bodySmall,
              ),
              const SizedBox(height: 18),
              Text('Questions', style: context.textStyles.labelMedium),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _counts.map((c) {
                  final selected = c == _questionCount;
                  return ChoiceChip(
                    label: Text('$c Qs'),
                    selected: selected,
                    showCheckmark: false,
                    onSelected: (_) => setState(() => _questionCount = c),
                    selectedColor: context.colors.primary,
                    labelStyle: TextStyle(
                      fontWeight: FontWeight.w700,
                      color:
                          selected ? Colors.white : context.colors.onSurface,
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 18),
              Text('Operations', style: context.textStyles.labelMedium),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: MathOp.values.map((op) {
                  final selected = _selectedOps.contains(op);
                  return FilterChip(
                    label: Text('${op.symbol}  ${op.label}'),
                    selected: selected,
                    showCheckmark: false,
                    onSelected: (val) {
                      setState(() {
                        if (val) {
                          _selectedOps.add(op);
                        } else if (_selectedOps.length > 1) {
                          _selectedOps.remove(op);
                        }
                      });
                    },
                    selectedColor: context.colors.primary,
                    labelStyle: TextStyle(
                      fontWeight: FontWeight.w600,
                      color:
                          selected ? Colors.white : context.colors.onSurface,
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 18),
              Text(
                'Timer Tier (per question)',
                style: context.textStyles.labelMedium,
              ),
              const SizedBox(height: 8),
              Row(
                children: MathTimerTier.values.map((t) {
                  final selected = _tier == t;
                  return Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(
                        right: t == MathTimerTier.hard ? 0 : 8,
                      ),
                      child: PressScale(
                        onTap: () => setState(() => _tier = t),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          decoration: BoxDecoration(
                            color: selected
                                ? context.colors.primary
                                : context.glass.cardMuted,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: selected
                                  ? context.colors.primary
                                  : context.glass.cardBorder,
                            ),
                          ),
                          child: Column(
                            children: [
                              Text(
                                t.label,
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: selected
                                      ? Colors.white
                                      : context.colors.onSurface,
                                ),
                              ),
                              Text(
                                '${t.secondsPerQuestion}s',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: selected
                                      ? Colors.white.withValues(alpha: 0.85)
                                      : context.glass.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 22),
              PrimaryButton(
                label: 'Start Quick Test',
                icon: CupertinoIcons.play_fill,
                onPressed: _startQuiz,
              ),
            ],
          ),
        ),
        if (_history.isNotEmpty) ...[
          const SizedBox(height: 24),
          Text('Recent Local Scores', style: context.textStyles.titleMedium),
          const SizedBox(height: 10),
          ..._history.take(5).map(
                (r) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: ElevatedSurfaceCard(
                    borderRadius: 18,
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 20,
                          backgroundColor: context.glass.accentSoft,
                          child: Text(
                            '${r.accuracyPercent.round()}%',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: context.colors.primary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${r.correctCount}/${r.totalQuestions} correct · ${r.timerTierLabel}',
                                style: context.textStyles.titleSmall,
                              ),
                              Text(
                                '${r.operationsLabel}  ·  ${r.secondsPerQuestion.toStringAsFixed(1)}s/Q  ·  ${DateFormat('d MMM, h:mm a').format(r.completedAt)}',
                                style: context.textStyles.labelSmall,
                              ),
                            ],
                          ),
                        ),
                        Text(
                          '+${r.correctCount} pt',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: context.glass.success,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
        ],
      ],
    );
  }

  Widget _buildQuizView(BuildContext context) {
    final q = _questions[_currentIndex];
    final timerRatio = _secondsLeft / _tier.secondsPerQuestion;
    final urgent = _secondsLeft <= 3;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
      child: Column(
        children: [
          Row(
            children: [
              Text(
                'Q ${_currentIndex + 1} / ${_questions.length}',
                style: context.textStyles.titleSmall,
              ),
              const Spacer(),
              if (_streak >= 2) ...[
                Text(
                  '🔥 $_streak',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(width: 12),
              ],
              Text(
                '${_secondsLeft}s',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: urgent ? context.colors.error : context.colors.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: timerRatio.clamp(0.0, 1.0),
              minHeight: 7,
              backgroundColor: context.glass.cardMuted,
              valueColor: AlwaysStoppedAnimation<Color>(
                urgent ? context.colors.error : context.colors.primary,
              ),
            ),
          ),
          const Spacer(),
          GlassSurface(
            borderRadius: 28,
            padding: const EdgeInsets.symmetric(vertical: 42, horizontal: 20),
            child: Center(
              child: Text(
                q.promptText,
                style: context.textStyles.displayLarge?.copyWith(
                  fontSize: 40,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1,
                ),
              ),
            ),
          ),
          const SizedBox(height: 24),
          GridView.count(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisCount: 2,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 2.1,
            children: q.options.map((opt) {
              final isCorrect = opt == q.correctAnswer;
              final isPicked = opt == _pickedOption;
              Color fill = context.glass.cardSurface;
              Color border = context.glass.cardBorder;
              Color fg = context.colors.onSurface;

              if (_answered) {
                if (isCorrect) {
                  fill = context.glass.success.withValues(alpha: 0.18);
                  border = context.glass.success;
                  fg = context.glass.success;
                } else if (isPicked) {
                  fill = context.colors.error.withValues(alpha: 0.18);
                  border = context.colors.error;
                  fg = context.colors.error;
                }
              }

              return PressScale(
                onTap: _answered ? null : () => _handleAnswer(opt),
                enableHaptics: true,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  decoration: BoxDecoration(
                    color: fill,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: border, width: 1.5),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    '$opt',
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      color: fg,
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          const Spacer(),
          Text(
            'Score: $_correctCount  ·  ${_tier.label} (${_tier.secondsPerQuestion}s/Q)',
            style: context.textStyles.bodySmall,
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryView(BuildContext context) {
    final r = _lastResult!;
    final accuracy = r.accuracyPercent.round();

    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
      children: [
        GlassSurface(
          borderRadius: 28,
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              Icon(
                accuracy >= 70
                    ? CupertinoIcons.rosette
                    : CupertinoIcons.checkmark_seal_fill,
                size: 54,
                color: accuracy >= 70
                    ? const Color(0xFFF59E0B)
                    : context.colors.primary,
              ),
              const SizedBox(height: 12),
              Text('Sprint Complete!', style: context.textStyles.displayMedium),
              const SizedBox(height: 4),
              Text(
                'Saved locally & queued +${r.correctCount} pts for Leaderboard.',
                textAlign: TextAlign.center,
                style: context.textStyles.bodySmall,
              ),
              const SizedBox(height: 22),
              Row(
                children: [
                  _MetricTile(
                    label: 'Score',
                    value: '${r.correctCount}/${r.totalQuestions}',
                  ),
                  const SizedBox(width: 10),
                  _MetricTile(label: 'Accuracy', value: '$accuracy%'),
                  const SizedBox(width: 10),
                  _MetricTile(
                    label: 'Speed',
                    value: '${r.secondsPerQuestion.toStringAsFixed(1)}s/Q',
                  ),
                ],
              ),
              const SizedBox(height: 24),
              PrimaryButton(
                label: 'Play Again',
                icon: CupertinoIcons.refresh,
                onPressed: _startQuiz,
              ),
              const SizedBox(height: 10),
              TextButton(
                onPressed: () => setState(() => _phase = _QuizPhase.setup),
                child: const Text('Change Settings'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: ElevatedSurfaceCard(
        borderRadius: 18,
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
        showShadow: false,
        child: Column(
          children: [
            Text(
              value,
              style: context.textStyles.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 2),
            Text(label, style: context.textStyles.labelSmall),
          ],
        ),
      ),
    );
  }
}
