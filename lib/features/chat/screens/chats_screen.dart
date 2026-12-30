import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/l10n/locale_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/app_notifier.dart';
import '../../../core/widgets/glass_surface.dart';
import '../../../core/widgets/press_scale.dart';
import '../../../core/widgets/primary_button.dart';
import '../../../models/chat_models.dart';
import '../../../models/user_profile.dart';
import '../../../services/firestore_service.dart';
import '../../../services/local_prefs_service.dart';
import '../../profile/screens/edit_profile_screen.dart';
import 'chat_room_screen.dart';

/// Returns active 1-to-1 chat threads (those with at least one message),
/// sorted newest-first by `lastMessageAt`.
List<DirectChatRoom> filterActiveChatRooms({
  required List<DirectChatRoom> rooms,
  required String myUid,
  String query = '',
}) {
  final q = query.trim().toLowerCase();
  final active = rooms.where((r) => r.lastMessage.trim().isNotEmpty).where((r) {
    if (q.isEmpty) return true;
    final peer = r.peerUid(myUid);
    final email = (r.participantEmails[peer] ?? '').toLowerCase();
    return r.peerName(myUid).toLowerCase().contains(q) ||
        r.peerGrade(myUid).toLowerCase().contains(q) ||
        email.contains(q) ||
        r.lastMessage.toLowerCase().contains(q);
  }).toList()
    ..sort((a, b) => b.lastMessageAt.compareTo(a.lastMessageAt));
  return active;
}

/// Merges live `chats` rooms with persistent `users/{uid}/contacts` entries
/// without duplicates and with NO artificial cap (supports 100–150+ threads).
/// Includes initiated threads even before the first message so started chats
/// persist in the Chats tab across restarts and directory pagination.
List<DirectChatRoom> mergeActiveChatThreads({
  required List<DirectChatRoom> rooms,
  required List<UserContact> contacts,
  required String myUid,
  String query = '',
}) {
  final byChatId = <String, DirectChatRoom>{};

  for (final room in rooms) {
    final peer = room.peerUid(myUid);
    if (peer.isEmpty || peer == myUid) continue;
    final id = room.chatId.trim().isNotEmpty
        ? room.chatId.trim()
        : FirestoreService.directChatIdFor(myUid, peer);
    byChatId[id] = room;
  }

  for (final contact in contacts) {
    if (contact.peerUid.isEmpty || contact.peerUid == myUid) continue;
    final id = contact.chatId.trim().isNotEmpty
        ? contact.chatId.trim()
        : FirestoreService.directChatIdFor(myUid, contact.peerUid);
    final existing = byChatId[id];
    if (existing == null) {
      byChatId[id] = contact.toDirectChatRoom(myUid);
    } else {
      final useContactLast =
          contact.lastMessage.trim().isNotEmpty &&
              (existing.lastMessage.trim().isEmpty ||
                  contact.updatedAt.isAfter(existing.lastMessageAt));
      final mergedNames = Map<String, String>.from(existing.participantNames);
      if ((mergedNames[contact.peerUid]?.trim().isEmpty ?? true) &&
          contact.displayName.trim().isNotEmpty) {
        mergedNames[contact.peerUid] = contact.displayName.trim();
      }
      final mergedGrades = Map<String, String>.from(existing.participantGrades);
      if ((mergedGrades[contact.peerUid]?.trim().isEmpty ?? true) &&
          contact.grade.trim().isNotEmpty) {
        mergedGrades[contact.peerUid] = contact.grade.trim();
      }
      final mergedEmails = Map<String, String>.from(existing.participantEmails);
      if ((mergedEmails[contact.peerUid]?.trim().isEmpty ?? true) &&
          contact.email.trim().isNotEmpty) {
        mergedEmails[contact.peerUid] = contact.email.trim();
      }
      byChatId[id] = DirectChatRoom(
        chatId: id,
        participants: existing.participants.isNotEmpty
            ? existing.participants
            : ([myUid, contact.peerUid]..sort()),
        participantNames: mergedNames,
        participantGrades: mergedGrades,
        participantEmails: mergedEmails,
        lastMessage:
            useContactLast ? contact.lastMessage : existing.lastMessage,
        lastSenderId:
            useContactLast ? contact.lastSenderId : existing.lastSenderId,
        lastMessageAt: contact.updatedAt.isAfter(existing.lastMessageAt)
            ? contact.updatedAt
            : existing.lastMessageAt,
        createdAt: existing.createdAt ?? contact.createdAt,
      );
    }
  }

  final q = query.trim().toLowerCase();
  final merged = byChatId.values.where((r) {
    if (q.isEmpty) return true;
    final peer = r.peerUid(myUid);
    final email = (r.participantEmails[peer] ?? '').toLowerCase();
    return r.peerName(myUid).toLowerCase().contains(q) ||
        r.peerGrade(myUid).toLowerCase().contains(q) ||
        email.contains(q) ||
        r.lastMessage.toLowerCase().contains(q);
  }).toList()
    ..sort((a, b) => b.lastMessageAt.compareTo(a.lastMessageAt));
  return merged;
}

/// Returns ONLY known contacts / initiated connections who do NOT yet have an
/// active daily chat thread — completely excluding unknown public strangers.
List<DirectoryUser> filterKnownPeopleWithoutActiveChats({
  required String myUid,
  required List<DirectChatRoom> rooms,
  required List<DirectoryUser> knownContacts,
  required List<DirectoryUser> directory,
  String query = '',
}) {
  final activePeerUids = rooms
      .where((r) => r.lastMessage.trim().isNotEmpty)
      .map((r) => r.peerUid(myUid))
      .where((id) => id.isNotEmpty && id != myUid)
      .toSet();

  // Union of explicitly saved contacts + initiated empty direct chat rooms
  final byUid = <String, DirectoryUser>{};
  for (final contact in knownContacts) {
    if (contact.uid.isNotEmpty && contact.uid != myUid) {
      byUid[contact.uid] = contact;
    }
  }
  final directoryByUid = {for (final d in directory) d.uid: d};
  for (final room in rooms) {
    final peerUid = room.peerUid(myUid);
    if (peerUid.isEmpty || peerUid == myUid) continue;
    if (room.lastMessage.trim().isNotEmpty) continue;
    byUid.putIfAbsent(
      peerUid,
      () =>
          directoryByUid[peerUid] ??
          DirectoryUser(
            uid: peerUid,
            fullName: room.peerName(myUid),
            grade: room.peerGrade(myUid),
            lastSeen: room.lastMessageAt,
          ),
    );
  }
  // Refresh known contact display info from live directory when available
  for (final entry in byUid.entries.toList()) {
    final live = directoryByUid[entry.key];
    if (live != null) byUid[entry.key] = live;
  }

  final q = query.trim().toLowerCase();
  final result = byUid.values
      .where((u) => !activePeerUids.contains(u.uid))
      .where((u) {
        if (q.isEmpty) return true;
        return u.fullName.toLowerCase().contains(q) ||
            u.grade.toLowerCase().contains(q) ||
            u.board.toLowerCase().contains(q);
      })
      .toList()
    ..sort(
      (a, b) => a.fullName.toLowerCase().compareTo(b.fullName.toLowerCase()),
    );
  return result;
}

/// WhatsApp-style personal 1-to-1 and global community group chat hub:
/// - `Chats` tab: active conversation threads sorted newest-first (cache-first).
/// - `People` tab: ONLY known contacts/connections without an active chat thread
///   (unknown/stranger public users are never listed passively).
/// - Anchored `ScrollController(keepScrollOffset: true)` per tab + pull-to-refresh.
class ChatsScreen extends StatefulWidget {
  const ChatsScreen({super.key, required this.profile});

  final UserProfile profile;

  @override
  State<ChatsScreen> createState() => _ChatsScreenState();
}

class _ChatsScreenState extends State<ChatsScreen> {
  final _prefs = const LocalPrefsService();
  final _searchController = TextEditingController();
  final _chatsScrollController = ScrollController(keepScrollOffset: true);
  final _peopleScrollController = ScrollController(keepScrollOffset: true);

  int _selectedSegment = 0; // 0 = Chats, 1 = People
  String _searchQuery = '';

  static const int _peoplePageSize = 25;

  GroupChatSummary? _groupSummary;
  List<DirectChatRoom> _directRooms = const [];
  List<UserContact> _userContacts = const [];
  List<DirectoryUser> _knownContacts = const [];
  List<DirectoryUser> _pagedUsers = const [];
  List<DirectoryUser> _peopleSearchResults = const [];
  bool _searchingPeople = false;
  Timer? _peopleSearchTimer;
  int _peopleSearchToken = 0;

  Object? _peopleCursor;
  bool _hasMorePeople = true;
  bool _loadingPeople = false;
  bool _loadingMorePeople = false;
  bool _peopleLoadFailed = false;
  bool _cacheLoaded = false;

  StreamSubscription<GroupChatSummary?>? _groupSub;
  StreamSubscription<List<DirectChatRoom>>? _directSub;
  StreamSubscription<List<UserContact>>? _contactsSub;
  bool _streamsBound = false;

  @override
  void initState() {
    super.initState();
    _peopleScrollController.addListener(_onPeopleScroll);
    unawaited(_hydrateCache());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_streamsBound && widget.profile.hasValidPhone) {
      final firestore = context.read<FirestoreService>();
      _bindStreams(firestore);
      unawaited(_refreshPeople(firestore));
    }
  }

  @override
  void didUpdateWidget(covariant ChatsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.profile.uid != widget.profile.uid) {
      _cancelStreams();
      _peopleSearchTimer?.cancel();
      _cacheLoaded = false;
      _userContacts = const [];
      _directRooms = const [];
      _pagedUsers = const [];
      _peopleSearchResults = const [];
      _peopleCursor = null;
      _hasMorePeople = true;
      unawaited(_hydrateCache());
      if (widget.profile.hasValidPhone) {
        final firestore = context.read<FirestoreService>();
        _bindStreams(firestore);
        unawaited(_refreshPeople(firestore));
      }
    } else if (!oldWidget.profile.hasValidPhone &&
        widget.profile.hasValidPhone &&
        !_streamsBound) {
      final firestore = context.read<FirestoreService>();
      _bindStreams(firestore);
      unawaited(_refreshPeople(firestore));
    }
  }

  @override
  void dispose() {
    _cancelStreams();
    _peopleSearchTimer?.cancel();
    _peopleScrollController.removeListener(_onPeopleScroll);
    _searchController.dispose();
    _chatsScrollController.dispose();
    _peopleScrollController.dispose();
    super.dispose();
  }

  void _onPeopleScroll() {
    if (_selectedSegment != 1 || !_peopleScrollController.hasClients) return;
    if (_searchQuery.length >= 2) return;
    if (_loadingPeople || _loadingMorePeople || !_hasMorePeople) return;
    final pos = _peopleScrollController.position;
    if (pos.pixels >= pos.maxScrollExtent - 200) {
      unawaited(_loadMorePeople());
    }
  }

  void _onSearchChanged(String raw) {
    final normalized = raw.trim().toLowerCase();
    setState(() {
      _searchQuery = normalized;
      if (normalized.length < 2) {
        _peopleSearchResults = const [];
        _searchingPeople = false;
      }
    });
    _peopleSearchTimer?.cancel();
    if (_selectedSegment == 1 && normalized.length >= 2) {
      _peopleSearchTimer = Timer(
        const Duration(milliseconds: 280),
        () => unawaited(_runPeopleSearch(raw.trim())),
      );
    }
  }

  Future<void> _runPeopleSearch(String rawQuery) async {
    final trimmed = rawQuery.trim();
    if (trimmed.length < 2 || !mounted) return;
    final token = ++_peopleSearchToken;
    final uid = widget.profile.uid;
    final firestore = context.read<FirestoreService>();
    setState(() => _searchingPeople = true);
    try {
      final results = await firestore.searchUserDirectory(
        query: trimmed,
        limit: 25,
        excludeUid: uid,
      );
      if (!mounted || token != _peopleSearchToken || widget.profile.uid != uid) {
        return;
      }
      setState(() {
        _peopleSearchResults = results;
        _searchingPeople = false;
      });
    } catch (e) {
      if (kDebugMode) debugPrint('[PEOPLE_SEARCH_ERR] $e');
      if (!mounted || token != _peopleSearchToken) return;
      setState(() => _searchingPeople = false);
    }
  }

  Future<void> _hydrateCache() async {
    final uid = widget.profile.uid;
    final results = await Future.wait<Object?>([
      _prefs.getCachedGroupSummary(),
      _prefs.getCachedDirectChats(uid),
      _prefs.getKnownContacts(uid),
      _prefs.getCachedDirectory(uid),
    ]);
    if (!mounted || widget.profile.uid != uid) return;

    final groupJson = results[0] as Map<String, dynamic>?;
    final roomsJson = results[1] as List<Map<String, dynamic>>;
    final contactsJson = results[2] as List<Map<String, dynamic>>;
    final dirJson = results[3] as List<Map<String, dynamic>>;

    setState(() {
      _groupSummary ??=
          groupJson == null ? null : GroupChatSummary.fromCacheJson(groupJson);
      if (_directRooms.isEmpty && roomsJson.isNotEmpty) {
        _directRooms = roomsJson.map(DirectChatRoom.fromCacheJson).toList()
          ..sort((a, b) => b.lastMessageAt.compareTo(a.lastMessageAt));
      }
      if (_knownContacts.isEmpty && contactsJson.isNotEmpty) {
        _knownContacts = contactsJson.map(DirectoryUser.fromCacheJson).toList();
      }
      if (_pagedUsers.isEmpty && dirJson.isNotEmpty) {
        _pagedUsers = dirJson
            .map(DirectoryUser.fromCacheJson)
            .where((u) => u.uid != uid)
            .toList();
      }
      _cacheLoaded = true;
    });
  }

  void _persistMergedChats(String uid) {
    final merged = mergeActiveChatThreads(
      rooms: _directRooms,
      contacts: _userContacts,
      myUid: uid,
    );
    unawaited(
      _prefs.saveCachedDirectChats(
        uid,
        merged.map((r) => r.toCacheJson()).toList(),
      ),
    );
  }

  Future<void> _refreshPeople([FirestoreService? overrideFirestore]) async {
    if (_loadingPeople) return;
    final firestore = overrideFirestore ?? context.read<FirestoreService>();
    final uid = widget.profile.uid;
    setState(() {
      _loadingPeople = true;
      _peopleLoadFailed = false;
    });
    try {
      final page = await firestore.fetchUserDirectoryPage(
        limit: _peoplePageSize,
        excludeUid: uid,
      );
      if (!mounted || widget.profile.uid != uid) return;
      final dedup = <String, DirectoryUser>{
        for (final u in page.users)
          if (u.uid != uid) u.uid: u,
      };
      final list = dedup.values.toList()
        ..sort(
          (a, b) => a.fullName.toLowerCase().compareTo(b.fullName.toLowerCase()),
        );
      setState(() {
        _pagedUsers = list;
        _peopleCursor = page.lastCursor;
        _hasMorePeople = page.hasMore;
        _loadingPeople = false;
        _peopleLoadFailed = false;
      });
      unawaited(
        _prefs.saveCachedDirectory(
          uid,
          list.map((u) => u.toCacheJson()).toList(),
        ),
      );
    } catch (_) {
      if (!mounted || widget.profile.uid != uid) return;
      setState(() {
        _loadingPeople = false;
        _peopleLoadFailed = true;
      });
    }
  }

  Future<void> _loadMorePeople() async {
    if (_loadingPeople || _loadingMorePeople || !_hasMorePeople) return;
    final firestore = context.read<FirestoreService>();
    final uid = widget.profile.uid;
    setState(() => _loadingMorePeople = true);
    try {
      final page = await firestore.fetchUserDirectoryPage(
        limit: _peoplePageSize,
        startAfter: _peopleCursor,
        excludeUid: uid,
      );
      if (!mounted || widget.profile.uid != uid) return;
      final merged = <String, DirectoryUser>{
        for (final u in _pagedUsers) u.uid: u,
      };
      for (final u in page.users) {
        if (u.uid != uid) merged[u.uid] = u;
      }
      final list = merged.values.toList()
        ..sort(
          (a, b) => a.fullName.toLowerCase().compareTo(b.fullName.toLowerCase()),
        );
      setState(() {
        _pagedUsers = list;
        _peopleCursor = page.lastCursor;
        _hasMorePeople = page.hasMore;
        _loadingMorePeople = false;
        _peopleLoadFailed = false;
      });
      unawaited(
        _prefs.saveCachedDirectory(
          uid,
          list.map((u) => u.toCacheJson()).toList(),
        ),
      );
    } catch (_) {
      if (!mounted || widget.profile.uid != uid) return;
      setState(() {
        _loadingMorePeople = false;
        _peopleLoadFailed = true;
      });
    }
  }

  void _bindStreams(FirestoreService firestore) {
    _cancelStreams();
    _streamsBound = true;
    final uid = widget.profile.uid;

    _groupSub = firestore.streamGroupSummary().listen(
      (summary) {
        if (!mounted) return;
        setState(() => _groupSummary = summary);
        if (summary != null) {
          unawaited(_prefs.saveCachedGroupSummary(summary.toCacheJson()));
        }
      },
      onError: (Object e) {
        if (kDebugMode) debugPrint('[GROUP_SUMMARY_STREAM_ERR] $e');
      },
    );

    _directSub = firestore.streamDirectChats(uid).listen(
      (rooms) {
        final sorted = List<DirectChatRoom>.from(rooms)
          ..sort((a, b) => b.lastMessageAt.compareTo(a.lastMessageAt));
        if (!mounted) return;
        setState(() => _directRooms = sorted);
        _persistMergedChats(uid);
      },
      onError: (Object e) {
        if (kDebugMode) debugPrint('[DIRECT_CHATS_STREAM_ERR] $e');
      },
    );

    _contactsSub = firestore.streamUserContacts(uid).listen(
      (contacts) {
        if (!mounted) return;
        setState(() => _userContacts = contacts);
        _persistMergedChats(uid);
      },
      onError: (Object e) {
        if (kDebugMode) debugPrint('[USER_CONTACTS_STREAM_ERR] $e');
      },
    );
  }

  void _cancelStreams() {
    _groupSub?.cancel();
    _groupSub = null;
    _directSub?.cancel();
    _directSub = null;
    _contactsSub?.cancel();
    _contactsSub = null;
    _streamsBound = false;
  }

  Future<void> _handleRefresh() async {
    final firestore = context.read<FirestoreService>();
    _bindStreams(firestore);
    await Future.wait([
      _hydrateCache(),
      _refreshPeople(firestore),
    ]);
  }

  void _openEditProfile() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => EditProfileScreen(profile: widget.profile),
      ),
    );
  }

  Future<void> _openGroupChat() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ChatRoomScreen.group(me: widget.profile),
      ),
    );
  }

  Future<void> _openDirectWithPeer(DirectoryUser peer) async {
    final firestore = context.read<FirestoreService>();
    final isHindi = context.readL10n.isHindi;
    final cleanGrade = peer.grade.trim().isNotEmpty ? peer.grade.trim() : 'Student';
    try {
      final chatId = await firestore.ensureDirectChat(
        me: widget.profile,
        peer: peer,
      );
      await _prefs.upsertKnownContact(widget.profile.uid, peer.toCacheJson());
      if (mounted) {
        final now = DateTime.now();
        setState(() {
          if (!_knownContacts.any((c) => c.uid == peer.uid)) {
            _knownContacts = [..._knownContacts, peer];
          }
          if (!_userContacts.any((c) => c.peerUid == peer.uid)) {
            _userContacts = [
              UserContact(
                peerUid: peer.uid,
                chatId: chatId,
                displayName: peer.fullName,
                grade: cleanGrade,
                updatedAt: now,
                createdAt: now,
              ),
              ..._userContacts,
            ];
          }
        });
        _persistMergedChats(widget.profile.uid);
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => ChatRoomScreen.direct(
              me: widget.profile,
              chatId: chatId,
              peerUid: peer.uid,
              peerName: peer.fullName,
              peerGrade: cleanGrade,
            ),
          ),
        );
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[CHAT_OPEN_ERR] peer=${peer.uid} err=$e');
      }
      if (mounted) {
        AppNotifier.showOnce(
          context,
          key: 'chat_open_error',
          isError: true,
          message: AppNotifier.formatChatError(
            e,
            isHindi: isHindi,
            action: 'open',
          ),
        );
      }
    }
  }

  void _openExistingDirect(DirectChatRoom room) {
    final myUid = widget.profile.uid;
    final peerUid = room.peerUid(myUid);
    final resolvedChatId = room.chatId.trim().isNotEmpty
        ? room.chatId.trim()
        : FirestoreService.directChatIdFor(myUid, peerUid);
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ChatRoomScreen.direct(
          me: widget.profile,
          chatId: resolvedChatId,
          peerUid: peerUid,
          peerName: room.peerName(myUid),
          peerGrade: room.peerGrade(myUid),
        ),
      ),
    );
  }

  Future<void> _saveContact(DirectoryUser peer) async {
    await _prefs.upsertKnownContact(widget.profile.uid, peer.toCacheJson());
    if (!mounted) return;
    setState(() {
      _knownContacts = [
        ..._knownContacts.where((c) => c.uid != peer.uid),
        peer,
      ];
      _selectedSegment = 1;
    });
    AppNotifier.showOnce(
      context,
      key: 'contact_saved_${peer.uid}',
      message: '${peer.fullName} added to People.',
      cooldown: const Duration(seconds: 2),
    );
  }

  Future<void> _removeContact(DirectoryUser peer) async {
    await _prefs.removeKnownContact(widget.profile.uid, peer.uid);
    if (!mounted) return;
    setState(() {
      _knownContacts = _knownContacts.where((c) => c.uid != peer.uid).toList();
    });
  }

  /// Opens a scalable modal to find a registered student by name prefix or
  /// exact Student ID using a bounded server-side Firestore query (max 12).
  void _showAddContactSheet() {
    final queryCtrl = TextEditingController();
    final firestore = context.read<FirestoreService>();
    Timer? debounce;
    List<DirectoryUser> matches = const [];
    bool searching = false;
    int reqToken = 0;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (sheetCtx, setSheetState) {
            final q = queryCtrl.text.trim();
            final alreadySaved = _knownContacts.map((c) => c.uid).toSet();

            void onQueryChanged(String value) {
              debounce?.cancel();
              final trimmed = value.trim();
              if (trimmed.length < 3) {
                setSheetState(() {
                  matches = const [];
                  searching = false;
                });
                return;
              }
              setSheetState(() => searching = true);
              debounce = Timer(const Duration(milliseconds: 280), () async {
                final token = ++reqToken;
                final results = await firestore.searchUserDirectory(
                  query: trimmed,
                  limit: 12,
                  excludeUid: widget.profile.uid,
                );
                if (!sheetCtx.mounted || token != reqToken) return;
                setSheetState(() {
                  matches = results;
                  searching = false;
                });
              });
            }

            return Padding(
              padding: EdgeInsets.fromLTRB(
                22,
                10,
                22,
                MediaQuery.viewInsetsOf(sheetCtx).bottom + 24,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Add Known Contact',
                    style: sheetCtx.textStyles.headlineMedium,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Type a friend’s full name (3+ letters) or Student ID to add them to your People list.',
                    style: sheetCtx.textStyles.bodySmall,
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: queryCtrl,
                    autofocus: true,
                    onChanged: onQueryChanged,
                    decoration: const InputDecoration(
                      hintText: 'Friend name or Student ID...',
                      prefixIcon: Icon(CupertinoIcons.search, size: 18),
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (q.length < 3)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        'Unknown public profiles stay hidden for privacy.',
                        style: sheetCtx.textStyles.labelSmall,
                      ),
                    )
                  else if (searching)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 18),
                      child: Center(
                        child: SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2.2),
                        ),
                      ),
                    )
                  else if (matches.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        'No matching student found.',
                        style: sheetCtx.textStyles.bodySmall,
                      ),
                    )
                  else
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 240),
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: matches.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (_, i) {
                          final peer = matches[i];
                          final saved = alreadySaved.contains(peer.uid);
                          return ElevatedSurfaceCard(
                            borderRadius: 16,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            child: Row(
                              children: [
                                CircleAvatar(
                                  radius: 18,
                                  backgroundColor: sheetCtx.glass.accentSoft,
                                  child: Text(
                                    peer.initials,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: sheetCtx.colors.primary,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        peer.fullName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: sheetCtx.textStyles.titleSmall,
                                      ),
                                      Text(
                                        peer.subtitle,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: sheetCtx.textStyles.labelSmall,
                                      ),
                                    ],
                                  ),
                                ),
                                TextButton(
                                  onPressed: () {
                                    Navigator.of(sheetCtx).pop();
                                    if (saved) {
                                      unawaited(_openDirectWithPeer(peer));
                                    } else {
                                      unawaited(_saveContact(peer));
                                    }
                                  },
                                  child: Text(saved ? 'Message' : 'Add'),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            );
          },
        );
      },
    ).whenComplete(() {
      debounce?.cancel();
      queryCtrl.dispose();
    });
  }

  /// Shows a known contact's details + Start Chat / Remove actions.
  void _showUserSheet(DirectoryUser peer) {
    final isSaved = _knownContacts.any((c) => c.uid == peer.uid);
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetCtx) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(22, 8, 22, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircleAvatar(
                radius: 34,
                backgroundColor: sheetCtx.glass.accentSoft,
                child: Text(
                  peer.initials,
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: sheetCtx.colors.primary,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                peer.fullName,
                style: sheetCtx.textStyles.headlineMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 4),
              Text(
                peer.subtitle,
                style: sheetCtx.textStyles.bodySmall,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: peer.isRecentlyActive
                      ? sheetCtx.glass.success.withValues(alpha: 0.14)
                      : sheetCtx.glass.cardMuted,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: peer.isRecentlyActive
                            ? sheetCtx.glass.success
                            : sheetCtx.glass.textTertiary,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      peer.isRecentlyActive
                          ? 'Active recently'
                          : 'Last seen ${_formatListTime(peer.lastSeen)}',
                      style: sheetCtx.textStyles.labelSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Private phone number & email stay hidden.',
                textAlign: TextAlign.center,
                style: sheetCtx.textStyles.labelSmall,
              ),
              const SizedBox(height: 18),
              PrimaryButton(
                label: 'Message ${peer.fullName.split(' ').first}',
                icon: CupertinoIcons.chat_bubble_text_fill,
                onPressed: () {
                  Navigator.of(sheetCtx).pop();
                  unawaited(_openDirectWithPeer(peer));
                },
              ),
              if (isSaved) ...[
                const SizedBox(height: 8),
                TextButton(
                  onPressed: () {
                    Navigator.of(sheetCtx).pop();
                    unawaited(_removeContact(peer));
                  },
                  child: Text(
                    'Remove from People',
                    style: TextStyle(color: sheetCtx.colors.error),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  String _formatListTime(DateTime date) {
    final now = DateTime.now();
    final isToday = now.year == date.year &&
        now.month == date.month &&
        now.day == date.day;
    if (isToday) return DateFormat('h:mm a').format(date);
    final diff = now.difference(date).inDays;
    if (diff == 1) return 'Yesterday';
    if (diff < 7) return DateFormat('EEE').format(date);
    return DateFormat('dd/MM/yy').format(date);
  }

  @override
  Widget build(BuildContext context) {
    final bottomClearance = MediaQuery.paddingOf(context).bottom +
        AppConstants.bottomNavContentClearance;

    // Phone-number gate: user must save a valid phone number before chatting
    if (!widget.profile.hasValidPhone) {
      return SafeArea(
        bottom: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: AppConstants.maxContentWidth,
            ),
            child: Padding(
              padding: EdgeInsets.fromLTRB(20, 14, 20, bottomClearance),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Chats', style: context.textStyles.displayMedium),
                  const SizedBox(height: 4),
                  Text(
                    'Personal messages & AARTAV community group.',
                    style: context.textStyles.bodySmall,
                  ),
                  Expanded(
                    child: Center(
                      child: GlassSurface(
                        borderRadius: 28,
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 60,
                              height: 60,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: context.glass.accentSoft,
                              ),
                              child: Icon(
                                CupertinoIcons.lock_shield_fill,
                                size: 28,
                                color: context.colors.primary,
                              ),
                            ),
                            const SizedBox(height: 16),
                            Text(
                              'Add Phone Number to Unlock Chat',
                              textAlign: TextAlign.center,
                              style: context.textStyles.headlineMedium,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'For a safer student community, please save your phone number in your profile before using Personal or Group Chat. '
                              'Your phone number stays 100% private and hidden from other users.',
                              textAlign: TextAlign.center,
                              style: context.textStyles.bodyMedium,
                            ),
                            const SizedBox(height: 20),
                            PrimaryButton(
                              label: 'Add Phone Number',
                              icon: CupertinoIcons.phone_fill,
                              onPressed: _openEditProfile,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return SafeArea(
      bottom: false,
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: AppConstants.maxContentWidth,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Chats', style: context.textStyles.displayMedium),
                          const SizedBox(height: 2),
                          Text(
                            'Personal messages & AARTAV community group.',
                            style: context.textStyles.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    PressScale(
                      onTap: _showAddContactSheet,
                      enableHaptics: true,
                      child: Tooltip(
                        message: 'Add contact',
                        child: Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: context.glass.accentSoft,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            CupertinoIcons.person_badge_plus,
                            size: 19,
                            color: context.colors.primary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _searchController,
                  onChanged: _onSearchChanged,
                  decoration: InputDecoration(
                    hintText: _selectedSegment == 0
                        ? 'Search active chats...'
                        : 'Search all users...',
                    prefixIcon: const Icon(CupertinoIcons.search, size: 18),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(
                              CupertinoIcons.xmark_circle_fill,
                              size: 17,
                            ),
                            onPressed: () {
                              _searchController.clear();
                              _onSearchChanged('');
                            },
                          )
                        : null,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 11,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: CupertinoSlidingSegmentedControl<int>(
                    groupValue: _selectedSegment,
                    backgroundColor: context.glass.cardMuted,
                    thumbColor: context.glass.cardSurface,
                    onValueChanged: (val) {
                      if (val != null) {
                        setState(() => _selectedSegment = val);
                        if (val == 1 && _searchQuery.length >= 2) {
                          unawaited(
                            _runPeopleSearch(_searchController.text.trim()),
                          );
                        }
                      }
                    },
                    children: {
                      0: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Text(
                          'Chats',
                          style: context.textStyles.labelMedium?.copyWith(
                            color: _selectedSegment == 0
                                ? context.colors.onSurface
                                : context.glass.textSecondary,
                          ),
                        ),
                      ),
                      1: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Text(
                          'People',
                          style: context.textStyles.labelMedium?.copyWith(
                            color: _selectedSegment == 1
                                ? context.colors.onSurface
                                : context.glass.textSecondary,
                          ),
                        ),
                      ),
                    },
                  ),
                ),
                const SizedBox(height: 14),
                Expanded(
                  // Preserve scroll position & instant tab switching with IndexedStack
                  child: IndexedStack(
                    index: _selectedSegment,
                    children: [
                      _buildChatsList(bottomClearance),
                      _buildPeopleList(bottomClearance),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildChatsList(double bottomClearance) {
    final group = _groupSummary;
    final matchesGroup = _searchQuery.isEmpty ||
        'aartav community group'.contains(_searchQuery);
    final activeRooms = mergeActiveChatThreads(
      rooms: _directRooms,
      contacts: _userContacts,
      myUid: widget.profile.uid,
      query: _searchQuery,
    );

    return RefreshIndicator(
      onRefresh: _handleRefresh,
      child: ListView(
        key: const PageStorageKey('chats_active_list'),
        controller: _chatsScrollController,
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        padding: EdgeInsets.only(bottom: bottomClearance),
        children: [
          if (matchesGroup)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: PressScale(
                onTap: _openGroupChat,
                enableHaptics: true,
                child: GlassSurface(
                  borderRadius: 22,
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      Container(
                        width: 50,
                        height: 50,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(16),
                          gradient: const LinearGradient(
                            colors: [
                              Color(0xFF0EA5E9),
                              Color(0xFF14B8A6),
                              Color(0xFFA855F7),
                            ],
                          ),
                        ),
                        child: const Icon(
                          CupertinoIcons.person_3_fill,
                          color: Colors.white,
                          size: 24,
                        ),
                      ),
                      const SizedBox(width: 13),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'AARTAV Community',
                                    style: context.textStyles.titleSmall
                                        ?.copyWith(
                                      fontSize: 15.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                if (group != null)
                                  Text(
                                    _formatListTime(group.lastMessageAt),
                                    style: context.textStyles.labelSmall,
                                  ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              (group?.lastMessage.isNotEmpty ?? false)
                                  ? '${group!.lastSenderName}: ${group.lastMessage}'
                                  : 'Global group chat · Tap to message everyone',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.textStyles.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ...activeRooms.map((room) {
            final peerName = room.peerName(widget.profile.uid);
            final initials = _initialsOf(peerName);
            final isMine = room.lastSenderId == widget.profile.uid;

            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: PressScale(
                onTap: () => _openExistingDirect(room),
                child: ElevatedSurfaceCard(
                  borderRadius: 20,
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 24,
                        backgroundColor: context.glass.accentSoft,
                        child: Text(
                          initials,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: context.colors.primary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 13),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    peerName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: context.textStyles.titleSmall,
                                  ),
                                ),
                                Text(
                                  _formatListTime(room.lastMessageAt),
                                  style: context.textStyles.labelSmall,
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Row(
                              children: [
                                if (isMine && room.lastMessage.isNotEmpty) ...[
                                  Icon(
                                    Icons.done_all_rounded,
                                    size: 13,
                                    color: context.colors.primary,
                                  ),
                                  const SizedBox(width: 3),
                                ],
                                Expanded(
                                  child: Text(
                                    room.lastMessage.trim().isNotEmpty
                                        ? room.lastMessage
                                        : 'Tap to start chatting',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: context.textStyles.bodySmall?.copyWith(
                                      fontStyle: room.lastMessage.trim().isEmpty
                                          ? FontStyle.italic
                                          : FontStyle.normal,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
          if (activeRooms.isEmpty && _cacheLoaded)
            ElevatedSurfaceCard(
              borderRadius: 22,
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  Icon(
                    CupertinoIcons.chat_bubble_2,
                    size: 32,
                    color: context.glass.textTertiary,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    _searchQuery.isEmpty
                        ? 'No active personal chats yet'
                        : 'No matching chats',
                    style: context.textStyles.titleSmall,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Message a saved friend from the People tab to start a thread here.',
                    textAlign: TextAlign.center,
                    style: context.textStyles.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  TextButton.icon(
                    onPressed: () => setState(() => _selectedSegment = 1),
                    icon: const Icon(CupertinoIcons.person_2, size: 16),
                    label: const Text('Open People'),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildPeopleList(double bottomClearance) {
    final myUid = widget.profile.uid;
    final byUid = <String, DirectoryUser>{};
    for (final u in _knownContacts) {
      if (u.uid.isNotEmpty && u.uid != myUid) byUid[u.uid] = u;
    }
    for (final u in _pagedUsers) {
      if (u.uid.isNotEmpty && u.uid != myUid) byUid[u.uid] = u;
    }
    for (final u in _peopleSearchResults) {
      if (u.uid.isNotEmpty && u.uid != myUid) byUid[u.uid] = u;
    }

    // Known peer emails (participant-scoped only; never exposed publicly).
    final knownEmails = <String, String>{};
    for (final c in _userContacts) {
      if (c.email.trim().isNotEmpty) {
        knownEmails[c.peerUid] = c.email.trim().toLowerCase();
      }
    }
    for (final r in _directRooms) {
      final peer = r.peerUid(myUid);
      final email = r.participantEmails[peer]?.trim().toLowerCase() ?? '';
      if (email.isNotEmpty) knownEmails[peer] = email;
    }

    final q = _searchQuery.trim().toLowerCase();
    final peers = byUid.values.where((u) {
      if (q.isEmpty) return true;
      final email = knownEmails[u.uid] ?? '';
      return u.fullName.toLowerCase().contains(q) ||
          u.grade.toLowerCase().contains(q) ||
          u.board.toLowerCase().contains(q) ||
          u.section.toLowerCase().contains(q) ||
          u.uid.toLowerCase().contains(q) ||
          email.contains(q);
    }).toList()
      ..sort(
        (a, b) => a.fullName.toLowerCase().compareTo(b.fullName.toLowerCase()),
      );

    final showFooter = q.length < 2 &&
        (_loadingMorePeople || _hasMorePeople || _peopleLoadFailed);
    final showInitialLoader =
        (_loadingPeople || _searchingPeople) && peers.isEmpty;

    return RefreshIndicator(
      onRefresh: _handleRefresh,
      child: showInitialLoader
          ? ListView(
              key: const PageStorageKey('chats_people_loading'),
              controller: _peopleScrollController,
              physics: const AlwaysScrollableScrollPhysics(
                parent: BouncingScrollPhysics(),
              ),
              padding: EdgeInsets.only(bottom: bottomClearance),
              children: const [
                SizedBox(height: 60),
                Center(child: CircularProgressIndicator(strokeWidth: 2.2)),
              ],
            )
          : peers.isEmpty
              ? ListView(
                  key: const PageStorageKey('chats_people_empty'),
                  controller: _peopleScrollController,
                  physics: const AlwaysScrollableScrollPhysics(
                    parent: BouncingScrollPhysics(),
                  ),
                  padding: EdgeInsets.only(bottom: bottomClearance),
                  children: [
                    ElevatedSurfaceCard(
                      borderRadius: 22,
                      padding: const EdgeInsets.all(22),
                      child: Column(
                        children: [
                          Icon(
                            CupertinoIcons.person_2,
                            size: 36,
                            color: context.glass.textTertiary,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            _peopleLoadFailed
                                ? 'Could not load users right now'
                                : q.isEmpty
                                    ? 'No registered users found yet'
                                    : 'No matching users',
                            style: context.textStyles.titleSmall,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _peopleLoadFailed
                                ? 'Pull down or tap Reload to try again.'
                                : q.isEmpty
                                    ? 'Pull down to refresh the student directory.'
                                    : 'Try another name or tap Load More to fetch additional users.',
                            textAlign: TextAlign.center,
                            style: context.textStyles.bodySmall,
                          ),
                          const SizedBox(height: 14),
                          if (_hasMorePeople && q.isNotEmpty)
                            FilledButton.tonalIcon(
                              onPressed:
                                  _loadingMorePeople ? null : _loadMorePeople,
                              icon: const Icon(
                                CupertinoIcons.arrow_down_circle,
                                size: 16,
                              ),
                              label: const Text('Load More'),
                            )
                          else
                            OutlinedButton.icon(
                              onPressed: () => unawaited(_refreshPeople()),
                              icon: const Icon(
                                CupertinoIcons.arrow_2_circlepath,
                                size: 16,
                              ),
                              label: const Text('Reload'),
                            ),
                        ],
                      ),
                    ),
                  ],
                )
              : ListView.separated(
                  key: const PageStorageKey('chats_people_list'),
                  controller: _peopleScrollController,
                  physics: const AlwaysScrollableScrollPhysics(
                    parent: BouncingScrollPhysics(),
                  ),
                  padding: EdgeInsets.only(bottom: bottomClearance),
                  itemCount: peers.length + (showFooter ? 1 : 0),
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    if (index == peers.length) {
                      return Padding(
                        padding: const EdgeInsets.only(top: 4, bottom: 8),
                        child: Center(
                          child: _loadingMorePeople
                              ? const SizedBox(
                                  width: 24,
                                  height: 24,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.2,
                                  ),
                                )
                              : OutlinedButton.icon(
                                  key: const ValueKey('people_load_more_btn'),
                                  onPressed: _peopleLoadFailed
                                      ? () => unawaited(_loadMorePeople())
                                      : () => unawaited(_loadMorePeople()),
                                  icon: Icon(
                                    _peopleLoadFailed
                                        ? CupertinoIcons.arrow_2_circlepath
                                        : CupertinoIcons.arrow_down_circle,
                                    size: 16,
                                  ),
                                  label: Text(
                                    _peopleLoadFailed
                                        ? 'Retry Load More'
                                        : 'Load More',
                                  ),
                                ),
                        ),
                      );
                    }
                    return _buildUserRow(peers[index]);
                  },
                ),
    );
  }

  Widget _buildUserRow(DirectoryUser peer) {
    return PressScale(
      onTap: () => _showUserSheet(peer),
      child: ElevatedSurfaceCard(
        borderRadius: 20,
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Stack(
              children: [
                CircleAvatar(
                  radius: 23,
                  backgroundColor: context.glass.accentSoft,
                  child: Text(
                    peer.initials,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: context.colors.primary,
                    ),
                  ),
                ),
                if (peer.isRecentlyActive)
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: Container(
                      width: 11,
                      height: 11,
                      decoration: BoxDecoration(
                        color: context.glass.success,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: context.glass.cardSurface,
                          width: 2,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    peer.fullName,
                    style: context.textStyles.titleSmall,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    peer.subtitle,
                    style: context.textStyles.bodySmall,
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Chat with ${peer.fullName}',
              style: IconButton.styleFrom(
                backgroundColor: context.glass.accentSoft,
              ),
              onPressed: () => unawaited(_openDirectWithPeer(peer)),
              icon: Icon(
                CupertinoIcons.chat_bubble_text_fill,
                size: 18,
                color: context.colors.primary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _initialsOf(String name) {
    final parts =
        name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return 'S';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }
}
