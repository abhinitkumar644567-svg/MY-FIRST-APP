import 'package:cloud_firestore/cloud_firestore.dart';

import '../core/constants/app_constants.dart';

/// Per-user daily quota status for the SHARED app Gemini API.
/// Users who add their own BYOK Gemini API key bypass this quota completely.
class AiQuotaStatus {
  const AiQuotaStatus({
    required this.dateKey,
    required this.used,
    required this.limit,
    this.isByok = false,
  });

  final String dateKey;
  final int used;
  final int limit;
  final bool isByok;

  int get remaining => isByok ? limit : (limit - used).clamp(0, limit);
  bool get isExhausted => !isByok && used >= limit;

  /// Current UTC date key formatted as `YYYY-MM-DD`.
  static String todayUtcKey([DateTime? now]) {
    final u = (now ?? DateTime.now()).toUtc();
    final y = u.year.toString().padLeft(4, '0');
    final m = u.month.toString().padLeft(2, '0');
    final d = u.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Exact time when today's UTC quota resets (next UTC midnight).
  static DateTime nextResetUtc([DateTime? now]) {
    final u = (now ?? DateTime.now()).toUtc();
    return DateTime.utc(u.year, u.month, u.day + 1);
  }

  /// Human-friendly countdown string (e.g. "5h 18m").
  static String formatResetCountdown([DateTime? now]) {
    final diff = nextResetUtc(now).difference((now ?? DateTime.now()).toUtc());
    final totalMinutes = diff.inMinutes.clamp(1, 24 * 60);
    final h = totalMinutes ~/ 60;
    final m = totalMinutes % 60;
    if (h == 0) return '${m}m';
    if (m == 0) return '${h}h';
    return '${h}h ${m}m';
  }

  factory AiQuotaStatus.initial({
    int limit = AppConstants.dailySharedAiLimit,
    String? dateKey,
  }) {
    return AiQuotaStatus(
      dateKey: dateKey ?? todayUtcKey(),
      used: 0,
      limit: limit,
    );
  }

  factory AiQuotaStatus.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc, {
    int defaultLimit = AppConstants.dailySharedAiLimit,
  }) {
    final data = doc.data();
    if (data == null) {
      return AiQuotaStatus.initial(limit: defaultLimit, dateKey: doc.id);
    }
    final count = (data['count'] as num?)?.toInt() ?? 0;
    final limit = (data['limit'] as num?)?.toInt() ?? defaultLimit;
    return AiQuotaStatus(
      dateKey: (data['dateKey'] as String?) ?? doc.id,
      used: count.clamp(0, limit),
      limit: limit,
    );
  }
}
