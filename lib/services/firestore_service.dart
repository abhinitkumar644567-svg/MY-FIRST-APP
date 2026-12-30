import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../core/constants/app_constants.dart';
import '../core/constants/app_subjects.dart';
import '../models/ai_quota.dart';
import '../models/chat_models.dart';
import '../models/leaderboard_models.dart';
import '../models/study_models.dart';
import '../models/user_profile.dart';

/// One cursor-paginated batch of non-PII registered users from `userDirectory`.
class DirectoryPage {
  const DirectoryPage({
    required this.users,
    required this.lastCursor,
    required this.hasMore,
  });

  final List<DirectoryUser> users;
  final Object? lastCursor;
  final bool hasMore;
}

/// Encapsulates all Cloud Firestore reads, streams, and permitted mutations.
class FirestoreService {
  FirestoreService({FirebaseFirestore? firestore})
      : _db = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;

  DocumentReference<Map<String, dynamic>> _userDoc(String uid) =>
      _db.collection(AppConstants.usersCollection).doc(uid);

  DocumentReference<Map<String, dynamic>> _dirDoc(String uid) =>
      _db.collection(AppConstants.userDirectoryCollection).doc(uid);

  /// Deterministic sorted room ID so any two students always share 1 room.
  static String directChatIdFor(String uidA, String uidB) {
    final ids = [uidA.trim(), uidB.trim()]..sort();
    return ids.join('_');
  }

  static String _clip(String value, int maxLen) {
    final trimmed = value.trim();
    if (trimmed.length <= maxLen) return trimmed;
    return trimmed.substring(0, maxLen);
  }

  // ---------------------------------------------------------------------------
  // Private User Profile (`users/{uid}`) + Public Directory (`userDirectory/{uid}`)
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

  /// Atomically creates private `users/{uid}` and public `userDirectory/{uid}`.
  Future<void> createUserProfile(UserProfile profile) async {
    final batch = _db.batch();
    batch.set(_userDoc(profile.uid), profile.toCreateMap());
    batch.set(_dirDoc(profile.uid), profile.toDirectoryMap());
    await batch.commit();
  }

  /// Safely updates `lastLogin` and `lastSeen` without crashing if docs do not exist yet.
  Future<void> touchLastLogin(String uid) async {
    final snaps = await Future.wait([
      _userDoc(uid).get(),
      _dirDoc(uid).get(),
    ]);
    final batch = _db.batch();
    var hasWrites = false;
    if (snaps[0].exists) {
      batch.update(_userDoc(uid), {'lastLogin': FieldValue.serverTimestamp()});
      hasWrites = true;
    }
    if (snaps[1].exists) {
      batch.update(_dirDoc(uid), {'lastSeen': FieldValue.serverTimestamp()});
      hasWrites = true;
    }
    if (hasWrites) await batch.commit();
  }

  /// Ensures a user's public chat-safe directory document exists without
  /// modifying private fields in `users/{uid}`.
  Future<void> syncDirectoryOnly(UserProfile profile) async {
    await _dirDoc(profile.uid).set(profile.toDirectoryMap());
  }

  /// Updates permitted private profile fields and keeps public directory in sync.
  /// Never modifies `role`, `uid`, `email`, `createdAt`, or `accountStatus`.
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
    final cleanName = fullName.trim();
    final resolvedTrackKey = (trackKey?.trim().isNotEmpty ?? false)
        ? trackKey!.trim().toUpperCase()
        : (track?.trim().isNotEmpty ?? false)
            ? track!.trim().toUpperCase()
            : null;
    final updates = <String, dynamic>{
      'fullName': cleanName,
      if (phone != null) 'phone': phone.trim(),
      if (grade != null) 'grade': grade.trim(),
      if (track != null) 'track': track.trim(),
      if (selectedClass != null) 'selectedClass': selectedClass.trim(),
      if (resolvedTrackKey != null) 'trackKey': resolvedTrackKey,
      if (board != null) 'board': board.trim(),
      if (section != null) 'section': section.trim(),
      if (school != null) 'school': school.trim(),
      if (city != null) 'city': city.trim(),
      if (goal != null) 'goal': goal.trim(),
      if (profileImage != null) 'profileImage': profileImage.trim(),
      'profileCompleted': ?profileCompleted,
      'lastLogin': FieldValue.serverTimestamp(),
    };

    final dirData = <String, dynamic>{
      'uid': uid,
      'fullName': cleanName.isEmpty ? 'Student' : cleanName,
      'profileImage': profileImage?.trim().isNotEmpty == true
          ? profileImage!.trim()
          : null,
      'grade': (grade?.trim().isNotEmpty ?? false)
          ? grade!.trim()
          : (selectedClass?.trim().isNotEmpty ?? false)
              ? selectedClass!.trim()
              : 'Student',
      'board': (board?.trim().isNotEmpty ?? false) ? board!.trim() : '',
      'section': (section?.trim().isNotEmpty ?? false) ? section!.trim() : '',
      'accountStatus': AppConstants.defaultAccountStatus,
      'lastSeen': FieldValue.serverTimestamp(),
    };

    final batch = _db.batch();
    batch.update(_userDoc(uid), updates);
    batch.set(_dirDoc(uid), dirData);
    await batch.commit();
  }

  /// Quickly updates the user's active Class / Exam Track in Firestore so
  /// Profile and Study react immediately without app restart.
  Future<void> updateUserTrack({
    required String uid,
    required String trackKey,
    required String selectedClass,
  }) async {
    final normalized = trackKey.trim().toUpperCase();
    final batch = _db.batch();
    batch.set(
      _userDoc(uid),
      {
        'track': normalized,
        'trackKey': normalized,
        'selectedClass': selectedClass.trim(),
        'grade': selectedClass.trim(),
        'lastLogin': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );
    batch.set(
      _dirDoc(uid),
      {
        'grade': selectedClass.trim(),
        'lastSeen': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );
    await batch.commit();
  }

  // ---------------------------------------------------------------------------
  // Public Directory & WhatsApp-style Chat (`userDirectory`, `chats`, `groupChats`)
  // ---------------------------------------------------------------------------

  @Deprecated(
    'Unbounded collection stream — use fetchUserDirectoryPage or searchUserDirectory for 50k+ scalability.',
  )
  Stream<List<DirectoryUser>> streamUserDirectory() {
    return _db
        .collection(AppConstants.userDirectoryCollection)
        .orderBy('fullName')
        .limit(50)
        .snapshots()
        .map((snap) {
      final list = snap.docs
          .map(DirectoryUser.fromFirestore)
          .where((u) => u.accountStatus == 'active')
          .toList()
        ..sort(
          (a, b) => a.fullName.toLowerCase().compareTo(b.fullName.toLowerCase()),
        );
      return list;
    });
  }

  /// Fetches one paginated batch of registered non-PII users from
  /// `userDirectory` using cursor-based pagination (`limit` + `startAfterDocument`).
  /// Private fields (`phone`, `email`) remain strictly isolated in `users/{uid}`.
  Future<DirectoryPage> fetchUserDirectoryPage({
    int limit = 25,
    Object? startAfter,
    String? excludeUid,
  }) async {
    final safeLimit = limit.clamp(1, 50);
    Query<Map<String, dynamic>> query = _db
        .collection(AppConstants.userDirectoryCollection)
        .orderBy('fullName')
        .limit(safeLimit + 1);

    if (startAfter is DocumentSnapshot<Map<String, dynamic>>) {
      query = query.startAfterDocument(startAfter);
    }

    final snap = await query.get().timeout(const Duration(seconds: 8));
    final hasMore = snap.docs.length > safeLimit;
    final pageDocs = hasMore ? snap.docs.sublist(0, safeLimit) : snap.docs;
    final users = pageDocs
        .map(DirectoryUser.fromFirestore)
        .where((u) => u.accountStatus == 'active')
        .where((u) => excludeUid == null || u.uid != excludeUid)
        .toList();

    return DirectoryPage(
      users: users,
      lastCursor: pageDocs.isNotEmpty ? pageDocs.last : startAfter,
      hasMore: hasMore,
    );
  }

  /// Bounded server-side prefix search on `userDirectory` (safe for 50k–60k users).
  /// Checks exact UID lookup (when query has no spaces) plus case-variant
  /// `fullName` prefix queries capped strictly at [limit].
  Future<List<DirectoryUser>> searchUserDirectory({
    required String query,
    int limit = 25,
    String? excludeUid,
  }) async {
    final raw = query.trim();
    if (raw.isEmpty) return const [];
    final safeLimit = limit.clamp(1, 50);
    final byUid = <String, DirectoryUser>{};

    // 1. Exact student ID lookup when input looks like a UID token
    if (!raw.contains(' ') && raw.length >= 6) {
      try {
        final doc = await _dirDoc(raw).get().timeout(const Duration(seconds: 6));
        if (doc.exists) {
          final user = DirectoryUser.fromFirestore(doc);
          if (user.accountStatus == 'active' &&
              (excludeUid == null || user.uid != excludeUid)) {
            byUid[user.uid] = user;
          }
        }
      } catch (e) {
        if (kDebugMode) debugPrint('[CHAT_SEARCH_UID_ERR] $e');
      }
    }

    // 2. Prefix queries on `fullName` (exact casing + Title-Case fallback)
    final prefixes = <String>{raw};
    if (raw.isNotEmpty) {
      final titled = raw[0].toUpperCase() + raw.substring(1);
      prefixes.add(titled);
    }

    for (final prefix in prefixes) {
      try {
        final snap = await _db
            .collection(AppConstants.userDirectoryCollection)
            .orderBy('fullName')
            .startAt([prefix])
            .endAt(['$prefix\uf8ff'])
            .limit(safeLimit)
            .get()
            .timeout(const Duration(seconds: 8));
        for (final doc in snap.docs) {
          final user = DirectoryUser.fromFirestore(doc);
          if (user.accountStatus == 'active' &&
              (excludeUid == null || user.uid != excludeUid)) {
            byUid[user.uid] = user;
          }
        }
      } catch (e) {
        if (kDebugMode) debugPrint('[CHAT_SEARCH_ERR] prefix=$prefix err=$e');
      }
    }

    final results = byUid.values.toList()
      ..sort(
        (a, b) => a.fullName.toLowerCase().compareTo(b.fullName.toLowerCase()),
      );
    return results.take(safeLimit).toList();
  }

  /// Real-time stream of the user's persistent contact/thread index at
  /// `users/{uid}/contacts` (NO artificial `.limit(20)` cap — handles 150+ contacts).
  Stream<List<UserContact>> streamUserContacts(String uid) {
    if (uid.trim().isEmpty) return Stream.value(const []);
    return _userDoc(uid)
        .collection(AppConstants.contactsSubcollection)
        .orderBy('updatedAt', descending: true)
        .snapshots()
        .map((snap) {
      return snap.docs.map(UserContact.fromFirestore).toList();
    });
  }

  /// Real-time stream of all 1-to-1 rooms where [uid] is a participant
  /// (NO artificial `.limit(20)` cap — supports 100–150+ active threads).
  Stream<List<DirectChatRoom>> streamDirectChats(String uid) {
    return _db
        .collection(AppConstants.chatsCollection)
        .where('participants', arrayContains: uid)
        .snapshots()
        .map((snap) {
      final rooms = snap.docs.map(DirectChatRoom.fromFirestore).toList()
        ..sort((a, b) => b.lastMessageAt.compareTo(a.lastMessageAt));
      return rooms;
    });
  }

  Future<String> ensureDirectChat({
    required UserProfile me,
    required DirectoryUser peer,
  }) async {
    final myUid = me.uid.trim();
    final peerUid = peer.uid.trim();
    if (myUid.isEmpty || peerUid.isEmpty || myUid == peerUid) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'invalid-argument',
        message: 'Invalid chat participants.',
      );
    }

    final chatId = directChatIdFor(myUid, peerUid);
    final participants = [myUid, peerUid]..sort();
    final ref = _db.collection(AppConstants.chatsCollection).doc(chatId);

    final myName = _clip(me.fullName.isEmpty ? 'Student' : me.fullName, 120);
    final peerName =
        _clip(peer.fullName.isEmpty ? 'Student' : peer.fullName, 120);
    final myGrade = _clip(
      (me.grade?.trim().isNotEmpty ?? false) ? me.grade! : 'Student',
      120,
    );
    final peerGrade = _clip(
      peer.grade.trim().isNotEmpty ? peer.grade : 'Student',
      120,
    );
    final myEmail = _clip(me.email.trim().toLowerCase(), 254);

    try {
      final snap = await ref.get();
      if (!snap.exists) {
        await ref.set({
          'participants': participants,
          'participantNames': {
            myUid: myName,
            peerUid: peerName,
          },
          'participantGrades': {
            myUid: myGrade,
            peerUid: peerGrade,
          },
          if (myEmail.isNotEmpty)
            'participantEmails': {
              myUid: myEmail,
            },
          'lastMessage': '',
          'lastSenderId': '',
          'lastMessageSenderId': '',
          'lastMessageAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
          'createdAt': FieldValue.serverTimestamp(),
        });
      }
    } on FirebaseException catch (e) {
      if (kDebugMode) {
        debugPrint(
          '[CHAT_INIT_ERR] chatId=$chatId code=${e.code} message=${e.message}',
        );
      }
      rethrow;
    }

    // Persist peer into caller's Chats contact index immediately so started
    // conversations stay visible across restarts even before the first message.
    try {
      await _userDoc(myUid)
          .collection(AppConstants.contactsSubcollection)
          .doc(peerUid)
          .set({
        'peerUid': peerUid,
        'chatId': chatId,
        'displayName': peerName,
        'grade': peerGrade,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } on FirebaseException catch (e) {
      if (kDebugMode) {
        debugPrint(
          '[CHAT_CONTACT_INIT_ERR] uid=$myUid peer=$peerUid code=${e.code} message=${e.message}',
        );
      }
    }

    return chatId;
  }

  Stream<List<ChatMessage>> streamDirectMessages(String chatId) {
    return _db
        .collection(AppConstants.chatsCollection)
        .doc(chatId)
        .collection(AppConstants.messagesSubcollection)
        .snapshots()
        .map((snap) {
      final msgs = snap.docs.map(ChatMessage.fromFirestore).toList()
        ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
      return msgs;
    });
  }

  Future<void> sendDirectMessage({
    required String chatId,
    required UserProfile sender,
    required String peerUid,
    required String peerName,
    required String peerGrade,
    required String text,
  }) async {
    final cleanText = _clip(text, 2000);
    if (cleanText.isEmpty) return;

    final myUid = sender.uid.trim();
    final otherUid = peerUid.trim();
    final resolvedChatId =
        chatId.trim().isNotEmpty ? chatId.trim() : directChatIdFor(myUid, otherUid);
    final participants = [myUid, otherUid]..sort();

    final safeSenderName =
        _clip(sender.fullName.isEmpty ? 'Student' : sender.fullName, 120);
    final safePeerName = _clip(peerName.isEmpty ? 'Student' : peerName, 120);
    final safeSenderGrade = _clip(
      (sender.grade?.trim().isNotEmpty ?? false) ? sender.grade! : 'Student',
      120,
    );
    final safePeerGrade =
        _clip(peerGrade.trim().isNotEmpty ? peerGrade : 'Student', 120);
    final safeSenderEmail = _clip(sender.email.trim().toLowerCase(), 254);

    final roomRef =
        _db.collection(AppConstants.chatsCollection).doc(resolvedChatId);
    final msgRef = roomRef.collection(AppConstants.messagesSubcollection).doc();
    final myContactRef = _userDoc(myUid)
        .collection(AppConstants.contactsSubcollection)
        .doc(otherUid);
    final peerContactRef = _userDoc(otherUid)
        .collection(AppConstants.contactsSubcollection)
        .doc(myUid);

    final batch = _db.batch();
    // Atomic upsert (never `batch.update` — prevents NOT_FOUND on first message
    // or race conditions). `createdAt` is omitted so existing rooms keep it immutable.
    batch.set(
      roomRef,
      {
        'participants': participants,
        'participantNames': {
          myUid: safeSenderName,
          otherUid: safePeerName,
        },
        'participantGrades': {
          myUid: safeSenderGrade,
          otherUid: safePeerGrade,
        },
        if (safeSenderEmail.isNotEmpty)
          'participantEmails': {
            myUid: safeSenderEmail,
          },
        'lastMessage': cleanText,
        'lastSenderId': myUid,
        'lastMessageSenderId': myUid,
        'lastMessageAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );
    batch.set(msgRef, {
      'senderId': myUid,
      'senderName': safeSenderName,
      'senderGrade': safeSenderGrade,
      'text': cleanText,
      'createdAt': FieldValue.serverTimestamp(),
      'isDeleted': false,
      'deletedFor': const <String>[],
    });
    batch.set(
      myContactRef,
      {
        'peerUid': otherUid,
        'chatId': resolvedChatId,
        'displayName': safePeerName,
        'grade': safePeerGrade,
        'lastMessage': cleanText,
        'lastSenderId': myUid,
        'updatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );
    batch.set(
      peerContactRef,
      {
        'peerUid': myUid,
        'chatId': resolvedChatId,
        'displayName': safeSenderName,
        'grade': safeSenderGrade,
        if (safeSenderEmail.isNotEmpty) 'email': safeSenderEmail,
        'lastMessage': cleanText,
        'lastSenderId': myUid,
        'updatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );

    try {
      await batch.commit();
    } on FirebaseException catch (e) {
      if (kDebugMode) {
        debugPrint(
          '[CHAT_SEND_ERR] chatId=$resolvedChatId code=${e.code} message=${e.message}',
        );
      }
      rethrow;
    }
  }

  Future<void> deleteDirectMessage({
    required String chatId,
    required String messageId,
  }) async {
    await _db
        .collection(AppConstants.chatsCollection)
        .doc(chatId)
        .collection(AppConstants.messagesSubcollection)
        .doc(messageId)
        .delete();
  }

  /// Soft-hides a direct chat message only for [uid] ("Delete for me").
  Future<void> deleteDirectMessageForMe({
    required String chatId,
    required String messageId,
    required String uid,
  }) async {
    await _db
        .collection(AppConstants.chatsCollection)
        .doc(chatId)
        .collection(AppConstants.messagesSubcollection)
        .doc(messageId)
        .update({
      'deletedFor': FieldValue.arrayUnion([uid]),
    });
  }

  /// Restores a message previously hidden by [uid] ("Undo").
  Future<void> undoDeleteDirectMessageForMe({
    required String chatId,
    required String messageId,
    required String uid,
  }) async {
    await _db
        .collection(AppConstants.chatsCollection)
        .doc(chatId)
        .collection(AppConstants.messagesSubcollection)
        .doc(messageId)
        .update({
      'deletedFor': FieldValue.arrayRemove([uid]),
    });
  }

  /// Soft-deletes a sender's own direct chat message for everyone.
  Future<void> deleteDirectMessageForEveryone({
    required String chatId,
    required String messageId,
    required String deletedBy,
  }) async {
    await _db
        .collection(AppConstants.chatsCollection)
        .doc(chatId)
        .collection(AppConstants.messagesSubcollection)
        .doc(messageId)
        .update({
      'isDeleted': true,
      'deletedBy': deletedBy,
      'deletedAt': FieldValue.serverTimestamp(),
      'text': '',
    });
  }

  Stream<GroupChatSummary?> streamGroupSummary({
    String roomId = AppConstants.globalGroupRoomId,
  }) {
    return _db
        .collection(AppConstants.groupChatsCollection)
        .doc(roomId)
        .snapshots()
        .map((doc) => doc.exists ? GroupChatSummary.fromFirestore(doc) : null);
  }

  Stream<List<ChatMessage>> streamGroupMessages({
    String roomId = AppConstants.globalGroupRoomId,
  }) {
    return _db
        .collection(AppConstants.groupChatsCollection)
        .doc(roomId)
        .collection(AppConstants.messagesSubcollection)
        .snapshots()
        .map((snap) {
      final msgs = snap.docs.map(ChatMessage.fromFirestore).toList()
        ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
      return msgs;
    });
  }

  Future<void> sendGroupMessage({
    required UserProfile sender,
    required String text,
    String roomId = AppConstants.globalGroupRoomId,
  }) async {
    final cleanText = text.trim();
    if (cleanText.isEmpty) return;

    final roomRef =
        _db.collection(AppConstants.groupChatsCollection).doc(roomId);
    final msgRef = roomRef.collection(AppConstants.messagesSubcollection).doc();
    final senderName = sender.fullName.isEmpty ? 'Student' : sender.fullName;

    final batch = _db.batch();
    batch.set(msgRef, {
      'senderId': sender.uid,
      'senderName': senderName,
      'senderGrade': sender.grade ?? 'Student',
      'text': cleanText,
      'createdAt': FieldValue.serverTimestamp(),
      'isDeleted': false,
      'deletedFor': const <String>[],
    });
    batch.set(roomRef, {
      'title': 'AARTAV Community',
      'lastMessage': cleanText,
      'lastSenderName': senderName,
      'lastMessageAt': FieldValue.serverTimestamp(),
    });
    await batch.commit();
  }

  Future<void> deleteGroupMessage({
    required String messageId,
    String roomId = AppConstants.globalGroupRoomId,
  }) async {
    await _db
        .collection(AppConstants.groupChatsCollection)
        .doc(roomId)
        .collection(AppConstants.messagesSubcollection)
        .doc(messageId)
        .delete();
  }

  /// Soft-hides a group chat message only for [uid] ("Delete for me").
  Future<void> deleteGroupMessageForMe({
    required String messageId,
    required String uid,
    String roomId = AppConstants.globalGroupRoomId,
  }) async {
    await _db
        .collection(AppConstants.groupChatsCollection)
        .doc(roomId)
        .collection(AppConstants.messagesSubcollection)
        .doc(messageId)
        .update({
      'deletedFor': FieldValue.arrayUnion([uid]),
    });
  }

  /// Restores a group message previously hidden by [uid] ("Undo").
  Future<void> undoDeleteGroupMessageForMe({
    required String messageId,
    required String uid,
    String roomId = AppConstants.globalGroupRoomId,
  }) async {
    await _db
        .collection(AppConstants.groupChatsCollection)
        .doc(roomId)
        .collection(AppConstants.messagesSubcollection)
        .doc(messageId)
        .update({
      'deletedFor': FieldValue.arrayRemove([uid]),
    });
  }

  /// Soft-deletes a sender's own group chat message for everyone.
  Future<void> deleteGroupMessageForEveryone({
    required String messageId,
    required String deletedBy,
    String roomId = AppConstants.globalGroupRoomId,
  }) async {
    await _db
        .collection(AppConstants.groupChatsCollection)
        .doc(roomId)
        .collection(AppConstants.messagesSubcollection)
        .doc(messageId)
        .update({
      'isDeleted': true,
      'deletedBy': deletedBy,
      'deletedAt': FieldValue.serverTimestamp(),
      'text': '',
    });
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
      title:
          'Updated ${subjectId[0].toUpperCase()}${subjectId.substring(1)} progress',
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
      subtitle:
          'Saved to ${subjectId[0].toUpperCase()}${subjectId.substring(1)}',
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

  Stream<List<OnlineTest>> streamTests({
    bool includeDrafts = false,
    String? track,
  }) async* {
    // Combine sanitized metadata from subjects/{subjectId}/tests and global tests/.
    final merged = <String, OnlineTest>{};
    final normalizedTrack = track?.trim().toUpperCase();

    bool matchesTrackData(Map<String, dynamic> data) {
      if (normalizedTrack == null || normalizedTrack.isEmpty) return true;
      final explicit =
          (data['track'] ?? data['trackKey'])?.toString().trim().toUpperCase();
      if (explicit != null && explicit.isNotEmpty) {
        return explicit == normalizedTrack;
      }
      final legacyExam =
          (data['exam'] ?? data['examType'])?.toString().trim().toUpperCase();
      if (legacyExam != null && legacyExam.isNotEmpty) {
        if (normalizedTrack == 'CLASS_12') {
          return legacyExam == 'CLASS_12' ||
              legacyExam == 'CLASS12' ||
              legacyExam.contains('12TH');
        }
        if (normalizedTrack == 'CUET') {
          return legacyExam.contains('CUET');
        }
        return legacyExam == normalizedTrack;
      }
      // Legacy tests without explicit track/exam belong to Class 12th by default.
      return normalizedTrack == 'CLASS_12';
    }

    Future<void> refreshFromSubjects() async {
      final futures = AppSubjects.all.map((subject) async {
        try {
          final snap = await _db
              .collection(AppConstants.subjectsCollection)
              .doc(subject.id)
              .collection(AppConstants.testsCollection)
              .get();
          return snap.docs
              .where((doc) => matchesTrackData(doc.data()))
              .map(
                (doc) => OnlineTest.fromFirestore(
                  doc,
                  fallbackSubjectId: subject.id,
                ),
              );
        } catch (_) {
          return const <OnlineTest>[];
        }
      });
      final results = await Future.wait(futures);
      for (final group in results) {
        for (final t in group) {
          if (t.isActive && (includeDrafts || t.isPublished)) {
            merged['${t.subjectId}/${t.id}'] = t;
          } else {
            merged.remove('${t.subjectId}/${t.id}');
          }
        }
      }
    }

    Future<void> refreshLegacyClass12IfNeeded() async {
      if (normalizedTrack != 'CLASS_12') return;
      try {
        Query<Map<String, dynamic>> legacyQ = _db
            .collection(AppConstants.testsCollection)
            .where('exam', isEqualTo: 'CLASS_12');
        if (!includeDrafts) {
          legacyQ = legacyQ.where('isPublished', isEqualTo: true);
        }
        final legacySnap = await legacyQ.get();
        for (final doc in legacySnap.docs) {
          final test = OnlineTest.fromFirestore(doc);
          if (test.isActive && (includeDrafts || test.isPublished)) {
            merged['${test.subjectId}/${test.id}'] = test;
          }
        }
      } catch (_) {}
    }

    await Future.wait([
      refreshFromSubjects(),
      refreshLegacyClass12IfNeeded(),
    ]);

    Query<Map<String, dynamic>> query =
        _db.collection(AppConstants.testsCollection);
    if (normalizedTrack != null && normalizedTrack.isNotEmpty) {
      query = query.where('track', isEqualTo: normalizedTrack);
    }
    if (!includeDrafts) {
      query = query.where('isPublished', isEqualTo: true);
    }

    yield* query.snapshots(includeMetadataChanges: true).map((snap) {
      final combined = Map<String, OnlineTest>.from(merged);
      for (final doc in snap.docs) {
        final test = OnlineTest.fromFirestore(doc);
        if (test.isActive && (includeDrafts || test.isPublished)) {
          combined['${test.subjectId}/${test.id}'] = test;
        }
      }
      final items = combined.values.toList()
        ..sort((a, b) {
          final byOrder = a.order.compareTo(b.order);
          if (byOrder != 0 && a.order > 0 && b.order > 0) return byOrder;
          return b.scheduledAt.compareTo(a.scheduledAt);
        });
      if (kDebugMode) {
        debugPrint(
          '[TESTS_SYNC] track=${normalizedTrack ?? "ALL"} activeTests=${items.length} '
          'fromCache=${snap.metadata.isFromCache} includeDrafts=$includeDrafts',
        );
      }
      return items;
    });
  }

  /// Creates a manual published test document scoped to [trackKey] without
  /// overwriting any existing test sets.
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
  }) async {
    final normalizedTrack = trackKey.trim().toUpperCase();
    final docRef = _db.collection('cuetTests').doc();
    final globalRef =
        _db.collection(AppConstants.testsCollection).doc(docRef.id);
    final payload = <String, dynamic>{
      'id': docRef.id,
      'title': title.trim(),
      'subject': subjectId.trim(),
      'subjectId': subjectId.trim(),
      'description': description.trim(),
      'track': normalizedTrack,
      'exam': examValue.trim(),
      'examType': legacyExamType.trim(),
      'durationMinutes': durationMinutes.clamp(5, 360),
      'durationSeconds': durationMinutes.clamp(5, 360) * 60,
      'totalMarks': totalMarks.clamp(1, 50000),
      'totalQuestions': 0,
      'questionCount': 0,
      'order': 0,
      'isPublished': true,
      'isActive': true,
      'visibility': 'public',
      'source': 'manual',
      'createdByUid': uid,
      'createdByEmail': creatorEmail.trim().toLowerCase(),
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    };
    final batch = _db.batch();
    batch.set(docRef, payload);
    batch.set(globalRef, {
      ...payload,
      'sourceCollection': 'cuetTests',
      'difficulty': normalizedTrack.replaceAll('_', ' '),
      'category': category.trim(),
      'scheduledAt': FieldValue.serverTimestamp(),
    });
    await batch.commit();
    return docRef.id;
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

  Stream<List<StudyResource>> streamResources({
    String? subjectId,
    String? track,
  }) {
    Query<Map<String, dynamic>> query =
        _db.collection(AppConstants.resourcesCollection);
    final normalizedTrack = track?.trim().toUpperCase();
    if (subjectId != null && subjectId.trim().isNotEmpty) {
      query = query.where('subjectId', isEqualTo: subjectId.trim());
    }
    if (normalizedTrack != null && normalizedTrack.isNotEmpty) {
      query = query.where('track', isEqualTo: normalizedTrack);
    }

    return query.snapshots().map((snap) {
      return snap.docs
          .map(StudyResource.fromFirestore)
          .where((r) => r.isPublished)
          .toList();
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

  // ---------------------------------------------------------------------------
  // Per-User Daily Shared Gemini AI Quota (`users/{uid}/aiQuota/{YYYY-MM-DD}`)
  // ---------------------------------------------------------------------------

  DocumentReference<Map<String, dynamic>> _aiQuotaDoc(
    String uid,
    String dateKey,
  ) =>
      _userDoc(uid).collection(AppConstants.aiQuotaSubcollection).doc(dateKey);

  Stream<AiQuotaStatus> streamAiQuota(
    String uid, {
    int limit = AppConstants.dailySharedAiLimit,
  }) {
    final dateKey = AiQuotaStatus.todayUtcKey();
    return _aiQuotaDoc(uid, dateKey).snapshots().map(
          (doc) => AiQuotaStatus.fromFirestore(doc, defaultLimit: limit),
        );
  }

  /// Atomically checks and increments today's UTC quota inside a Firestore
  /// transaction. Returns `null` if the user has already reached [limit].
  Future<AiQuotaStatus?> tryConsumeAiQuota(
    String uid, {
    int limit = AppConstants.dailySharedAiLimit,
  }) async {
    final safeLimit = limit.clamp(1, 15);
    final dateKey = AiQuotaStatus.todayUtcKey();
    final ref = _aiQuotaDoc(uid, dateKey);

    return _db.runTransaction<AiQuotaStatus?>((tx) async {
      final snap = await tx.get(ref);
      if (!snap.exists) {
        tx.set(ref, {
          'dateKey': dateKey,
          'count': 1,
          'limit': safeLimit,
          'updatedAt': FieldValue.serverTimestamp(),
        });
        return AiQuotaStatus(dateKey: dateKey, used: 1, limit: safeLimit);
      }

      final data = snap.data() ?? const <String, dynamic>{};
      final current = (data['count'] as num?)?.toInt() ?? 0;
      final docLimit = (data['limit'] as num?)?.toInt() ?? safeLimit;
      if (current >= docLimit) {
        return null;
      }

      final next = current + 1;
      tx.update(ref, {
        'count': next,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      return AiQuotaStatus(dateKey: dateKey, used: next, limit: docLimit);
    });
  }

  // ---------------------------------------------------------------------------
  // Avatar Selection / Upload Sync (`users/{uid}`, `userDirectory/{uid}`, `leaderboard/{uid}`)
  // ---------------------------------------------------------------------------

  Future<void> updateUserAvatar({
    required String uid,
    String? avatarId,
    String? profileImage,
  }) async {
    final cleanAvatarId =
        (avatarId != null && avatarId.trim().isNotEmpty) ? avatarId.trim() : null;
    final cleanImage = (profileImage != null && profileImage.trim().isNotEmpty)
        ? profileImage.trim()
        : null;

    final dirSnap = await _dirDoc(uid).get();
    final lbRef =
        _db.collection(AppConstants.leaderboardCollection).doc(uid);
    final lbSnap = await lbRef.get();

    final batch = _db.batch();
    batch.update(_userDoc(uid), {
      'avatarId': cleanAvatarId,
      'profileImage': cleanImage,
      'lastLogin': FieldValue.serverTimestamp(),
    });
    if (dirSnap.exists) {
      batch.update(_dirDoc(uid), {
        'avatarId': cleanAvatarId,
        'profileImage': cleanImage,
        'lastSeen': FieldValue.serverTimestamp(),
      });
    }
    if (lbSnap.exists) {
      batch.update(lbRef, {
        'avatarId': cleanAvatarId,
        'profileImage': cleanImage,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }
    await batch.commit();
  }

  // ---------------------------------------------------------------------------
  // Symmetric-Visibility Leaderboard & Anti-Cheat Points Ledger
  // ---------------------------------------------------------------------------

  Stream<List<LeaderboardEntry>> streamLeaderboard({
    required LeaderboardVisibility visibilityTier,
    required String myUid,
  }) {
    final col = _db.collection(AppConstants.leaderboardCollection);
    if (visibilityTier == LeaderboardVisibility.hidden) {
      return col.doc(myUid).snapshots().map(
            (doc) => doc.exists ? [LeaderboardEntry.fromFirestore(doc)] : const [],
          );
    }

    // Query matches caller's own tier so Firestore rules prove symmetric visibility!
    return col
        .where('visibilityTier', isEqualTo: visibilityTier.key)
        .snapshots()
        .map((snap) {
      final list = snap.docs.map(LeaderboardEntry.fromFirestore).toList()
        ..sort((a, b) => b.totalPoints.compareTo(a.totalPoints));
      return list;
    });
  }

  /// Watches only the current user's leaderboard document for low-read
  /// real-time points/rank delta alerts.
  Stream<LeaderboardEntry?> streamLeaderboardEntry(String uid) {
    return _db
        .collection(AppConstants.leaderboardCollection)
        .doc(uid)
        .snapshots()
        .map((doc) => doc.exists ? LeaderboardEntry.fromFirestore(doc) : null);
  }

  /// Adds a device FCM registration token to `users/{uid}.fcmTokens`.
  Future<void> addFcmToken(String uid, String token) async {
    final clean = token.trim();
    if (uid.trim().isEmpty || clean.isEmpty) return;
    await _userDoc(uid).update({
      AppConstants.fcmTokensField: FieldValue.arrayUnion([clean]),
    });
  }

  /// Removes a device FCM registration token from `users/{uid}.fcmTokens`.
  Future<void> removeFcmToken(String uid, String token) async {
    final clean = token.trim();
    if (uid.trim().isEmpty || clean.isEmpty) return;
    await _userDoc(uid).update({
      AppConstants.fcmTokensField: FieldValue.arrayRemove([clean]),
    });
  }

  /// Writes deduplicated `pointEvents/{eventId}` documents and monotonically
  /// updates `leaderboard/{uid}` (strictly capped <= 500 pts delta per batch).
  Future<int> batchSyncPointsAndLeaderboard({
    required UserProfile profile,
    required List<PointEvent> pendingEvents,
    required LeaderboardVisibility visibilityTier,
  }) async {
    final uid = profile.uid;
    final lbRef = _db.collection(AppConstants.leaderboardCollection).doc(uid);

    // Filter out eventIds already recorded on the server (anti-cheat dedup)
    final freshEvents = <PointEvent>[];
    for (final ev in pendingEvents) {
      final evRef = _userDoc(uid)
          .collection(AppConstants.pointEventsSubcollection)
          .doc(ev.eventId);
      final snap = await evRef.get();
      if (!snap.exists) {
        freshEvents.add(ev);
      }
    }

    // Compute symmetric display fields matching firestore.rules strictly
    final safeName = profile.fullName.trim().isEmpty
        ? 'Student'
        : profile.fullName.trim();
    final clippedFull =
        safeName.length > 80 ? safeName.substring(0, 80) : safeName;
    final shortInfo = visibilityTier == LeaderboardVisibility.full
        ? (profile.shortAcademicInfo.length > 80
            ? profile.shortAcademicInfo.substring(0, 80)
            : profile.shortAcademicInfo)
        : '';
    final displayName =
        visibilityTier == LeaderboardVisibility.full ? clippedFull : profile.initials;

    var addedPts = 0;
    var addedMath = 0;
    var addedNotes = 0;
    var addedChapters = 0;
    final batchEvents = <PointEvent>[];
    for (final ev in freshEvents) {
      if (addedPts + ev.points > 500) break; // Match Firestore <= 500 batch cap
      batchEvents.add(ev);
      addedPts += ev.points;
      if (ev.type == 'math_test') addedMath += ev.points;
      if (ev.type == 'note_complete') addedNotes += 1;
      if (ev.type == 'chapter_complete') addedChapters += 1;
    }

    final lbSnap = await lbRef.get();
    final batch = _db.batch();

    for (final ev in batchEvents) {
      final evRef = _userDoc(uid)
          .collection(AppConstants.pointEventsSubcollection)
          .doc(ev.eventId);
      batch.set(evRef, ev.toFirestoreCreateMap());
    }

    if (!lbSnap.exists) {
      batch.set(lbRef, {
        'uid': uid,
        'visibilityTier': visibilityTier.key,
        'displayName': displayName,
        'shortInfo': shortInfo,
        if (profile.avatarId != null && profile.avatarId!.trim().isNotEmpty)
          'avatarId': profile.avatarId!.trim(),
        'profileImage': profile.profileImage,
        'totalPoints': addedPts,
        'mathCorrect': addedMath,
        'notesCompleted': addedNotes,
        'chaptersCompleted': addedChapters,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } else {
      final cur = lbSnap.data() ?? const <String, dynamic>{};
      final curPts = (cur['totalPoints'] as num?)?.toInt() ?? 0;
      final curMath = (cur['mathCorrect'] as num?)?.toInt() ?? 0;
      final curNotes = (cur['notesCompleted'] as num?)?.toInt() ?? 0;
      final curCh = (cur['chaptersCompleted'] as num?)?.toInt() ?? 0;

      batch.update(lbRef, {
        'visibilityTier': visibilityTier.key,
        'displayName': displayName,
        'shortInfo': shortInfo,
        'avatarId': profile.avatarId?.trim().isNotEmpty == true
            ? profile.avatarId!.trim()
            : null,
        'profileImage': profile.profileImage,
        'totalPoints': curPts + addedPts,
        'mathCorrect': curMath + addedMath,
        'notesCompleted': curNotes + addedNotes,
        'chaptersCompleted': curCh + addedChapters,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }

    await batch.commit();
    return batchEvents.length;
  }
}
