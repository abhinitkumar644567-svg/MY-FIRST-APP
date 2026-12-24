import 'package:cloud_firestore/cloud_firestore.dart';

/// Symmetric visibility tiers enforced by Firestore Security Rules:
/// - `full`: sees full peers (avatar, name, class/board, score)
/// - `minimal`: sees only minimal peers (avatar, initials, score — no class/full name)
/// - `hidden`: opt-out; sees only own rank/score card
enum LeaderboardVisibility {
  full('full', 'Full', 'Avatar, name, class & score'),
  minimal('minimal', 'Minimal', 'Avatar, initials & score only'),
  hidden('hidden', 'Hidden', 'Only you see your card');

  const LeaderboardVisibility(this.key, this.label, this.description);
  final String key;
  final String label;
  final String description;

  static LeaderboardVisibility fromKey(String? key) {
    return switch (key) {
      'minimal' => LeaderboardVisibility.minimal,
      'hidden' => LeaderboardVisibility.hidden,
      _ => LeaderboardVisibility.full,
    };
  }
}

/// Deduplicated anti-cheat point event stored locally in an offline-first queue
/// and batch-synced to `users/{uid}/pointEvents/{eventId}`.
class PointEvent {
  const PointEvent({
    required this.eventId,
    required this.type,
    required this.points,
    this.activeDwellSeconds = 0,
    this.dwellRatio = 0.0,
    required this.createdAt,
  });

  final String eventId;
  final String type; // 'math_test' | 'note_complete' | 'chapter_complete'
  final int points;
  final int activeDwellSeconds;
  final double dwellRatio;
  final DateTime createdAt;

  Map<String, dynamic> toJson() => {
        'eventId': eventId,
        'type': type,
        'points': points,
        'activeDwellSeconds': activeDwellSeconds,
        'dwellRatio': dwellRatio,
        'createdAt': createdAt.toIso8601String(),
      };

  factory PointEvent.fromJson(Map<String, dynamic> data) => PointEvent(
        eventId: (data['eventId'] as String?) ?? '',
        type: (data['type'] as String?) ?? 'math_test',
        points: (data['points'] as num?)?.toInt() ?? 0,
        activeDwellSeconds: (data['activeDwellSeconds'] as num?)?.toInt() ?? 0,
        dwellRatio: (data['dwellRatio'] as num?)?.toDouble() ?? 0.0,
        createdAt:
            DateTime.tryParse((data['createdAt'] as String?) ?? '') ??
                DateTime.now(),
      );

  Map<String, dynamic> toFirestoreCreateMap() => {
        'eventId': eventId,
        'type': type,
        'points': points,
        'activeDwellSeconds': activeDwellSeconds,
        'dwellRatio': dwellRatio.clamp(0.0, 1.0),
        'createdAt': FieldValue.serverTimestamp(),
      };
}

/// Public symmetric-visibility entry stored at `leaderboard/{uid}`.
class LeaderboardEntry {
  const LeaderboardEntry({
    required this.uid,
    required this.visibilityTier,
    required this.displayName,
    required this.shortInfo,
    this.avatarId,
    this.profileImage,
    required this.totalPoints,
    required this.mathCorrect,
    required this.notesCompleted,
    required this.chaptersCompleted,
    required this.updatedAt,
  });

  final String uid;
  final LeaderboardVisibility visibilityTier;
  final String displayName;
  final String shortInfo;
  final String? avatarId;
  final String? profileImage;
  final int totalPoints;
  final int mathCorrect;
  final int notesCompleted;
  final int chaptersCompleted;
  final DateTime updatedAt;

  factory LeaderboardEntry.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data() ?? const <String, dynamic>{};
    final rawDate = data['updatedAt'];
    return LeaderboardEntry(
      uid: (data['uid'] as String?) ?? doc.id,
      visibilityTier:
          LeaderboardVisibility.fromKey(data['visibilityTier'] as String?),
      displayName: (data['displayName'] as String?) ?? 'Student',
      shortInfo: (data['shortInfo'] as String?) ?? '',
      avatarId: data['avatarId'] as String?,
      profileImage: data['profileImage'] as String?,
      totalPoints: (data['totalPoints'] as num?)?.toInt() ?? 0,
      mathCorrect: (data['mathCorrect'] as num?)?.toInt() ?? 0,
      notesCompleted: (data['notesCompleted'] as num?)?.toInt() ?? 0,
      chaptersCompleted: (data['chaptersCompleted'] as num?)?.toInt() ?? 0,
      updatedAt: rawDate is Timestamp ? rawDate.toDate() : DateTime.now(),
    );
  }
}
