import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../core/constants/app_constants.dart';
import '../models/leaderboard_models.dart';
import '../models/math_quiz_models.dart';
import '../models/user_profile.dart';
import 'firestore_service.dart';

/// Offline-first persistent points queue + anti-cheat deduplication ledger
/// + local Quick Math Test history store.
///
/// Rules enforced both locally AND in `firestore.rules`:
/// - `+1` per correct offline Quick Math Test answer (max 50/session)
/// - `+10` bonus per unique completed note (`note_<noteId>`)
/// - `+100` per chapter ONLY after >= 60% active dwell time (0 for just opening!)
/// - Strict `eventId` deduplication so claims can never be double-counted
class PointsQueueService {
  const PointsQueueService();

  static const int noteCompleteBonus = 10;
  static const int chapterCompleteBonus = 100;
  static const double minChapterDwellRatio = 0.60;
  static const int minChapterDwellSeconds = 30;
  static const int defaultChapterTargetSeconds = 45;

  String _queueKey(String uid) => 'aartav_points_queue_$uid';
  String _claimedKey(String uid) => 'aartav_claimed_events_$uid';
  String _totalsKey(String uid) => 'aartav_points_totals_$uid';
  String _visibilityKey(String uid) => 'aartav_lb_visibility_$uid';
  String _mathHistoryKey(String uid) => 'aartav_math_history_$uid';

  Future<SharedPreferences> _prefs() => SharedPreferences.getInstance();

  // ---------------------------------------------------------------------------
  // Offline-first Quick Math Test history
  // ---------------------------------------------------------------------------

  Future<List<MathQuizResult>> loadMathHistory(String uid) async {
    final prefs = await _prefs();
    final raw = prefs.getString(_mathHistoryKey(uid));
    if (raw == null || raw.isEmpty) return const [];
    try {
      final list = jsonDecode(raw);
      if (list is List) {
        return list
            .whereType<Map<String, dynamic>>()
            .map(MathQuizResult.fromJson)
            .toList();
      }
    } catch (_) {}
    return const [];
  }

  Future<void> saveMathResultAndEnqueuePoints({
    required String uid,
    required MathQuizResult result,
  }) async {
    final prefs = await _prefs();
    final existing = await loadMathHistory(uid);
    final updated = [result, ...existing].take(30).toList();
    await prefs.setString(
      _mathHistoryKey(uid),
      jsonEncode(updated.map((r) => r.toJson()).toList()),
    );

    final pts = result.correctCount.clamp(0, 50);
    if (pts > 0) {
      await _enqueueEvent(
        uid: uid,
        event: PointEvent(
          eventId: 'math_test_${result.id}',
          type: 'math_test',
          points: pts,
          createdAt: result.completedAt,
        ),
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Anti-cheat Note & Chapter point claims (strict eventId dedup)
  // ---------------------------------------------------------------------------

  Future<bool> isEventClaimed(String uid, String eventId) async {
    final claimed = await _loadClaimedIds(uid);
    return claimed.contains(eventId);
  }

  Future<Set<String>> loadClaimedIds(String uid) => _loadClaimedIds(uid);

  Future<bool> claimNoteComplete({
    required String uid,
    required String noteId,
  }) async {
    final eventId = 'note_$noteId';
    return _enqueueEvent(
      uid: uid,
      event: PointEvent(
        eventId: eventId,
        type: 'note_complete',
        points: noteCompleteBonus,
        createdAt: DateTime.now(),
      ),
    );
  }

  /// Awards `+100` ONLY when active foreground dwell ratio >= 0.60 AND
  /// elapsed seconds >= 30s. Returns `false` if below threshold or already claimed.
  Future<bool> claimChapterComplete({
    required String uid,
    required String subjectId,
    required String chapterKey,
    required int activeDwellSeconds,
    int targetDwellSeconds = defaultChapterTargetSeconds,
  }) async {
    final ratio = targetDwellSeconds <= 0
        ? 0.0
        : (activeDwellSeconds / targetDwellSeconds).clamp(0.0, 1.0);
    if (ratio < minChapterDwellRatio ||
        activeDwellSeconds < minChapterDwellSeconds) {
      return false;
    }

    final safeChapter =
        chapterKey.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_');
    final eventId = 'chapter_${subjectId}_$safeChapter';

    return _enqueueEvent(
      uid: uid,
      event: PointEvent(
        eventId: eventId,
        type: 'chapter_complete',
        points: chapterCompleteBonus,
        activeDwellSeconds: activeDwellSeconds,
        dwellRatio: ratio,
        createdAt: DateTime.now(),
      ),
    );
  }

  Future<bool> _enqueueEvent({
    required String uid,
    required PointEvent event,
  }) async {
    final prefs = await _prefs();
    final claimed = await _loadClaimedIds(uid);
    if (claimed.contains(event.eventId)) return false;

    final queue = await _loadQueue(uid);
    queue.add(event);
    claimed.add(event.eventId);

    // Update local optimistic totals immediately (offline-first!)
    final totals = await loadLocalTotals(uid);
    final nextTotals = LocalPointsTotals(
      totalPoints: totals.totalPoints + event.points,
      mathCorrect:
          totals.mathCorrect + (event.type == 'math_test' ? event.points : 0),
      notesCompleted:
          totals.notesCompleted + (event.type == 'note_complete' ? 1 : 0),
      chaptersCompleted:
          totals.chaptersCompleted + (event.type == 'chapter_complete' ? 1 : 0),
    );

    await Future.wait([
      prefs.setString(
        _queueKey(uid),
        jsonEncode(queue.map((e) => e.toJson()).toList()),
      ),
      prefs.setStringList(_claimedKey(uid), claimed.toList()),
      prefs.setString(_totalsKey(uid), jsonEncode(nextTotals.toJson())),
    ]);
    return true;
  }

  Future<List<PointEvent>> loadPendingQueue(String uid) => _loadQueue(uid);

  Future<int> getPendingCount(String uid) async => (await _loadQueue(uid)).length;

  Future<LocalPointsTotals> loadLocalTotals(String uid) async {
    final prefs = await _prefs();
    final raw = prefs.getString(_totalsKey(uid));
    if (raw == null || raw.isEmpty) return const LocalPointsTotals();
    try {
      final map = jsonDecode(raw);
      if (map is Map<String, dynamic>) {
        return LocalPointsTotals.fromJson(map);
      }
    } catch (_) {}
    return const LocalPointsTotals();
  }

  Future<LeaderboardVisibility> loadVisibility(String uid) async {
    final prefs = await _prefs();
    return LeaderboardVisibility.fromKey(prefs.getString(_visibilityKey(uid)));
  }

  Future<void> saveVisibility(String uid, LeaderboardVisibility tier) async {
    final prefs = await _prefs();
    await prefs.setString(_visibilityKey(uid), tier.key);
  }

  /// Batch-syncs queued offline point events to Firestore and updates
  /// `leaderboard/{uid}` symmetrically. Returns number of events synced.
  Future<int> flushQueue({
    required UserProfile profile,
    required FirestoreService firestore,
    LeaderboardVisibility? visibilityOverride,
  }) async {
    if (AppConstants.deferAuth) return 0;
    final uid = profile.uid;
    final queue = await _loadQueue(uid);
    final visibility = visibilityOverride ?? await loadVisibility(uid);

    // Always ensure the caller's leaderboard entry exists for symmetric read rules.
    final syncedCount = await firestore.batchSyncPointsAndLeaderboard(
      profile: profile,
      pendingEvents: queue,
      visibilityTier: visibility,
    );

    if (queue.isNotEmpty && syncedCount > 0) {
      final prefs = await _prefs();
      await prefs.setString(_queueKey(uid), '[]');
    }
    return syncedCount;
  }

  Future<List<PointEvent>> _loadQueue(String uid) async {
    final prefs = await _prefs();
    final raw = prefs.getString(_queueKey(uid));
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw);
      if (list is List) {
        return list
            .whereType<Map<String, dynamic>>()
            .map(PointEvent.fromJson)
            .toList();
      }
    } catch (_) {}
    return [];
  }

  Future<Set<String>> _loadClaimedIds(String uid) async {
    final prefs = await _prefs();
    return (prefs.getStringList(_claimedKey(uid)) ?? const []).toSet();
  }
}

class LocalPointsTotals {
  const LocalPointsTotals({
    this.totalPoints = 0,
    this.mathCorrect = 0,
    this.notesCompleted = 0,
    this.chaptersCompleted = 0,
  });

  final int totalPoints;
  final int mathCorrect;
  final int notesCompleted;
  final int chaptersCompleted;

  Map<String, dynamic> toJson() => {
        'totalPoints': totalPoints,
        'mathCorrect': mathCorrect,
        'notesCompleted': notesCompleted,
        'chaptersCompleted': chaptersCompleted,
      };

  factory LocalPointsTotals.fromJson(Map<String, dynamic> data) =>
      LocalPointsTotals(
        totalPoints: (data['totalPoints'] as num?)?.toInt() ?? 0,
        mathCorrect: (data['mathCorrect'] as num?)?.toInt() ?? 0,
        notesCompleted: (data['notesCompleted'] as num?)?.toInt() ?? 0,
        chaptersCompleted: (data['chaptersCompleted'] as num?)?.toInt() ?? 0,
      );
}
