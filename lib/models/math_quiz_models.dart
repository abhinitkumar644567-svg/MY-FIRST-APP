/// Models for the offline random Quick Math Test generator & local history.
enum MathOp {
  add('+', 'Add'),
  sub('−', 'Subtract'),
  mul('×', 'Multiply'),
  div('÷', 'Divide'),
  mod('%', 'Modulo');

  const MathOp(this.symbol, this.label);
  final String symbol;
  final String label;
}

/// Timer tiers per question as requested: Short = 10s, Medium = 20s, Hard = 30s.
enum MathTimerTier {
  short('Short', 10),
  medium('Medium', 20),
  hard('Hard', 30);

  const MathTimerTier(this.label, this.secondsPerQuestion);
  final String label;
  final int secondsPerQuestion;
}

class MathQuestion {
  const MathQuestion({
    required this.a,
    required this.b,
    required this.op,
    required this.correctAnswer,
    required this.options,
  });

  final int a;
  final int b;
  final MathOp op;
  final int correctAnswer;
  final List<int> options;

  String get promptText => '$a ${op.symbol} $b = ?';
}

class MathQuizResult {
  const MathQuizResult({
    required this.id,
    required this.correctCount,
    required this.totalQuestions,
    required this.totalSeconds,
    required this.timerTierLabel,
    required this.operationsLabel,
    required this.completedAt,
  });

  final String id;
  final int correctCount;
  final int totalQuestions;
  final double totalSeconds;
  final String timerTierLabel;
  final String operationsLabel;
  final DateTime completedAt;

  double get accuracyPercent =>
      totalQuestions <= 0 ? 0 : (correctCount / totalQuestions) * 100;

  double get secondsPerQuestion =>
      totalQuestions <= 0 ? 0 : totalSeconds / totalQuestions;

  Map<String, dynamic> toJson() => {
        'id': id,
        'correctCount': correctCount,
        'totalQuestions': totalQuestions,
        'totalSeconds': totalSeconds,
        'timerTierLabel': timerTierLabel,
        'operationsLabel': operationsLabel,
        'completedAt': completedAt.toIso8601String(),
      };

  factory MathQuizResult.fromJson(Map<String, dynamic> data) => MathQuizResult(
        id: (data['id'] as String?) ?? '',
        correctCount: (data['correctCount'] as num?)?.toInt() ?? 0,
        totalQuestions: (data['totalQuestions'] as num?)?.toInt() ?? 0,
        totalSeconds: (data['totalSeconds'] as num?)?.toDouble() ?? 0,
        timerTierLabel: (data['timerTierLabel'] as String?) ?? 'Short',
        operationsLabel: (data['operationsLabel'] as String?) ?? '+',
        completedAt:
            DateTime.tryParse((data['completedAt'] as String?) ?? '') ??
                DateTime.now(),
      );
}
