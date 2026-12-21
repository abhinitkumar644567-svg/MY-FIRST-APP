import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';

import '../core/constants/app_constants.dart';
import '../models/study_models.dart';
import '../models/user_profile.dart';
import 'auth_service.dart';
import 'firestore_service.dart';

/// In-memory service implementations used ONLY when compiled with
/// `--dart-define=DEFER_AUTH=true` so the APK opens directly to the NTPS UI
/// without crashing on uninitialized Firebase instances.
class LocalPreviewFirestoreService implements FirestoreService {
  LocalPreviewFirestoreService()
      : _profile = UserProfile(
          uid: previewUid,
          fullName: 'Student',
          email: 'Preview mode (Auth deferred)',
          createdAt: DateTime.now(),
          lastLogin: DateTime.now(),
          role: AppConstants.defaultRole,
          accountStatus: AppConstants.defaultAccountStatus,
          grade: 'Class 12',
          board: 'CBSE',
          goal: 'Authentication is deferred for this APK preview build.',
          profileCompleted: true,
        );

  static const String previewUid = 'local-preview';

  UserProfile _profile;
  final Map<String, SubjectProgress> _progress = {};
  final List<StudyNote> _notes = [];
  final List<TestAttempt> _attempts = [];
  final List<ActivityItem> _activity = [];
  final List<AiChatMessage> _aiMessages = [];
  int _idCounter = 1;

  final _profileCtrl = StreamController<UserProfile?>.broadcast();
  final _progressCtrl =
      StreamController<Map<String, SubjectProgress>>.broadcast();
  final _notesCtrl = StreamController<List<StudyNote>>.broadcast();
  final _attemptsCtrl = StreamController<List<TestAttempt>>.broadcast();
  final _activityCtrl = StreamController<List<ActivityItem>>.broadcast();
  final _aiCtrl = StreamController<List<AiChatMessage>>.broadcast();

  String _nextId(String prefix) => '${prefix}_${_idCounter++}';

  @override
  Stream<UserProfile?> streamUserProfile(String uid) async* {
    yield _profile;
    yield* _profileCtrl.stream;
  }

  @override
  Future<UserProfile?> fetchUserProfile(String uid) async => _profile;

  @override
  Future<void> createUserProfile(UserProfile profile) async {
    _profile = profile;
    _profileCtrl.add(_profile);
  }

  @override
  Future<void> touchLastLogin(String uid) async {
    _profile = _profile.copyWith(lastLogin: DateTime.now());
    _profileCtrl.add(_profile);
  }

  @override
  Future<void> updateUserProfile({
    required String uid,
    required String fullName,
    String? grade,
    String? board,
    String? goal,
    String? profileImage,
    bool? profileCompleted,
  }) async {
    _profile = _profile.copyWith(
      fullName: fullName.trim(),
      grade: grade?.trim(),
      board: board?.trim(),
      goal: goal?.trim(),
      profileImage: profileImage?.trim(),
      profileCompleted: profileCompleted,
      lastLogin: DateTime.now(),
    );
    _profileCtrl.add(_profile);
  }

  @override
  Stream<Map<String, SubjectProgress>> streamSubjectProgress(
    String uid,
  ) async* {
    yield Map.unmodifiable(_progress);
    yield* _progressCtrl.stream;
  }

  @override
  Future<void> saveSubjectProgress({
    required String uid,
    required String subjectId,
    required int completedChapters,
    required int totalChapters,
    required String lastTopic,
  }) async {
    _progress[subjectId] = SubjectProgress(
      subjectId: subjectId,
      completedChapters: completedChapters.clamp(0, totalChapters),
      totalChapters: totalChapters,
      lastTopic: lastTopic.trim(),
      updatedAt: DateTime.now(),
    );
    _progressCtrl.add(Map.unmodifiable(_progress));
    await logActivity(
      uid: uid,
      type: 'progress',
      title:
          'Updated ${subjectId[0].toUpperCase()}${subjectId.substring(1)} progress',
      subtitle: '$completedChapters of $totalChapters chapters · $lastTopic',
      subjectId: subjectId,
    );
  }

  @override
  Stream<List<StudyNote>> streamNotes(String uid, {String? subjectId}) async* {
    List<StudyNote> filtered() {
      final list = subjectId == null
          ? List<StudyNote>.from(_notes)
          : _notes.where((n) => n.subjectId == subjectId).toList();
      list.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      return list;
    }

    yield filtered();
    yield* _notesCtrl.stream.map((_) => filtered());
  }

  @override
  Future<void> createNote({
    required String uid,
    required String subjectId,
    required String title,
    required String content,
  }) async {
    final now = DateTime.now();
    _notes.add(
      StudyNote(
        id: _nextId('note'),
        subjectId: subjectId,
        title: title.trim(),
        content: content.trim(),
        createdAt: now,
        updatedAt: now,
      ),
    );
    _notesCtrl.add(List.unmodifiable(_notes));
    await logActivity(
      uid: uid,
      type: 'note',
      title: 'Added note: ${title.trim()}',
      subtitle: 'Saved locally (preview mode)',
      subjectId: subjectId,
    );
  }

  @override
  Future<void> updateNote({
    required String uid,
    required String noteId,
    required String subjectId,
    required String title,
    required String content,
  }) async {
    final index = _notes.indexWhere((n) => n.id == noteId);
    if (index == -1) return;
    final prev = _notes[index];
    _notes[index] = StudyNote(
      id: prev.id,
      subjectId: subjectId,
      title: title.trim(),
      content: content.trim(),
      createdAt: prev.createdAt,
      updatedAt: DateTime.now(),
    );
    _notesCtrl.add(List.unmodifiable(_notes));
  }

  @override
  Future<void> deleteNote({
    required String uid,
    required String noteId,
  }) async {
    _notes.removeWhere((n) => n.id == noteId);
    _notesCtrl.add(List.unmodifiable(_notes));
  }

  @override
  Stream<List<OnlineTest>> streamTests() => Stream.value(const <OnlineTest>[]);

  @override
  Stream<List<TestAttempt>> streamTestAttempts(String uid) async* {
    yield List.unmodifiable(_attempts);
    yield* _attemptsCtrl.stream;
  }

  @override
  Future<void> saveTestAttempt({
    required String uid,
    required OnlineTest test,
    required int correctAnswers,
    required int totalQuestions,
    required int durationSeconds,
  }) async {
    _attempts.insert(
      0,
      TestAttempt(
        id: _nextId('attempt'),
        testId: test.id,
        title: test.title,
        subjectId: test.subjectId,
        correctAnswers: correctAnswers,
        totalQuestions: totalQuestions,
        durationSeconds: durationSeconds,
        completedAt: DateTime.now(),
      ),
    );
    _attemptsCtrl.add(List.unmodifiable(_attempts));
  }

  @override
  Stream<List<ActivityItem>> streamActivity(
    String uid, {
    int limit = 12,
  }) async* {
    yield _activity.take(limit).toList();
    yield* _activityCtrl.stream.map((list) => list.take(limit).toList());
  }

  @override
  Future<void> logActivity({
    required String uid,
    required String type,
    required String title,
    required String subtitle,
    String? subjectId,
  }) async {
    _activity.insert(
      0,
      ActivityItem(
        id: _nextId('act'),
        type: type,
        title: title,
        subtitle: subtitle,
        subjectId: subjectId,
        timestamp: DateTime.now(),
      ),
    );
    _activityCtrl.add(List.unmodifiable(_activity));
  }

  @override
  Stream<List<AnnouncementItem>> streamAnnouncements() =>
      Stream.value(const <AnnouncementItem>[]);

  @override
  Stream<List<StudyResource>> streamResources({String? subjectId}) =>
      Stream.value(const <StudyResource>[]);

  @override
  Stream<List<AiChatMessage>> streamAiMessages(String uid) async* {
    yield List.unmodifiable(_aiMessages);
    yield* _aiCtrl.stream;
  }

  @override
  Future<void> addAiMessage({
    required String uid,
    required String role,
    required String content,
    String? subjectId,
  }) async {
    _aiMessages.add(
      AiChatMessage(
        id: _nextId('msg'),
        role: role,
        content: content.trim(),
        subjectId: subjectId,
        createdAt: DateTime.now(),
      ),
    );
    _aiCtrl.add(List.unmodifiable(_aiMessages));
  }

  @override
  Future<void> clearAiMessages(String uid) async {
    _aiMessages.clear();
    _aiCtrl.add(const []);
  }
}

/// No-op AuthService used only when `DEFER_AUTH=true`.
class LocalPreviewAuthService implements AuthService {
  const LocalPreviewAuthService();

  @override
  Stream<User?> get authStateChanges => const Stream<User?>.empty();

  @override
  User? get currentUser => null;

  @override
  Future<String?> getIdToken() async => null;

  @override
  Future<UserCredential> registerWithEmail({
    required String fullName,
    required String email,
    required String password,
  }) async {
    throw const AuthFailure(
      'Authentication is deferred in this preview build.',
    );
  }

  @override
  Future<UserCredential> signInWithEmail({
    required String email,
    required String password,
    required bool rememberLogin,
  }) async {
    throw const AuthFailure(
      'Authentication is deferred in this preview build.',
    );
  }

  @override
  Future<UserCredential?> signInWithGoogle() async {
    throw const AuthFailure(
      'Authentication is deferred in this preview build.',
    );
  }

  @override
  Future<void> sendPasswordResetEmail(String email) async {
    throw const AuthFailure(
      'Authentication is deferred in this preview build.',
    );
  }

  @override
  Future<void> updateDisplayName(String fullName) async {}

  @override
  Future<void> signOut() async {}
}
