import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/constants/app_constants.dart';
import '../models/leaderboard_models.dart';
import '../models/math_quiz_models.dart';
import '../models/mock_test_models.dart';
import '../models/user_profile.dart';
import 'firestore_service.dart';

/// Offline-first persistent points queue + anti-cheat deduplication ledger
/// + local Quick Math Test history + daily mock test time tracker.
///
/// Rules enforced both locally AND in `firestore.rules`:
/// - `+1` per correct offline Quick Math Test answer (max 50/session)
/// - `+10` bonus per unique completed note (`note_<noteId>`)
/// - `+50` bonus per unique completed mock test (`mock_test_<testId>`)
/// - `+100` per chapter ONLY after >= 60% active dwell time (0 for just opening!)
/// - Strict `eventId` deduplication so claims can never be double-counted
class PointsQueueService {
  const PointsQueueService();

  static const int noteCompleteBonus = 10;
  static const int mockTestCompleteBonus = 50;
  static const int chapterCompleteBonus = 100;
  static const double minChapterDwellRatio = 0.60;
  static const int minChapterDwellSeconds = 30;
  static const int defaultChapterTargetSeconds = 45;

  String _queueKey(String uid) => 'aartav_points_queue_$uid';
  String _claimedKey(String uid) => 'aartav_claimed_events_$uid';
  String _totalsKey(String uid) => 'aartav_points_totals_$uid';
  String _visibilityKey(String uid) => 'aartav_lb_visibility_$uid';
  String _mathHistoryKey(String uid) => 'aartav_math_history_$uid';
  String _dailyTrackKey(String uid) => 'aartav_daily_track_$uid';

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
  // Mock Test Completion (+50 pts, duplicate-guarded) & Daily Time Tracking
  // ---------------------------------------------------------------------------

  /// Records a completed mock test session in `dailyTrack`, appends an activity
  /// item (when online), and awards **exactly 50 points** ONCE per unique
  /// `testId` (and `attemptId`). Returns `true` if 50 points were awarded.
  Future<bool> recordMockTestAndEnqueuePoints({
    required String uid,
    required String testId,
    required String attemptId,
    required String title,
    required String subjectId,
    required int correctCount,
    required int totalQuestions,
    required int timeSpentSeconds,
    FirestoreService? firestore,
  }) async {
    final safeTestId = _sanitizeEventKey(testId);
    final safeAttemptId = _sanitizeEventKey(attemptId);
    final eventId = 'mock_test_$safeTestId';
    final attemptGuardId = 'mock_attempt_$safeAttemptId';
    final clampedSeconds = timeSpentSeconds.clamp(0, 86400);

    final claimed = await _loadClaimedIds(uid);
    final alreadyClaimed =
        claimed.contains(eventId) || claimed.contains(attemptGuardId);

    var awarded = false;
    if (!alreadyClaimed) {
      awarded = await _enqueueEvent(
        uid: uid,
        event: PointEvent(
          eventId: eventId,
          type: 'mock_test',
          points: mockTestCompleteBonus,
          activeDwellSeconds: clampedSeconds,
          dwellRatio: (clampedSeconds / MockTestDefinition.fixedDurationSeconds)
              .clamp(0.0, 1.0),
          createdAt: DateTime.now(),
        ),
        extraTimeSeconds: clampedSeconds,
        extraClaimedIds: [attemptGuardId],
      );
    } else {
      // Even when duplicate-guarded (0 new pts), still record study time locally.
      final prefs = await _prefs();
      final totals = await loadLocalTotals(uid);
      final nextTotals = totals.copyWith(
        mockTestsCompleted: totals.mockTestsCompleted + 1,
        totalTimeSpentSeconds: totals.totalTimeSpentSeconds + clampedSeconds,
      );
      await prefs.setString(_totalsKey(uid), jsonEncode(nextTotals.toJson()));
    }

    // Update daily activity/time-tracking log locally first (offline-first!)
    final updatedDaily = await _recordDailyTrackLocal(
      uid: uid,
      addedSeconds: clampedSeconds,
      score: correctCount,
      totalQuestions: totalQuestions,
      pointsEarned: awarded ? mockTestCompleteBonus : 0,
    );

    // Best-effort remote sync to Firestore (`dailyTrack/{YYYY-MM-DD}` + `activity`)
    if (!AppConstants.deferAuth) {
      try {
        final db = FirebaseFirestore.instance;
        final ref = db
            .collection(AppConstants.usersCollection)
            .doc(uid)
            .collection(AppConstants.dailyTrackSubcollection)
            .doc(updatedDaily.dateKey);
        await db.runTransaction((tx) async {
          final snap = await tx.get(ref);
          if (!snap.exists) {
            tx.set(ref, {
              'dateKey': updatedDaily.dateKey,
              'timeSpentSeconds': updatedDaily.timeSpentSeconds,
              'mockTestsCompleted': updatedDaily.mockTestsCompleted,
              'lastScore': correctCount.clamp(0, 1000),
              'lastTotalQuestions': totalQuestions.clamp(0, 500),
              'lastPointsEarned': awarded ? mockTestCompleteBonus : 0,
              'updatedAt': FieldValue.serverTimestamp(),
            });
          } else {
            final cur = snap.data() ?? const <String, dynamic>{};
            final prevSecs = (cur['timeSpentSeconds'] as num?)?.toInt() ?? 0;
            final prevCount = (cur['mockTestsCompleted'] as num?)?.toInt() ?? 0;
            final nextSecs =
                (prevSecs + clampedSeconds > updatedDaily.timeSpentSeconds
                        ? prevSecs + clampedSeconds
                        : updatedDaily.timeSpentSeconds)
                    .clamp(prevSecs, 86400);
            final nextCount =
                (prevCount + 1 > updatedDaily.mockTestsCompleted
                        ? prevCount + 1
                        : updatedDaily.mockTestsCompleted)
                    .clamp(prevCount, 200);
            tx.update(ref, {
              'timeSpentSeconds': nextSecs,
              'mockTestsCompleted': nextCount,
              'lastScore': correctCount.clamp(0, 1000),
              'lastTotalQuestions': totalQuestions.clamp(0, 500),
              'lastPointsEarned': awarded ? mockTestCompleteBonus : 0,
              'updatedAt': FieldValue.serverTimestamp(),
            });
          }
        });
      } catch (_) {
        // Offline or rules not deployed yet — safely retained locally.
      }

      if (firestore != null) {
        try {
          final durationLabel = DailyActivityLog.formatDuration(clampedSeconds);
          final ptsLabel = awarded ? ' · +50 pts' : '';
          await firestore.logActivity(
            uid: uid,
            type: 'mock_test',
            title: 'CUET Mock: $title',
            subtitle:
                'Scored $correctCount/$totalQuestions · $durationLabel$ptsLabel',
            subjectId: subjectId,
          );
        } catch (_) {}
      }
    }

    return awarded;
  }

  Future<DailyActivityLog> loadTodayTrack(String uid, {DateTime? now}) async {
    final key = DailyActivityLog.todayKey(now);
    final tracks = await loadDailyTracks(uid);
    return tracks[key] ??
        DailyActivityLog(dateKey: key, updatedAt: now ?? DateTime.now());
  }

  Future<Map<String, DailyActivityLog>> loadDailyTracks(String uid) async {
    final prefs = await _prefs();
    final raw = prefs.getString(_dailyTrackKey(uid));
    if (raw == null || raw.isEmpty) return const {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        final result = <String, DailyActivityLog>{};
        decoded.forEach((k, v) {
          if (v is Map) {
            result[k.toString()] =
                DailyActivityLog.fromJson(Map<String, dynamic>.from(v));
          }
        });
        return result;
      }
    } catch (_) {}
    return const {};
  }

  Future<DailyActivityLog> _recordDailyTrackLocal({
    required String uid,
    required int addedSeconds,
    required int score,
    required int totalQuestions,
    required int pointsEarned,
    DateTime? now,
  }) async {
    final prefs = await _prefs();
    final key = DailyActivityLog.todayKey(now);
    final existing = Map<String, DailyActivityLog>.from(
      await loadDailyTracks(uid),
    );
    final prev = existing[key];
    final updated = DailyActivityLog(
      dateKey: key,
      timeSpentSeconds:
          ((prev?.timeSpentSeconds ?? 0) + addedSeconds).clamp(0, 86400),
      mockTestsCompleted: ((prev?.mockTestsCompleted ?? 0) + 1).clamp(0, 200),
      lastScore: score.clamp(0, 1000),
      lastTotalQuestions: totalQuestions.clamp(0, 500),
      lastPointsEarned: pointsEarned.clamp(0, 500),
      updatedAt: now ?? DateTime.now(),
    );
    existing[key] = updated;
    // Keep at most the latest 45 days locally.
    if (existing.length > 45) {
      final sortedKeys = existing.keys.toList()..sort();
      while (sortedKeys.length > 45) {
        existing.remove(sortedKeys.removeAt(0));
      }
    }
    await prefs.setString(
      _dailyTrackKey(uid),
      jsonEncode(existing.map((k, v) => MapEntry(k, v.toJson()))),
    );
    return updated;
  }

  String _sanitizeEventKey(String input) {
    final cleaned = input
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    if (cleaned.isEmpty) return 'item';
    return cleaned.length > 80 ? cleaned.substring(0, 80) : cleaned;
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

    final safeChapter = _sanitizeEventKey(chapterKey);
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
    int extraTimeSeconds = 0,
    List<String> extraClaimedIds = const [],
  }) async {
    final prefs = await _prefs();
    final claimed = await _loadClaimedIds(uid);
    if (claimed.contains(event.eventId)) return false;

    final queue = await _loadQueue(uid);
    queue.add(event);
    claimed.add(event.eventId);
    claimed.addAll(extraClaimedIds);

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
      mockTestsCompleted:
          totals.mockTestsCompleted + (event.type == 'mock_test' ? 1 : 0),
      totalTimeSpentSeconds: totals.totalTimeSpentSeconds + extraTimeSeconds,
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

  Future<int> getPendingCount(String uid) async =>
      (await _loadQueue(uid)).length;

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
    this.mockTestsCompleted = 0,
    this.totalTimeSpentSeconds = 0,
  });

  final int totalPoints;
  final int mathCorrect;
  final int notesCompleted;
  final int chaptersCompleted;
  final int mockTestsCompleted;
  final int totalTimeSpentSeconds;

  LocalPointsTotals copyWith({
    int? totalPoints,
    int? mathCorrect,
    int? notesCompleted,
    int? chaptersCompleted,
    int? mockTestsCompleted,
    int? totalTimeSpentSeconds,
  }) =>
      LocalPointsTotals(
        totalPoints: totalPoints ?? this.totalPoints,
        mathCorrect: mathCorrect ?? this.mathCorrect,
        notesCompleted: notesCompleted ?? this.notesCompleted,
        chaptersCompleted: chaptersCompleted ?? this.chaptersCompleted,
        mockTestsCompleted: mockTestsCompleted ?? this.mockTestsCompleted,
        totalTimeSpentSeconds:
            totalTimeSpentSeconds ?? this.totalTimeSpentSeconds,
      );

  Map<String, dynamic> toJson() => {
        'totalPoints': totalPoints,
        'mathCorrect': mathCorrect,
        'notesCompleted': notesCompleted,
        'chaptersCompleted': chaptersCompleted,
        'mockTestsCompleted': mockTestsCompleted,
        'totalTimeSpentSeconds': totalTimeSpentSeconds,
      };

  factory LocalPointsTotals.fromJson(Map<String, dynamic> data) =>
      LocalPointsTotals(
        totalPoints: (data['totalPoints'] as num?)?.toInt() ?? 0,
        mathCorrect: (data['mathCorrect'] as num?)?.toInt() ?? 0,
        notesCompleted: (data['notesCompleted'] as num?)?.toInt() ?? 0,
        chaptersCompleted: (data['chaptersCompleted'] as num?)?.toInt() ?? 0,
        mockTestsCompleted: (data['mockTestsCompleted'] as num?)?.toInt() ?? 0,
        totalTimeSpentSeconds:
            (data['totalTimeSpentSeconds'] as num?)?.toInt() ?? 0,
      );
}
