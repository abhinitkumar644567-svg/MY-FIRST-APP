import 'package:cloud_firestore/cloud_firestore.dart';

DateTime _dateFromFirestore(Object? value) {
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  if (value is String) return DateTime.tryParse(value) ?? DateTime.now();
  return DateTime.now();
}

/// Student progress for a subject stored at `users/{uid}/progress/{subjectId}`.
class SubjectProgress {
  const SubjectProgress({
    required this.subjectId,
    required this.completedChapters,
    required this.totalChapters,
    this.lastTopic = '',
    required this.updatedAt,
  });

  final String subjectId;
  final int completedChapters;
  final int totalChapters;
  final String lastTopic;
  final DateTime updatedAt;

  double get ratio =>
      totalChapters <= 0 ? 0.0 : (completedChapters / totalChapters).clamp(0.0, 1.0);

  int get percent => (ratio * 100).round();

  factory SubjectProgress.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data() ?? const <String, dynamic>{};
    return SubjectProgress(
      subjectId: (data['subjectId'] as String?) ?? doc.id,
      completedChapters: (data['completedChapters'] as num?)?.toInt() ?? 0,
      totalChapters: (data['totalChapters'] as num?)?.toInt() ?? 10,
      lastTopic: (data['lastTopic'] as String?) ?? '',
      updatedAt: _dateFromFirestore(data['updatedAt']),
    );
  }
}

/// Personal study note stored at `users/{uid}/notes/{noteId}`.
class StudyNote {
  const StudyNote({
    required this.id,
    required this.subjectId,
    required this.title,
    required this.content,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String subjectId;
  final String title;
  final String content;
  final DateTime createdAt;
  final DateTime updatedAt;

  factory StudyNote.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data() ?? const <String, dynamic>{};
    return StudyNote(
      id: doc.id,
      subjectId: (data['subjectId'] as String?) ?? 'physics',
      title: (data['title'] as String?) ?? '',
      content: (data['content'] as String?) ?? '',
      createdAt: _dateFromFirestore(data['createdAt']),
      updatedAt: _dateFromFirestore(data['updatedAt']),
    );
  }
}

/// Sanitized MCQ item served by the backend during an active attempt.
/// Strictly omits `correctIndex`, answer keys, and explanations from the client.
class TestQuestion {
  const TestQuestion({
    required this.id,
    required this.prompt,
    required this.options,
  });

  final String id;
  final String prompt;
  final List<String> options;

  factory TestQuestion.fromMap(Map<String, dynamic> map, {String? id}) {
    final rawOptions = map['options'];
    return TestQuestion(
      id: id ?? (map['id'] as String?) ?? '',
      prompt: (map['prompt'] as String?) ?? '',
      options: rawOptions is List
          ? rawOptions.map((e) => e.toString()).toList()
          : const [],
    );
  }
}

/// Active server-tracked test session returned by `startTestAttempt`.
class StartedTestSession {
  const StartedTestSession({
    required this.attemptId,
    required this.testId,
    required this.subjectId,
    required this.title,
    required this.durationMinutes,
    required this.totalQuestions,
    required this.questions,
  });

  final String attemptId;
  final String testId;
  final String subjectId;
  final String title;
  final int durationMinutes;
  final int totalQuestions;
  final List<TestQuestion> questions;

  factory StartedTestSession.fromJson(Map<String, dynamic> json) {
    final rawQuestions = json['questions'];
    final questions = rawQuestions is List
        ? rawQuestions
            .whereType<Map<String, dynamic>>()
            .map(TestQuestion.fromMap)
            .toList()
        : const <TestQuestion>[];
    return StartedTestSession(
      attemptId: (json['attemptId'] as String?) ?? '',
      testId: (json['testId'] as String?) ?? '',
      subjectId: (json['subjectId'] as String?) ?? '',
      title: (json['title'] as String?) ?? 'Assessment',
      durationMinutes: (json['durationMinutes'] as num?)?.toInt() ?? 30,
      totalQuestions:
          (json['totalQuestions'] as num?)?.toInt() ?? questions.length,
      questions: questions,
    );
  }
}

/// Verified result summary returned strictly by `submitTestAttempt` backend.
class TestAttemptResult {
  const TestAttemptResult({
    required this.attemptId,
    required this.testId,
    required this.title,
    required this.correctAnswers,
    required this.totalQuestions,
    required this.accuracyPercent,
    required this.pointsAwarded,
    required this.durationSeconds,
  });

  final String attemptId;
  final String testId;
  final String title;
  final int correctAnswers;
  final int totalQuestions;
  final double accuracyPercent;
  final int pointsAwarded;
  final int durationSeconds;

  factory TestAttemptResult.fromJson(Map<String, dynamic> json) {
    return TestAttemptResult(
      attemptId: (json['attemptId'] as String?) ?? '',
      testId: (json['testId'] as String?) ?? '',
      title: (json['title'] as String?) ?? 'Assessment',
      correctAnswers: (json['correctAnswers'] as num?)?.toInt() ?? 0,
      totalQuestions: (json['totalQuestions'] as num?)?.toInt() ?? 0,
      accuracyPercent: (json['accuracy'] as num?)?.toDouble() ?? 0.0,
      pointsAwarded: (json['pointsAwarded'] as num?)?.toInt() ?? 0,
      durationSeconds: (json['durationSeconds'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Public test metadata read from `tests/{testId}` or `subjects/{subjectId}/tests/{testId}`.
class OnlineTest {
  const OnlineTest({
    required this.id,
    required this.title,
    required this.subjectId,
    required this.description,
    required this.durationMinutes,
    required this.totalMarks,
    required this.scheduledAt,
    required this.difficulty,
    this.questionCount = 0,
    this.isActive = true,
    this.isPublished = true,
    this.visibility = 'public',
    this.order = 0,
    this.examType,
    this.exam,
    this.track,
    this.category,
    this.chapter,
    this.sourceCollection,
    this.rawQuestions = const [],
  });

  final String id;
  final String title;
  final String subjectId;
  final String description;
  final int durationMinutes;
  final int totalMarks;
  final DateTime scheduledAt;
  final String difficulty;
  final int questionCount;
  final bool isActive;
  final bool isPublished;
  final String visibility;
  final int order;
  final String? examType;
  final String? exam;
  final String? track;
  final String? category;
  final String? chapter;
  final String? sourceCollection;
  final List<Map<String, dynamic>> rawQuestions;

  bool get isUpcoming => scheduledAt.isAfter(DateTime.now());
  bool get hasInlineQuestions => rawQuestions.isNotEmpty;
  bool get isCuetSubcollectionTest =>
      sourceCollection == 'cuetTests' ||
      (!hasInlineQuestions && questionCount > 0 && examType == 'cuet');

  factory OnlineTest.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc, {
    String? fallbackSubjectId,
  }) {
    final data = doc.data() ?? const <String, dynamic>{};
    final rawQ = data['questions'];
    final safeQuestions = rawQ is List
        ? rawQ
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList()
        : const <Map<String, dynamic>>[];
    final rawDuration = data['durationMinutes'] is num
        ? (data['durationMinutes'] as num).toInt()
        : (data['durationSeconds'] is num
            ? ((data['durationSeconds'] as num).toInt() ~/ 60)
            : 60);
    return OnlineTest(
      id: doc.id,
      title: (data['title'] as String?)?.trim().isNotEmpty == true
          ? (data['title'] as String).trim()
          : 'Untitled Test',
      subjectId: (data['subjectId'] as String?) ??
          (data['subject'] as String?) ??
          fallbackSubjectId ??
          'physics',
      description: (data['description'] as String?) ?? '',
      durationMinutes: rawDuration > 0 ? rawDuration : 60,
      totalMarks: (data['totalMarks'] as num?)?.toInt() ?? 100,
      scheduledAt: _dateFromFirestore(
        data['scheduledAt'] ?? data['createdAt'] ?? data['updatedAt'],
      ),
      difficulty: (data['difficulty'] as String?) ?? 'Standard',
      questionCount: (data['totalQuestions'] as num?)?.toInt() ??
          (data['questionCount'] as num?)?.toInt() ??
          safeQuestions.length,
      isActive: (data['isActive'] as bool?) ?? true,
      isPublished: (data['isPublished'] as bool?) ?? true,
      visibility: (data['visibility'] as String?) ?? 'public',
      order: (data['order'] as num?)?.toInt() ??
          (data['slotNumber'] as num?)?.toInt() ??
          0,
      examType: data['examType'] as String?,
      exam: data['exam'] as String?,
      track: data['track'] as String?,
      category: data['category'] as String?,
      chapter: data['chapter'] as String?,
      sourceCollection: data['sourceCollection'] as String?,
      rawQuestions: safeQuestions,
    );
  }
}

/// Completed test attempt stored at `users/{uid}/testAttempts/{attemptId}`.
class TestAttempt {
  const TestAttempt({
    required this.id,
    required this.testId,
    required this.title,
    required this.subjectId,
    required this.correctAnswers,
    required this.totalQuestions,
    required this.durationSeconds,
    required this.completedAt,
    this.accuracy,
    this.pointsAwarded,
    this.status = 'submitted',
  });

  final String id;
  final String testId;
  final String title;
  final String subjectId;
  final int correctAnswers;
  final int totalQuestions;
  final int durationSeconds;
  final DateTime completedAt;
  final double? accuracy;
  final int? pointsAwarded;
  final String status;

  double get scorePercent => accuracy ??
      (totalQuestions <= 0 ? 0 : (correctAnswers / totalQuestions) * 100);

  factory TestAttempt.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data() ?? const <String, dynamic>{};
    return TestAttempt(
      id: doc.id,
      testId: (data['testId'] as String?) ?? '',
      title: (data['title'] as String?) ?? 'Test Attempt',
      subjectId: (data['subjectId'] as String?) ?? 'physics',
      correctAnswers: (data['correctAnswers'] as num?)?.toInt() ?? 0,
      totalQuestions: (data['totalQuestions'] as num?)?.toInt() ?? 0,
      durationSeconds: (data['durationSeconds'] as num?)?.toInt() ?? 0,
      completedAt: _dateFromFirestore(data['completedAt'] ?? data['submittedAt']),
      accuracy: (data['accuracy'] as num?)?.toDouble(),
      pointsAwarded: (data['pointsAwarded'] as num?)?.toInt(),
      status: (data['status'] as String?) ?? 'submitted',
    );
  }
}

/// Public announcement read from `announcements/{id}`.
class AnnouncementItem {
  const AnnouncementItem({
    required this.id,
    required this.title,
    required this.body,
    required this.category,
    required this.publishedAt,
    this.isPinned = false,
  });

  final String id;
  final String title;
  final String body;
  final String category;
  final DateTime publishedAt;
  final bool isPinned;

  factory AnnouncementItem.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data() ?? const <String, dynamic>{};
    return AnnouncementItem(
      id: doc.id,
      title: (data['title'] as String?) ?? '',
      body: (data['body'] as String?) ?? '',
      category: (data['category'] as String?) ?? 'General',
      publishedAt: _dateFromFirestore(data['publishedAt']),
      isPinned: (data['isPinned'] as bool?) ?? false,
    );
  }
}

/// Recommended study resource read from `resources/{id}`.
class StudyResource {
  const StudyResource({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.subjectId,
    required this.type,
    required this.durationLabel,
    this.level = 'All Levels',
    this.url,
    this.summary,
    this.track,
    this.category,
    this.isPublished = true,
  });

  final String id;
  final String title;
  final String subtitle;
  final String subjectId;
  final String type;
  final String durationLabel;
  final String level;
  final String? url;
  final String? summary;
  final String? track;
  final String? category;
  final bool isPublished;

  factory StudyResource.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data() ?? const <String, dynamic>{};
    return StudyResource(
      id: doc.id,
      title: (data['title'] as String?) ?? '',
      subtitle: (data['subtitle'] as String?) ?? '',
      subjectId: (data['subjectId'] as String?) ?? 'physics',
      type: (data['type'] as String?) ?? 'Guide',
      durationLabel: (data['durationLabel'] as String?) ?? '15 min',
      level: (data['level'] as String?) ?? 'Core',
      url: data['url'] as String?,
      summary: data['summary'] as String?,
      track: data['track'] as String?,
      category: data['category'] as String?,
      isPublished: (data['isPublished'] as bool?) ?? true,
    );
  }
}

/// Student recent activity entry stored at `users/{uid}/activity/{id}`.
class ActivityItem {
  const ActivityItem({
    required this.id,
    required this.type,
    required this.title,
    required this.subtitle,
    this.subjectId,
    required this.timestamp,
  });

  final String id;
  final String type;
  final String title;
  final String subtitle;
  final String? subjectId;
  final DateTime timestamp;

  factory ActivityItem.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data() ?? const <String, dynamic>{};
    return ActivityItem(
      id: doc.id,
      type: (data['type'] as String?) ?? 'study',
      title: (data['title'] as String?) ?? '',
      subtitle: (data['subtitle'] as String?) ?? '',
      subjectId: data['subjectId'] as String?,
      timestamp: _dateFromFirestore(data['timestamp']),
    );
  }
}

/// AI study assistant message stored at `users/{uid}/aiChats/{id}`.
class AiChatMessage {
  const AiChatMessage({
    required this.id,
    required this.role,
    required this.content,
    this.subjectId,
    required this.createdAt,
  });

  final String id;
  final String role; // 'user' | 'assistant'
  final String content;
  final String? subjectId;
  final DateTime createdAt;

  bool get isUser => role == 'user';

  factory AiChatMessage.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data() ?? const <String, dynamic>{};
    return AiChatMessage(
      id: doc.id,
      role: (data['role'] as String?) ?? 'user',
      content: (data['content'] as String?) ?? '',
      subjectId: data['subjectId'] as String?,
      createdAt: _dateFromFirestore(data['createdAt']),
    );
  }
}
