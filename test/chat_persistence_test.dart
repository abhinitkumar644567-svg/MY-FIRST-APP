import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ntps_study_hub/core/utils/app_notifier.dart';
import 'package:ntps_study_hub/features/chat/screens/chats_screen.dart';
import 'package:ntps_study_hub/models/chat_models.dart';
import 'package:ntps_study_hub/services/firestore_service.dart';

void main() {
  test('directChatIdFor produces identical sorted deterministic ID', () {
    expect(
      FirestoreService.directChatIdFor('uid_b', 'uid_a'),
      equals('uid_a_uid_b'),
    );
    expect(
      FirestoreService.directChatIdFor('uid_a', 'uid_b'),
      equals(FirestoreService.directChatIdFor('uid_b', 'uid_a')),
    );
    expect(
      FirestoreService.directChatIdFor(' uid_z ', 'uid_c'),
      equals('uid_c_uid_z'),
    );
  });

  test('DirectChatRoom and UserContact cache JSON round-trip preserves new fields', () {
    final now = DateTime.fromMillisecondsSinceEpoch(1798355555000);
    final created = DateTime.fromMillisecondsSinceEpoch(1798350000000);
    final room = DirectChatRoom(
      chatId: 'a_b',
      participants: const ['a', 'b'],
      participantNames: const {'a': 'Aarav', 'b': 'Bhavna'},
      participantGrades: const {'a': 'Class 12', 'b': 'Class 12'},
      participantEmails: const {
        'a': 'aarav@example.com',
        'b': 'bhavna@example.com',
      },
      lastMessage: 'Notes bhej diye!',
      lastSenderId: 'a',
      lastMessageAt: now,
      createdAt: created,
    );

    final restoredRoom = DirectChatRoom.fromCacheJson(room.toCacheJson());
    expect(restoredRoom.chatId, 'a_b');
    expect(restoredRoom.participantEmails['b'], 'bhavna@example.com');
    expect(restoredRoom.lastSenderId, 'a');
    expect(restoredRoom.lastMessageAt, now);
    expect(restoredRoom.createdAt, created);

    final contact = UserContact(
      peerUid: 'b',
      chatId: 'a_b',
      displayName: 'Bhavna',
      grade: 'Class 12',
      email: 'bhavna@example.com',
      lastMessage: 'Notes bhej diye!',
      lastSenderId: 'a',
      updatedAt: now,
      createdAt: created,
    );
    final asRoom = contact.toDirectChatRoom('a');
    expect(asRoom.peerUid('a'), 'b');
    expect(asRoom.peerName('a'), 'Bhavna');
    expect(asRoom.participantEmails['b'], 'bhavna@example.com');
    expect(asRoom.lastMessage, 'Notes bhej diye!');
    expect(asRoom.lastMessageAt, now);
  });

  test('mergeActiveChatThreads handles 160+ active contacts, deduplicates, and keeps empty initiated chats', () {
    final base = DateTime(2026, 12, 30, 12, 0);
    final contacts = List<UserContact>.generate(160, (i) {
      final peer = 'peer_${i.toString().padLeft(3, '0')}';
      return UserContact(
        peerUid: peer,
        chatId: FirestoreService.directChatIdFor('me', peer),
        displayName: 'Student $i',
        grade: 'Class 12',
        email: 'student$i@example.com',
        lastMessage: i == 0 ? '' : 'Hi $i',
        lastSenderId: i == 0 ? '' : 'me',
        updatedAt: base.add(Duration(minutes: i)),
      );
    });

    final rooms = [
      // Duplicate of peer_005 with a newer message
      DirectChatRoom(
        chatId: FirestoreService.directChatIdFor('me', 'peer_005'),
        participants: const ['me', 'peer_005'],
        participantNames: const {'me': 'Me', 'peer_005': 'Student 5'},
        participantGrades: const {'me': 'Class 12', 'peer_005': 'Class 12'},
        participantEmails: const {'peer_005': 'student5@example.com'},
        lastMessage: 'Updated latest reply',
        lastSenderId: 'peer_005',
        lastMessageAt: base.add(const Duration(hours: 10)),
      ),
    ];

    final all = mergeActiveChatThreads(
      rooms: rooms,
      contacts: contacts,
      myUid: 'me',
    );

    // No cap at 20/50 — all 160 persisted, zero duplicates
    expect(all.length, 160);
    expect(all.first.peerUid('me'), 'peer_005');
    expect(all.first.lastMessage, 'Updated latest reply');
    expect(all.any((r) => r.peerUid('me') == 'peer_000'), isTrue);

    // Search matches email inside merged threads
    final emailMatch = mergeActiveChatThreads(
      rooms: rooms,
      contacts: contacts,
      myUid: 'me',
      query: 'student142@example.com',
    );
    expect(emailMatch.map((r) => r.peerUid('me')).toList(), ['peer_142']);
  });

  test('AppNotifier.formatChatError surfaces exact error code in English and Hindi', () {
    final permErr = FirebaseException(
      plugin: 'cloud_firestore',
      code: 'permission-denied',
      message: 'Missing or insufficient permissions.',
    );
    final enMsg = AppNotifier.formatChatError(permErr, isHindi: false);
    final hiMsg = AppNotifier.formatChatError(permErr, isHindi: true);
    expect(enMsg, contains('permission-denied'));
    expect(hiMsg, contains('permission-denied'));
    expect(hiMsg, contains('चैट अनुमति अस्वीकृत'));

    final unavailErr = FirebaseException(
      plugin: 'cloud_firestore',
      code: 'unavailable',
      message: 'Offline',
    );
    expect(
      AppNotifier.formatChatError(unavailErr, isHindi: false, action: 'send'),
      contains('unavailable'),
    );
  });
}
