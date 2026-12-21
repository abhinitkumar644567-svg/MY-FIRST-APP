import 'package:cloud_firestore/cloud_firestore.dart';

import '../core/constants/app_constants.dart';
import '../models/study_models.dart';
import '../models/user_profile.dart';

/// Encapsulates all Cloud Firestore reads, streams, and permitted mutations.
class FirestoreService {
  FirestoreService({FirebaseFirestore? firestore})
      : _db = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;

  DocumentReference<Map<String, dynamic>> _userDoc(String uid) =>
      _db.collection(AppConstants.usersCollection).doc(uid);

  // ---------------------------------------------------------------------------
  // User Profile (`users/{uid}`)
  // ---------------------------------------------------------------------------

  Stream<UserProfile?> streamUserProfile(String uid) {
    return _userDoc(uid).snapshots().map((doc) {
      if (!doc.exists) return null;
      return UserProfile.fromFirestore(doc);
    });
  }

  Future<UserProfile?> fetchUserProfile(String uid) async {
    final doc = await _userDoc(uid).get();
    if (!doc.exists) return null;
    return UserProfile.fromFirestore(doc);
  }

  Future<void> createUserProfile(UserProfile profile) async {
    await _userDoc(profile.uid).set(profile.toCreateMap());
  }

  /// Updates only `lastLogin` server timestamp.
  Future<void> touchLastLogin(String uid) async {
    await _userDoc(uid).update({
      'lastLogin': FieldValue.serverTimestamp(),
    });
  }

  /// Updates permitted student profile fields (never modifies `role`, `uid`,
  /// `email`, `createdAt`, or `accountStatus`).
  Future<void> updateUserProfile({
    required String uid,
    required String fullName,
    String? grade,
    String? board,
    String? goal,
    String? profileImage,
    bool? profileCompleted,
  }) async {
    final updates = <String, dynamic>{
      'fullName': fullName.trim(),
      if (grade != null) 'grade': grade.trim(),
      if (board != null) 'board': board.trim(),
      if (goal != null) 'goal': goal.trim(),
      if (profileImage != null) 'profileImage': profileImage.trim(),
      'profileCompleted': ?profileCompleted,
      'lastLogin': FieldValue.serverTimestamp(),
    };
    await _userDoc(uid).update(updates);
  }

  // ---------------------------------------------------------------------------
  // Subject Progress (`users/{uid}/progress/{subjectId}`)
  // ---------------------------------------------------------------------------

  Stream<Map<String, SubjectProgress>> streamSubjectProgress(String uid) {
    return _userDoc(uid)
        .collection(AppConstants.progressSubcollection)
        .snapshots()
        .map((snap) {
      final map = <String, SubjectProgress>{};
      for (final doc in snap.docs) {
        map[doc.id] = SubjectProgress.fromFirestore(doc);
      }
      return map;
    });
  }

  Future<void> saveSubjectProgress({
    required String uid,
    required String subjectId,
    required int completedChapters,
    required int totalChapters,
    required String lastTopic,
  }) async {
    await _userDoc(uid)
        .collection(AppConstants.progressSubcollection)
        .doc(subjectId)
        .set({
      'subjectId': subjectId,
      'completedChapters': completedChapters.clamp(0, totalChapters),
      'totalChapters': totalChapters,
      'lastTopic': lastTopic.trim(),
      'updatedAt': FieldValue.serverTimestamp(),
    });

    await logActivity(
      uid: uid,
      type: 'progress',
      title: 'Updated ${subjectId[0].toUpperCase()}${subjectId.substring(1)} progress',
      subtitle: '$completedChapters of $totalChapters chapters · $lastTopic',
      subjectId: subjectId,
    );
  }

  // ---------------------------------------------------------------------------
  // Personal Notes (`users/{uid}/notes/{noteId}`)
  // ---------------------------------------------------------------------------

  Stream<List<StudyNote>> streamNotes(String uid, {String? subjectId}) {
    final collection = _userDoc(uid).collection(AppConstants.notesSubcollection);
    final query = subjectId != null
        ? collection.where('subjectId', isEqualTo: subjectId)
        : collection;

    return query.snapshots().map((snap) {
      final items = snap.docs.map(StudyNote.fromFirestore).toList()
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      return items;
    });
  }

  Future<void> createNote({
    required String uid,
    required String subjectId,
    required String title,
    required String content,
  }) async {
    await _userDoc(uid).collection(AppConstants.notesSubcollection).add({
      'subjectId': subjectId,
      'title': title.trim(),
      'content': content.trim(),
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });

    await logActivity(
      uid: uid,
      type: 'note',
      title: 'Added note: ${title.trim()}',
      subtitle: 'Saved to ${subjectId[0].toUpperCase()}${subjectId.substring(1)}',
      subjectId: subjectId,
    );
  }

  Future<void> updateNote({
    required String uid,
    required String noteId,
    required String subjectId,
    required String title,
    required String content,
  }) async {
    await _userDoc(uid)
        .collection(AppConstants.notesSubcollection)
        .doc(noteId)
        .update({
      'subjectId': subjectId,
      'title': title.trim(),
      'content': content.trim(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> deleteNote({
    required String uid,
    required String noteId,
  }) async {
    await _userDoc(uid)
        .collection(AppConstants.notesSubcollection)
        .doc(noteId)
        .delete();
  }

  // ---------------------------------------------------------------------------
  // Online Tests & Student Attempts
  // ---------------------------------------------------------------------------

  Stream<List<OnlineTest>> streamTests() {
    return _db
        .collection(AppConstants.testsCollection)
        .snapshots()
        .map((snap) {
      final items = snap.docs.map(OnlineTest.fromFirestore).toList()
        ..sort((a, b) => a.scheduledAt.compareTo(b.scheduledAt));
      return items;
    });
  }

  Stream<List<TestAttempt>> streamTestAttempts(String uid) {
    return _userDoc(uid)
        .collection(AppConstants.testAttemptsSubcollection)
        .snapshots()
        .map((snap) {
      final items = snap.docs.map(TestAttempt.fromFirestore).toList()
        ..sort((a, b) => b.completedAt.compareTo(a.completedAt));
      return items;
    });
  }

  Future<void> saveTestAttempt({
    required String uid,
    required OnlineTest test,
    required int correctAnswers,
    required int totalQuestions,
    required int durationSeconds,
  }) async {
    await _userDoc(uid).collection(AppConstants.testAttemptsSubcollection).add({
      'testId': test.id,
      'title': test.title,
      'subjectId': test.subjectId,
      'correctAnswers': correctAnswers,
      'totalQuestions': totalQuestions,
      'durationSeconds': durationSeconds,
      'completedAt': FieldValue.serverTimestamp(),
    });

    final pct = totalQuestions > 0
        ? ((correctAnswers / totalQuestions) * 100).round()
        : 0;
    await logActivity(
      uid: uid,
      type: 'test',
      title: 'Completed ${test.title}',
      subtitle: 'Scored $correctAnswers/$totalQuestions ($pct%)',
      subjectId: test.subjectId,
    );
  }

  // ---------------------------------------------------------------------------
  // Activity Log (`users/{uid}/activity/{id}`)
  // ---------------------------------------------------------------------------

  Stream<List<ActivityItem>> streamActivity(String uid, {int limit = 12}) {
    return _userDoc(uid)
        .collection(AppConstants.activitySubcollection)
        .snapshots()
        .map((snap) {
      final items = snap.docs.map(ActivityItem.fromFirestore).toList()
        ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
      return items.take(limit).toList();
    });
  }

  Future<void> logActivity({
    required String uid,
    required String type,
    required String title,
    required String subtitle,
    String? subjectId,
  }) async {
    await _userDoc(uid).collection(AppConstants.activitySubcollection).add({
      'type': type,
      'title': title,
      'subtitle': subtitle,
      'subjectId': subjectId,
      'timestamp': FieldValue.serverTimestamp(),
    });
  }

  // ---------------------------------------------------------------------------
  // Public Announcements & Study Resources
  // ---------------------------------------------------------------------------

  Stream<List<AnnouncementItem>> streamAnnouncements() {
    return _db
        .collection(AppConstants.announcementsCollection)
        .snapshots()
        .map((snap) {
      final items = snap.docs.map(AnnouncementItem.fromFirestore).toList()
        ..sort((a, b) {
          if (a.isPinned != b.isPinned) return a.isPinned ? -1 : 1;
          return b.publishedAt.compareTo(a.publishedAt);
        });
      return items;
    });
  }

  Stream<List<StudyResource>> streamResources({String? subjectId}) {
    final collection = _db.collection(AppConstants.resourcesCollection);
    final query = subjectId != null
        ? collection.where('subjectId', isEqualTo: subjectId)
        : collection;

    return query.snapshots().map((snap) {
      return snap.docs.map(StudyResource.fromFirestore).toList();
    });
  }

  // ---------------------------------------------------------------------------
  // AI Study Assistant History (`users/{uid}/aiChats/{id}`)
  // ---------------------------------------------------------------------------

  Stream<List<AiChatMessage>> streamAiMessages(String uid) {
    return _userDoc(uid)
        .collection(AppConstants.aiChatsSubcollection)
        .snapshots()
        .map((snap) {
      final items = snap.docs.map(AiChatMessage.fromFirestore).toList()
        ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
      return items;
    });
  }

  Future<void> addAiMessage({
    required String uid,
    required String role,
    required String content,
    String? subjectId,
  }) async {
    await _userDoc(uid).collection(AppConstants.aiChatsSubcollection).add({
      'role': role,
      'content': content.trim(),
      'subjectId': subjectId,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> clearAiMessages(String uid) async {
    final snap =
        await _userDoc(uid).collection(AppConstants.aiChatsSubcollection).get();
    final batch = _db.batch();
    for (final doc in snap.docs) {
      batch.delete(doc.reference);
    }
    await batch.commit();
  }
}
