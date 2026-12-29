import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_constants.dart';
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
    return r.peerName(myUid).toLowerCase().contains(q) ||
        r.lastMessage.toLowerCase().contains(q);
  }).toList()
    ..sort((a, b) => b.lastMessageAt.compareTo(a.lastMessageAt));
  return active;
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

  static const int _peoplePageSize = 20;

  GroupChatSummary? _groupSummary;
  List<DirectChatRoom> _directRooms = const [];
  List<DirectoryUser> _knownContacts = const [];
  List<DirectoryUser> _directoryCache = const [];
  List<DirectoryUser> _pagedUsers = const [];
  Object? _peopleCursor;
  bool _hasMorePeople = true;
  bool _loadingPeople = false;
  bool _loadingMorePeople = false;
  bool _peopleLoadFailed = false;
  bool _cacheLoaded = false;

  StreamSubscription<GroupChatSummary?>? _groupSub;
  StreamSubscription<List<DirectChatRoom>>? _directSub;
  StreamSubscription<List<DirectoryUser>>? _directorySub;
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
      _cacheLoaded = false;
      _pagedUsers = const [];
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
    _peopleScrollController.removeListener(_onPeopleScroll);
    _searchController.dispose();
    _chatsScrollController.dispose();
    _peopleScrollController.dispose();
    super.dispose();
  }

  void _onPeopleScroll() {
    if (_selectedSegment != 1 || !_peopleScrollController.hasClients) return;
    if (_loadingPeople || _loadingMorePeople || !_hasMorePeople) return;
    final pos = _peopleScrollController.position;
    if (pos.pixels >= pos.maxScrollExtent - 200) {
      unawaited(_loadMorePeople());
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
      onError: (_) {},
    );

    _directSub = firestore.streamDirectChats(uid).listen(
      (rooms) {
        final sorted = List<DirectChatRoom>.from(rooms)
          ..sort((a, b) => b.lastMessageAt.compareTo(a.lastMessageAt));
        if (!mounted) return;
        setState(() => _directRooms = sorted);
        unawaited(
          _prefs.saveCachedDirectChats(
            uid,
            sorted.map((r) => r.toCacheJson()).toList(),
          ),
        );
      },
      onError: (_) {},
    );

    _directorySub = firestore.streamUserDirectory().listen(
      (users) {
        if (!mounted) return;
        setState(() => _directoryCache = users);
      },
      onError: (_) {},
    );
  }

  void _cancelStreams() {
    _groupSub?.cancel();
    _groupSub = null;
    _directSub?.cancel();
    _directSub = null;
    _directorySub?.cancel();
    _directorySub = null;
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
    try {
      await _prefs.upsertKnownContact(widget.profile.uid, peer.toCacheJson());
      if (mounted && !_knownContacts.any((c) => c.uid == peer.uid)) {
        setState(() => _knownContacts = [..._knownContacts, peer]);
      }
      if (!mounted) return;
      final firestore = context.read<FirestoreService>();
      final chatId = await firestore.ensureDirectChat(
        me: widget.profile,
        peer: peer,
      );
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ChatRoomScreen.direct(
            me: widget.profile,
            chatId: chatId,
            peerUid: peer.uid,
            peerName: peer.fullName,
            peerGrade: peer.subtitle,
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        AppNotifier.showOnce(
          context,
          key: 'chat_open_error',
          isError: true,
          message: AppNotifier.sanitizeErrorMessage(
            e,
            fallback: 'Could not open this chat right now.',
          ),
        );
      }
    }
  }

  void _openExistingDirect(DirectChatRoom room) {
    final myUid = widget.profile.uid;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ChatRoomScreen.direct(
          me: widget.profile,
          chatId: room.chatId,
          peerUid: room.peerUid(myUid),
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

  /// Opens a privacy-safe modal to add a known friend/contact by exact
  /// Student ID or full name (requires 3+ characters; never lists strangers).
  void _showAddContactSheet() {
    final queryCtrl = TextEditingController();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (sheetCtx, setSheetState) {
            final q = queryCtrl.text.trim().toLowerCase();
            final alreadySaved = _knownContacts.map((c) => c.uid).toSet();
            final matches = q.length < 3
                ? const <DirectoryUser>[]
                : _directoryCache
                    .where((u) => u.uid != widget.profile.uid)
                    .where(
                      (u) =>
                          u.uid.toLowerCase() == q ||
                          u.fullName.toLowerCase().contains(q),
                    )
                    .take(8)
                    .toList();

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
                    onChanged: (_) => setSheetState(() {}),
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
    ).whenComplete(queryCtrl.dispose);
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
                  onChanged: (v) =>
                      setState(() => _searchQuery = v.trim().toLowerCase()),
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
                              setState(() => _searchQuery = '');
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
                      if (val != null) setState(() => _selectedSegment = val);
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
    final activeRooms = filterActiveChatRooms(
      rooms: _directRooms,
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
                                    room.lastMessage,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: context.textStyles.bodySmall,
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
    // Live stream fallback when cache/paged list hasn't populated yet.
    if (byUid.isEmpty) {
      for (final u in _directoryCache) {
        if (u.uid.isNotEmpty && u.uid != myUid) byUid[u.uid] = u;
      }
    }

    final q = _searchQuery.trim().toLowerCase();
    final peers = byUid.values.where((u) {
      if (q.isEmpty) return true;
      return u.fullName.toLowerCase().contains(q) ||
          u.grade.toLowerCase().contains(q) ||
          u.board.toLowerCase().contains(q) ||
          u.section.toLowerCase().contains(q) ||
          u.uid.toLowerCase().contains(q);
    }).toList()
      ..sort(
        (a, b) => a.fullName.toLowerCase().compareTo(b.fullName.toLowerCase()),
      );

    final showFooter = _loadingMorePeople || _hasMorePeople || _peopleLoadFailed;
    final showInitialLoader = _loadingPeople && peers.isEmpty;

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
