import 'package:cloud_firestore/cloud_firestore.dart';

DateTime _parseChatDate(Object? value) {
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  if (value is String) return DateTime.tryParse(value) ?? DateTime.now();
  return DateTime.now();
}

/// Real-time chat message used in both 1-to-1 personal chats
/// (`chats/{chatId}/messages/{id}`) and the global group chat
/// (`groupChats/main/messages/{id}`).
class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.senderId,
    required this.senderName,
    this.senderGrade = '',
    required this.text,
    required this.createdAt,
    this.isPending = false,
    this.isFailed = false,
    this.isDeleted = false,
    this.deletedBy,
    this.deletedAt,
    this.deletedFor = const [],
  });

  final String id;
  final String senderId;
  final String senderName;
  final String senderGrade;
  final String text;
  final DateTime createdAt;
  final bool isPending;
  final bool isFailed;
  final bool isDeleted;
  final String? deletedBy;
  final DateTime? deletedAt;
  final List<String> deletedFor;

  bool isMine(String currentUid) => senderId == currentUid;
  bool isHiddenFor(String currentUid) => deletedFor.contains(currentUid);

  ChatMessage copyWith({
    bool? isPending,
    bool? isFailed,
    bool? isDeleted,
    String? deletedBy,
    DateTime? deletedAt,
    List<String>? deletedFor,
    String? text,
  }) {
    return ChatMessage(
      id: id,
      senderId: senderId,
      senderName: senderName,
      senderGrade: senderGrade,
      text: text ?? this.text,
      createdAt: createdAt,
      isPending: isPending ?? this.isPending,
      isFailed: isFailed ?? this.isFailed,
      isDeleted: isDeleted ?? this.isDeleted,
      deletedBy: deletedBy ?? this.deletedBy,
      deletedAt: deletedAt ?? this.deletedAt,
      deletedFor: deletedFor ?? this.deletedFor,
    );
  }

  factory ChatMessage.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data() ?? const <String, dynamic>{};
    final rawDeletedFor = data['deletedFor'];
    return ChatMessage(
      id: doc.id,
      senderId: (data['senderId'] as String?) ?? '',
      senderName: (data['senderName'] as String?) ?? 'Student',
      senderGrade: (data['senderGrade'] as String?) ?? '',
      text: (data['text'] as String?) ?? '',
      createdAt: _parseChatDate(data['createdAt']),
      isPending: doc.metadata.hasPendingWrites,
      isDeleted: (data['isDeleted'] as bool?) ?? false,
      deletedBy: data['deletedBy'] as String?,
      deletedAt:
          data['deletedAt'] == null ? null : _parseChatDate(data['deletedAt']),
      deletedFor: rawDeletedFor is List
          ? rawDeletedFor.map((e) => e.toString()).toList()
          : const [],
    );
  }
}

/// 1-to-1 personal conversation metadata stored at `chats/{chatId}`.
class DirectChatRoom {
  const DirectChatRoom({
    required this.chatId,
    required this.participants,
    required this.participantNames,
    required this.participantGrades,
    this.participantEmails = const {},
    this.lastMessage = '',
    this.lastSenderId = '',
    required this.lastMessageAt,
    this.createdAt,
  });

  final String chatId;
  final List<String> participants;
  final Map<String, String> participantNames;
  final Map<String, String> participantGrades;
  final Map<String, String> participantEmails;
  final String lastMessage;
  final String lastSenderId;
  final DateTime lastMessageAt;
  final DateTime? createdAt;

  String peerUid(String currentUid) {
    return participants.firstWhere(
      (id) => id != currentUid,
      orElse: () => currentUid,
    );
  }

  String peerName(String currentUid) {
    final peer = peerUid(currentUid);
    return participantNames[peer]?.trim().isNotEmpty == true
        ? participantNames[peer]!
        : 'Student';
  }

  String peerGrade(String currentUid) {
    final peer = peerUid(currentUid);
    return participantGrades[peer] ?? '';
  }

  factory DirectChatRoom.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data() ?? const <String, dynamic>{};
    final rawParticipants = data['participants'];
    final rawNames = data['participantNames'];
    final rawGrades = data['participantGrades'];
    final rawEmails = data['participantEmails'];

    return DirectChatRoom(
      chatId: doc.id,
      participants: rawParticipants is List
          ? rawParticipants.map((e) => e.toString()).toList()
          : const [],
      participantNames: rawNames is Map
          ? rawNames.map((k, v) => MapEntry(k.toString(), v.toString()))
          : const {},
      participantGrades: rawGrades is Map
          ? rawGrades.map((k, v) => MapEntry(k.toString(), v.toString()))
          : const {},
      participantEmails: rawEmails is Map
          ? rawEmails.map((k, v) => MapEntry(k.toString(), v.toString()))
          : const {},
      lastMessage: (data['lastMessage'] as String?) ?? '',
      lastSenderId: (data['lastMessageSenderId'] as String?)?.isNotEmpty == true
          ? (data['lastMessageSenderId'] as String)
          : ((data['lastSenderId'] as String?) ?? ''),
      lastMessageAt: _parseChatDate(data['updatedAt'] ?? data['lastMessageAt']),
      createdAt:
          data['createdAt'] == null ? null : _parseChatDate(data['createdAt']),
    );
  }

  Map<String, dynamic> toCacheJson() => {
        'chatId': chatId,
        'participants': participants,
        'participantNames': participantNames,
        'participantGrades': participantGrades,
        'participantEmails': participantEmails,
        'lastMessage': lastMessage,
        'lastSenderId': lastSenderId,
        'lastMessageAt': lastMessageAt.millisecondsSinceEpoch,
        if (createdAt != null) 'createdAt': createdAt!.millisecondsSinceEpoch,
      };

  factory DirectChatRoom.fromCacheJson(Map<String, dynamic> data) {
    final rawParticipants = data['participants'];
    final rawNames = data['participantNames'];
    final rawGrades = data['participantGrades'];
    final rawEmails = data['participantEmails'];
    final ms = (data['lastMessageAt'] as num?)?.toInt();
    final createdMs = (data['createdAt'] as num?)?.toInt();
    return DirectChatRoom(
      chatId: (data['chatId'] as String?) ?? '',
      participants: rawParticipants is List
          ? rawParticipants.map((e) => e.toString()).toList()
          : const [],
      participantNames: rawNames is Map
          ? rawNames.map((k, v) => MapEntry(k.toString(), v.toString()))
          : const {},
      participantGrades: rawGrades is Map
          ? rawGrades.map((k, v) => MapEntry(k.toString(), v.toString()))
          : const {},
      participantEmails: rawEmails is Map
          ? rawEmails.map((k, v) => MapEntry(k.toString(), v.toString()))
          : const {},
      lastMessage: (data['lastMessage'] as String?) ?? '',
      lastSenderId: (data['lastSenderId'] as String?) ?? '',
      lastMessageAt:
          ms != null ? DateTime.fromMillisecondsSinceEpoch(ms) : DateTime.now(),
      createdAt: createdMs != null
          ? DateTime.fromMillisecondsSinceEpoch(createdMs)
          : null,
    );
  }
}

/// Persistent per-user contact/thread entry stored at
/// `users/{uid}/contacts/{peerUid}` so 100–150+ active conversations always
/// remain accessible in the Chats tab across restarts and devices.
class UserContact {
  const UserContact({
    required this.peerUid,
    required this.chatId,
    required this.displayName,
    this.grade = '',
    this.email = '',
    this.lastMessage = '',
    this.lastSenderId = '',
    required this.updatedAt,
    this.createdAt,
  });

  final String peerUid;
  final String chatId;
  final String displayName;
  final String grade;
  final String email;
  final String lastMessage;
  final String lastSenderId;
  final DateTime updatedAt;
  final DateTime? createdAt;

  DirectChatRoom toDirectChatRoom(String myUid) {
    final participants = [myUid, peerUid]..sort();
    return DirectChatRoom(
      chatId: chatId,
      participants: participants,
      participantNames: {
        peerUid: displayName.isEmpty ? 'Student' : displayName,
      },
      participantGrades: {
        peerUid: grade,
      },
      participantEmails: {
        if (email.isNotEmpty) peerUid: email,
      },
      lastMessage: lastMessage,
      lastSenderId: lastSenderId,
      lastMessageAt: updatedAt,
      createdAt: createdAt,
    );
  }

  factory UserContact.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data() ?? const <String, dynamic>{};
    return UserContact(
      peerUid: (data['peerUid'] as String?) ?? doc.id,
      chatId: (data['chatId'] as String?) ?? '',
      displayName: (data['displayName'] as String?) ?? 'Student',
      grade: (data['grade'] as String?) ?? '',
      email: (data['email'] as String?) ?? '',
      lastMessage: (data['lastMessage'] as String?) ?? '',
      lastSenderId: (data['lastSenderId'] as String?) ?? '',
      updatedAt: _parseChatDate(data['updatedAt']),
      createdAt:
          data['createdAt'] == null ? null : _parseChatDate(data['createdAt']),
    );
  }

  Map<String, dynamic> toCacheJson() => {
        'peerUid': peerUid,
        'chatId': chatId,
        'displayName': displayName,
        'grade': grade,
        'email': email,
        'lastMessage': lastMessage,
        'lastSenderId': lastSenderId,
        'updatedAt': updatedAt.millisecondsSinceEpoch,
        if (createdAt != null) 'createdAt': createdAt!.millisecondsSinceEpoch,
      };
}

/// Summary metadata for the shared AARTAV Group Chat (`groupChats/main`).
class GroupChatSummary {
  const GroupChatSummary({
    required this.roomId,
    required this.title,
    this.lastMessage = '',
    this.lastSenderName = '',
    required this.lastMessageAt,
  });

  final String roomId;
  final String title;
  final String lastMessage;
  final String lastSenderName;
  final DateTime lastMessageAt;

  factory GroupChatSummary.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data() ?? const <String, dynamic>{};
    return GroupChatSummary(
      roomId: doc.id,
      title: (data['title'] as String?) ?? 'AARTAV Community',
      lastMessage: (data['lastMessage'] as String?) ?? '',
      lastSenderName: (data['lastSenderName'] as String?) ?? '',
      lastMessageAt: _parseChatDate(data['lastMessageAt']),
    );
  }

  Map<String, dynamic> toCacheJson() => {
        'roomId': roomId,
        'title': title,
        'lastMessage': lastMessage,
        'lastSenderName': lastSenderName,
        'lastMessageAt': lastMessageAt.millisecondsSinceEpoch,
      };

  factory GroupChatSummary.fromCacheJson(Map<String, dynamic> data) {
    final ms = (data['lastMessageAt'] as num?)?.toInt();
    return GroupChatSummary(
      roomId: (data['roomId'] as String?) ?? 'main',
      title: (data['title'] as String?) ?? 'AARTAV Community',
      lastMessage: (data['lastMessage'] as String?) ?? '',
      lastSenderName: (data['lastSenderName'] as String?) ?? '',
      lastMessageAt:
          ms != null ? DateTime.fromMillisecondsSinceEpoch(ms) : DateTime.now(),
    );
  }
}
