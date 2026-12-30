import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';

import '../core/constants/app_constants.dart';
import '../models/ai_quota.dart';
import '../models/chat_models.dart';
import '../models/leaderboard_models.dart';
import '../models/study_models.dart';
import '../models/user_profile.dart';
import 'auth_service.dart';
import 'firestore_service.dart';

/// In-memory service implementations used ONLY when compiled with
/// `--dart-define=DEFER_AUTH=true` or during widget tests.
class LocalPreviewFirestoreService implements FirestoreService {
  LocalPreviewFirestoreService()
      : _profile = UserProfile(
          uid: previewUid,
          fullName: 'Student',
          email: 'Preview mode (Auth deferred)',
          phone: '+910000000000',
          createdAt: DateTime.now(),
          lastLogin: DateTime.now(),
          role: AppConstants.defaultRole,
          accountStatus: AppConstants.defaultAccountStatus,
          grade: 'Class 12',
          board: 'CBSE',
          section: 'General',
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
  final Map<String, int> _aiQuotaUsed = {};
  final List<DirectoryUser> _directory = [];
  final Map<String, DirectChatRoom> _directRooms = {};
  final Map<String, UserContact> _contacts = {};
  final Map<String, List<ChatMessage>> _directMessages = {};
  final List<ChatMessage> _groupMessages = [];
  GroupChatSummary? _groupSummary;
  int _idCounter = 1;

  final _profileCtrl = StreamController<UserProfile?>.broadcast();
  final _progressCtrl =
      StreamController<Map<String, SubjectProgress>>.broadcast();
  final _notesCtrl = StreamController<List<StudyNote>>.broadcast();
  final _attemptsCtrl = StreamController<List<TestAttempt>>.broadcast();
  final _activityCtrl = StreamController<List<ActivityItem>>.broadcast();
  final _aiCtrl = StreamController<List<AiChatMessage>>.broadcast();
  final _aiQuotaCtrl = StreamController<AiQuotaStatus>.broadcast();
  final _dirCtrl = StreamController<List<DirectoryUser>>.broadcast();
  final _roomsCtrl = StreamController<List<DirectChatRoom>>.broadcast();
  final _contactsCtrl = StreamController<List<UserContact>>.broadcast();
  final _directMsgCtrl = StreamController<String>.broadcast();
  final _groupMsgCtrl = StreamController<List<ChatMessage>>.broadcast();
  final _groupSummaryCtrl = StreamController<GroupChatSummary?>.broadcast();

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
  Future<void> syncDirectoryOnly(UserProfile profile) async {}

  @override
  Future<void> updateUserProfile({
    required String uid,
    required String fullName,
    String? phone,
    String? grade,
    String? track,
    String? selectedClass,
    String? trackKey,
    String? board,
    String? section,
    String? school,
    String? city,
    String? goal,
    String? profileImage,
    bool? profileCompleted,
  }) async {
    _profile = _profile.copyWith(
      fullName: fullName.trim(),
      phone: phone?.trim(),
      grade: grade?.trim(),
      track: track?.trim(),
      selectedClass: selectedClass?.trim(),
      trackKey: trackKey?.trim().toUpperCase(),
      board: board?.trim(),
      section: section?.trim(),
      school: school?.trim(),
      city: city?.trim(),
      goal: goal?.trim(),
      profileImage: profileImage?.trim(),
      profileCompleted: profileCompleted,
      lastLogin: DateTime.now(),
    );
    _profileCtrl.add(_profile);
  }

  @override
  Future<void> updateUserTrack({
    required String uid,
    required String trackKey,
    required String selectedClass,
  }) async {
    final normalized = trackKey.trim().toUpperCase();
    _profile = _profile.copyWith(
      track: normalized,
      trackKey: normalized,
      selectedClass: selectedClass.trim(),
      grade: selectedClass.trim(),
      lastLogin: DateTime.now(),
    );
    _profileCtrl.add(_profile);
  }

  @override
  Stream<List<DirectoryUser>> streamUserDirectory() async* {
    yield List.unmodifiable(_directory);
    yield* _dirCtrl.stream;
  }

  @override
  Future<DirectoryPage> fetchUserDirectoryPage({
    int limit = 25,
    Object? startAfter,
    String? excludeUid,
  }) async {
    final sorted = List<DirectoryUser>.from(_directory)
      ..removeWhere(
        (u) =>
            u.accountStatus != 'active' ||
            (excludeUid != null && u.uid == excludeUid),
      )
      ..sort(
        (a, b) => a.fullName.toLowerCase().compareTo(b.fullName.toLowerCase()),
      );
    final offset = startAfter is int ? startAfter : 0;
    if (offset >= sorted.length) {
      return DirectoryPage(
        users: const [],
        lastCursor: offset,
        hasMore: false,
      );
    }
    final end = (offset + limit.clamp(1, 50)).clamp(0, sorted.length);
    return DirectoryPage(
      users: sorted.sublist(offset, end),
      lastCursor: end,
      hasMore: end < sorted.length,
    );
  }

  @override
  Future<List<DirectoryUser>> searchUserDirectory({
    required String query,
    int limit = 25,
    String? excludeUid,
  }) async {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const [];
    return _directory
        .where(
          (u) =>
              u.accountStatus == 'active' &&
              (excludeUid == null || u.uid != excludeUid) &&
              (u.uid.toLowerCase() == q ||
                  u.fullName.toLowerCase().contains(q) ||
                  u.grade.toLowerCase().contains(q) ||
                  u.board.toLowerCase().contains(q)),
        )
        .take(limit.clamp(1, 50))
        .toList();
  }

  @override
  Stream<List<UserContact>> streamUserContacts(String uid) async* {
    List<UserContact> list() => _contacts.values.toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    yield list();
    yield* _contactsCtrl.stream.map((_) => list());
  }

  @override
  Stream<List<DirectChatRoom>> streamDirectChats(String uid) async* {
    List<DirectChatRoom> list() => _directRooms.values.toList()
      ..sort((a, b) => b.lastMessageAt.compareTo(a.lastMessageAt));
    yield list();
    yield* _roomsCtrl.stream.map((_) => list());
  }

  @override
  Future<String> ensureDirectChat({
    required UserProfile me,
    required DirectoryUser peer,
  }) async {
    final chatId = FirestoreService.directChatIdFor(me.uid, peer.uid);
    final now = DateTime.now();
    _directRooms.putIfAbsent(
      chatId,
      () => DirectChatRoom(
        chatId: chatId,
        participants: [me.uid, peer.uid]..sort(),
        participantNames: {me.uid: me.fullName, peer.uid: peer.fullName},
        participantGrades: {me.uid: me.grade ?? 'Student', peer.uid: peer.grade},
        participantEmails: {
          if (me.email.trim().isNotEmpty) me.uid: me.email.trim().toLowerCase(),
        },
        lastMessageAt: now,
        createdAt: now,
      ),
    );
    _contacts.putIfAbsent(
      peer.uid,
      () => UserContact(
        peerUid: peer.uid,
        chatId: chatId,
        displayName: peer.fullName,
        grade: peer.grade,
        updatedAt: now,
        createdAt: now,
      ),
    );
    _roomsCtrl.add(_directRooms.values.toList());
    _contactsCtrl.add(_contacts.values.toList());
    return chatId;
  }

  @override
  Stream<List<ChatMessage>> streamDirectMessages(String chatId) async* {
    yield List.unmodifiable(_directMessages[chatId] ?? const []);
    yield* _directMsgCtrl.stream
        .where((id) => id == chatId)
        .map((_) => List.unmodifiable(_directMessages[chatId] ?? const []));
  }

  @override
  Future<void> sendDirectMessage({
    required String chatId,
    required UserProfile sender,
    required String peerUid,
    required String peerName,
    required String peerGrade,
    required String text,
  }) async {
    final msg = ChatMessage(
      id: _nextId('dm'),
      senderId: sender.uid,
      senderName: sender.fullName,
      senderGrade: sender.grade ?? 'Student',
      text: text.trim(),
      createdAt: DateTime.now(),
    );
    _directMessages.putIfAbsent(chatId, () => []).add(msg);
    _directRooms[chatId] = DirectChatRoom(
      chatId: chatId,
      participants: [sender.uid, peerUid]..sort(),
      participantNames: {sender.uid: sender.fullName, peerUid: peerName},
      participantGrades: {sender.uid: sender.grade ?? 'Student', peerUid: peerGrade},
      participantEmails: {
        if (sender.email.trim().isNotEmpty)
          sender.uid: sender.email.trim().toLowerCase(),
      },
      lastMessage: msg.text,
      lastSenderId: sender.uid,
      lastMessageAt: msg.createdAt,
    );
    _contacts[peerUid] = UserContact(
      peerUid: peerUid,
      chatId: chatId,
      displayName: peerName,
      grade: peerGrade,
      lastMessage: msg.text,
      lastSenderId: sender.uid,
      updatedAt: msg.createdAt,
    );
    _directMsgCtrl.add(chatId);
    _roomsCtrl.add(_directRooms.values.toList());
    _contactsCtrl.add(_contacts.values.toList());
  }

  @override
  Future<void> deleteDirectMessage({
    required String chatId,
    required String messageId,
  }) async {
    _directMessages[chatId]?.removeWhere((m) => m.id == messageId);
    _directMsgCtrl.add(chatId);
  }

  @override
  Future<void> deleteDirectMessageForMe({
    required String chatId,
    required String messageId,
    required String uid,
  }) async {
    final list = _directMessages[chatId];
    if (list == null) return;
    final idx = list.indexWhere((m) => m.id == messageId);
    if (idx == -1) return;
    final updated = {...list[idx].deletedFor, uid}.toList();
    list[idx] = list[idx].copyWith(deletedFor: updated);
    _directMsgCtrl.add(chatId);
  }

  @override
  Future<void> undoDeleteDirectMessageForMe({
    required String chatId,
    required String messageId,
    required String uid,
  }) async {
    final list = _directMessages[chatId];
    if (list == null) return;
    final idx = list.indexWhere((m) => m.id == messageId);
    if (idx == -1) return;
    final updated = list[idx].deletedFor.where((id) => id != uid).toList();
    list[idx] = list[idx].copyWith(deletedFor: updated);
    _directMsgCtrl.add(chatId);
  }

  @override
  Future<void> deleteDirectMessageForEveryone({
    required String chatId,
    required String messageId,
    required String deletedBy,
  }) async {
    final list = _directMessages[chatId];
    if (list == null) return;
    final idx = list.indexWhere((m) => m.id == messageId);
    if (idx == -1) return;
    list[idx] = list[idx].copyWith(
      isDeleted: true,
      deletedBy: deletedBy,
      deletedAt: DateTime.now(),
      text: '',
    );
    _directMsgCtrl.add(chatId);
  }

  @override
  Stream<GroupChatSummary?> streamGroupSummary({
    String roomId = AppConstants.globalGroupRoomId,
  }) async* {
    yield _groupSummary;
    yield* _groupSummaryCtrl.stream;
  }

  @override
  Stream<List<ChatMessage>> streamGroupMessages({
    String roomId = AppConstants.globalGroupRoomId,
  }) async* {
    yield List.unmodifiable(_groupMessages);
    yield* _groupMsgCtrl.stream;
  }

  @override
  Future<void> sendGroupMessage({
    required UserProfile sender,
    required String text,
    String roomId = AppConstants.globalGroupRoomId,
  }) async {
    final msg = ChatMessage(
      id: _nextId('gm'),
      senderId: sender.uid,
      senderName: sender.fullName,
      senderGrade: sender.grade ?? 'Student',
      text: text.trim(),
      createdAt: DateTime.now(),
    );
    _groupMessages.add(msg);
    _groupSummary = GroupChatSummary(
      roomId: roomId,
      title: 'AARTAV Community',
      lastMessage: msg.text,
      lastSenderName: msg.senderName,
      lastMessageAt: msg.createdAt,
    );
    _groupMsgCtrl.add(List.unmodifiable(_groupMessages));
    _groupSummaryCtrl.add(_groupSummary);
  }

  @override
  Future<void> deleteGroupMessage({
    required String messageId,
    String roomId = AppConstants.globalGroupRoomId,
  }) async {
    _groupMessages.removeWhere((m) => m.id == messageId);
    _groupMsgCtrl.add(List.unmodifiable(_groupMessages));
  }

  @override
  Future<void> deleteGroupMessageForMe({
    required String messageId,
    required String uid,
    String roomId = AppConstants.globalGroupRoomId,
  }) async {
    final idx = _groupMessages.indexWhere((m) => m.id == messageId);
    if (idx == -1) return;
    final updated = {..._groupMessages[idx].deletedFor, uid}.toList();
    _groupMessages[idx] = _groupMessages[idx].copyWith(deletedFor: updated);
    _groupMsgCtrl.add(List.unmodifiable(_groupMessages));
  }

  @override
  Future<void> undoDeleteGroupMessageForMe({
    required String messageId,
    required String uid,
    String roomId = AppConstants.globalGroupRoomId,
  }) async {
    final idx = _groupMessages.indexWhere((m) => m.id == messageId);
    if (idx == -1) return;
    final updated =
        _groupMessages[idx].deletedFor.where((id) => id != uid).toList();
    _groupMessages[idx] = _groupMessages[idx].copyWith(deletedFor: updated);
    _groupMsgCtrl.add(List.unmodifiable(_groupMessages));
  }

  @override
  Future<void> deleteGroupMessageForEveryone({
    required String messageId,
    required String deletedBy,
    String roomId = AppConstants.globalGroupRoomId,
  }) async {
    final idx = _groupMessages.indexWhere((m) => m.id == messageId);
    if (idx == -1) return;
    _groupMessages[idx] = _groupMessages[idx].copyWith(
      isDeleted: true,
      deletedBy: deletedBy,
      deletedAt: DateTime.now(),
      text: '',
    );
    _groupMsgCtrl.add(List.unmodifiable(_groupMessages));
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
  Stream<List<OnlineTest>> streamTests({
    bool includeDrafts = false,
    String? track,
  }) =>
      Stream.value(const <OnlineTest>[]);

  @override
  Future<String> createManualTest({
    required String uid,
    required String creatorEmail,
    required String title,
    required String subjectId,
    required String trackKey,
    required String examValue,
    required String legacyExamType,
    String description = '',
    int durationMinutes = 60,
    int totalMarks = 100,
    String category = 'mock_test',
  }) async =>
      _nextId('manual_test');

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
  Stream<List<StudyResource>> streamResources({
    String? subjectId,
    String? track,
  }) =>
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

  @override
  Stream<AiQuotaStatus> streamAiQuota(
    String uid, {
    int limit = AppConstants.dailySharedAiLimit,
  }) async* {
    final key = '${uid}_${AiQuotaStatus.todayUtcKey()}';
    yield AiQuotaStatus(
      dateKey: AiQuotaStatus.todayUtcKey(),
      used: _aiQuotaUsed[key] ?? 0,
      limit: limit,
    );
    yield* _aiQuotaCtrl.stream;
  }

  @override
  Future<AiQuotaStatus?> tryConsumeAiQuota(
    String uid, {
    int limit = AppConstants.dailySharedAiLimit,
  }) async {
    final dateKey = AiQuotaStatus.todayUtcKey();
    final key = '${uid}_$dateKey';
    final current = _aiQuotaUsed[key] ?? 0;
    if (current >= limit) return null;
    final next = current + 1;
    _aiQuotaUsed[key] = next;
    final status = AiQuotaStatus(dateKey: dateKey, used: next, limit: limit);
    _aiQuotaCtrl.add(status);
    return status;
  }

  @override
  Future<void> updateUserAvatar({
    required String uid,
    String? avatarId,
    String? profileImage,
  }) async {
    _profile = _profile.copyWith(
      avatarId: avatarId,
      profileImage: profileImage,
      clearAvatarId: avatarId == null || avatarId.isEmpty,
      clearProfileImage: profileImage == null || profileImage.isEmpty,
    );
    _profileCtrl.add(_profile);
  }

  @override
  Stream<List<LeaderboardEntry>> streamLeaderboard({
    required LeaderboardVisibility visibilityTier,
    required String myUid,
  }) async* {
    yield [
      LeaderboardEntry(
        uid: myUid,
        visibilityTier: visibilityTier,
        displayName: visibilityTier == LeaderboardVisibility.full
            ? _profile.fullName
            : _profile.initials,
        shortInfo: visibilityTier == LeaderboardVisibility.full
            ? _profile.shortAcademicInfo
            : '',
        avatarId: _profile.avatarId,
        profileImage: _profile.profileImage,
        totalPoints: 0,
        mathCorrect: 0,
        notesCompleted: 0,
        chaptersCompleted: 0,
        updatedAt: DateTime.now(),
      ),
    ];
  }

  @override
  Stream<LeaderboardEntry?> streamLeaderboardEntry(String uid) async* {
    yield null;
  }

  @override
  Future<void> addFcmToken(String uid, String token) async {}

  @override
  Future<void> removeFcmToken(String uid, String token) async {}

  @override
  Future<int> batchSyncPointsAndLeaderboard({
    required UserProfile profile,
    required List<PointEvent> pendingEvents,
    required LeaderboardVisibility visibilityTier,
  }) async =>
      0;

  /// Closes all broadcast stream controllers to avoid memory leaks.
  void dispose() {
    _profileCtrl.close();
    _progressCtrl.close();
    _notesCtrl.close();
    _attemptsCtrl.close();
    _activityCtrl.close();
    _aiCtrl.close();
    _aiQuotaCtrl.close();
    _dirCtrl.close();
    _roomsCtrl.close();
    _directMsgCtrl.close();
    _groupMsgCtrl.close();
    _groupSummaryCtrl.close();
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
  Future<String?> getIdToken({bool forceRefresh = false}) async => null;

  @override
  void warmUpTokenInBackground() {}

  @override
  Future<UserCredential> registerWithEmail({
    required String fullName,
    required String phone,
    required String grade,
    required String board,
    String? section,
    String? school,
    String? city,
    String? goal,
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
  Future<UserCredential?> signInWithGoogle({String? loginHint}) async {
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
  Future<void> sendSignInEmailLink(String email) async {
    throw const AuthFailure(
      'Authentication is deferred in this preview build.',
    );
  }

  @override
  Future<UserCredential> completeSignInWithEmailLink({
    required String email,
    required String emailLink,
  }) async {
    throw const AuthFailure(
      'Authentication is deferred in this preview build.',
    );
  }

  @override
  List<String> get linkedProviderIds => const [];

  @override
  Future<void> linkGoogleAccount() async {
    throw const AuthFailure(
      'Authentication is deferred in this preview build.',
    );
  }

  @override
  Future<void> linkEmailPasswordAccount({required String password}) async {
    throw const AuthFailure(
      'Authentication is deferred in this preview build.',
    );
  }

  @override
  Future<void> sendEmailVerification() async {}

  @override
  Future<void> updateDisplayName(String fullName) async {}

  @override
  Future<void> ensureProfileSynced(User user) async {}

  @override
  void setBeforeSignOut(Future<void> Function(String uid)? callback) {}

  @override
  Future<void> signOut() async {}
}
