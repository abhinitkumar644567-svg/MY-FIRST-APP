import 'dart:math';

import '../models/math_quiz_models.dart';

/// Pure offline random math question generator supporting +, -, *, /, and %.
/// Guarantees exact integer clean division (no remainders) and non-negative
/// subtraction results for crisp mental math practice.
class MathQuizGenerator {
  MathQuizGenerator({Random? random}) : _rng = random ?? Random();

  final Random _rng;

  List<MathQuestion> generate({
    required int count,
    required Set<MathOp> operations,
    required MathTimerTier tier,
  }) {
    final ops = operations.isEmpty ? MathOp.values.toList() : operations.toList();
    final safeCount = count.clamp(1, 50);

    // Slight difficulty scale aligned with timer tier (10s / 20s / 30s)
    final addMax = switch (tier) {
      MathTimerTier.short => 25,
      MathTimerTier.medium => 65,
      MathTimerTier.hard => 120,
    };
    final mulMax = switch (tier) {
      MathTimerTier.short => 12,
      MathTimerTier.medium => 16,
      MathTimerTier.hard => 22,
    };

    return List<MathQuestion>.generate(safeCount, (_) {
      final op = ops[_rng.nextInt(ops.length)];
      return _buildQuestion(op: op, addMax: addMax, mulMax: mulMax);
    });
  }

  MathQuestion _buildQuestion({
    required MathOp op,
    required int addMax,
    required int mulMax,
  }) {
    late int a;
    late int b;
    late int ans;

    switch (op) {
      case MathOp.add:
        a = 2 + _rng.nextInt(addMax);
        b = 2 + _rng.nextInt(addMax);
        ans = a + b;
      case MathOp.sub:
        final x = 5 + _rng.nextInt(addMax);
        final y = 1 + _rng.nextInt(x);
        a = x;
        b = y;
        ans = a - b;
      case MathOp.mul:
        a = 2 + _rng.nextInt(mulMax - 1);
        b = 2 + _rng.nextInt(min(12, mulMax - 1));
        ans = a * b;
      case MathOp.div:
        // Clean division: build divisor & quotient first so a / b is always exact!
        b = 2 + _rng.nextInt(min(12, mulMax - 1));
        final q = 2 + _rng.nextInt(min(15, mulMax));
        a = b * q;
        ans = q;
      case MathOp.mod:
        b = 2 + _rng.nextInt(11); // 2..12
        a = b + 1 + _rng.nextInt(addMax);
        ans = a % b;
    }

    final options = _buildOptions(ans, op: op);
    return MathQuestion(
      a: a,
      b: b,
      op: op,
      correctAnswer: ans,
      options: options,
    );
  }

  List<int> _buildOptions(int correct, {required MathOp op}) {
    final set = <int>{correct};
    final spread = switch (op) {
      MathOp.mod => 5,
      MathOp.div => 6,
      MathOp.mul => max(8, (correct.abs() * 0.2).round()),
      _ => max(6, (correct.abs() * 0.25).round()),
    };

    var attempts = 0;
    while (set.length < 4 && attempts < 40) {
      attempts++;
      final delta = 1 + _rng.nextInt(spread);
      final candidate = _rng.nextBool() ? correct + delta : correct - delta;
      if (candidate >= 0) set.add(candidate);
    }

    var fallbackOffset = 1;
    while (set.length < 4) {
      set.add(correct + fallbackOffset);
      fallbackOffset++;
    }

    final list = set.toList()..shuffle(_rng);
    return list;
  }
}
