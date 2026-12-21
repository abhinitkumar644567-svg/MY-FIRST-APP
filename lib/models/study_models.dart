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

/// Single MCQ item inside an [OnlineTest].
class TestQuestion {
  const TestQuestion({
    required this.prompt,
    required this.options,
    required this.correctIndex,
    this.explanation,
  });

  final String prompt;
  final List<String> options;
  final int correctIndex;
  final String? explanation;

  factory TestQuestion.fromMap(Map<String, dynamic> map) {
    final rawOptions = map['options'];
    return TestQuestion(
      prompt: (map['prompt'] as String?) ?? '',
      options: rawOptions is List
          ? rawOptions.map((e) => e.toString()).toList()
          : const [],
      correctIndex: (map['correctIndex'] as num?)?.toInt() ?? 0,
      explanation: map['explanation'] as String?,
    );
  }
}

/// Test metadata & questions read from `tests/{testId}`.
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
    this.questions = const [],
  });

  final String id;
  final String title;
  final String subjectId;
  final String description;
  final int durationMinutes;
  final int totalMarks;
  final DateTime scheduledAt;
  final String difficulty;
  final List<TestQuestion> questions;

  bool get isUpcoming => scheduledAt.isAfter(DateTime.now());

  factory OnlineTest.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data() ?? const <String, dynamic>{};
    final rawQuestions = data['questions'];
    return OnlineTest(
      id: doc.id,
      title: (data['title'] as String?) ?? 'Untitled Test',
      subjectId: (data['subjectId'] as String?) ?? 'physics',
      description: (data['description'] as String?) ?? '',
      durationMinutes: (data['durationMinutes'] as num?)?.toInt() ?? 45,
      totalMarks: (data['totalMarks'] as num?)?.toInt() ?? 100,
      scheduledAt: _dateFromFirestore(data['scheduledAt']),
      difficulty: (data['difficulty'] as String?) ?? 'Standard',
      questions: rawQuestions is List
          ? rawQuestions
              .whereType<Map<String, dynamic>>()
              .map(TestQuestion.fromMap)
              .toList()
          : const [],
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
  });

  final String id;
  final String testId;
  final String title;
  final String subjectId;
  final int correctAnswers;
  final int totalQuestions;
  final int durationSeconds;
  final DateTime completedAt;

  double get scorePercent =>
      totalQuestions <= 0 ? 0 : (correctAnswers / totalQuestions) * 100;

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
      completedAt: _dateFromFirestore(data['completedAt']),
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
