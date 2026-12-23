import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/glass_surface.dart';
import '../../../core/widgets/press_scale.dart';
import '../../../core/widgets/primary_button.dart';
import '../../../models/chat_models.dart';
import '../../../models/user_profile.dart';
import '../../../services/firestore_service.dart';
import '../../profile/screens/edit_profile_screen.dart';
import 'chat_room_screen.dart';

/// WhatsApp-style personal 1-to-1 and global community group chat hub.
/// Requires a valid saved phone number before unlocking chat features.
class ChatsScreen extends StatefulWidget {
  const ChatsScreen({super.key, required this.profile});

  final UserProfile profile;

  @override
  State<ChatsScreen> createState() => _ChatsScreenState();
}

class _ChatsScreenState extends State<ChatsScreen> {
  int _selectedSegment = 0; // 0 = Chats, 1 = People
  final _searchController = TextEditingController();
  String _searchQuery = '';

  Stream<GroupChatSummary?>? _groupStream;
  Stream<List<DirectChatRoom>>? _directChatsStream;
  Stream<List<DirectoryUser>>? _directoryStream;

  void _ensureStreams(FirestoreService firestore) {
    _groupStream ??= firestore.streamGroupSummary();
    _directChatsStream ??= firestore.streamDirectChats(widget.profile.uid);
    _directoryStream ??= firestore.streamUserDirectory();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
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

  /// Shows the user's public Firestore directory details + Start Chat action.
  /// Private phone numbers and emails remain strictly hidden.
  void _showUserSheet(DirectoryUser peer) {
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
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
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
                'Private phone number & email are protected by AARTAV privacy rules.',
                textAlign: TextAlign.center,
                style: sheetCtx.textStyles.labelSmall,
              ),
              const SizedBox(height: 18),
              PrimaryButton(
                label: 'Message ${peer.fullName.split(' ').first}',
                icon: CupertinoIcons.chat_bubble_text_fill,
                onPressed: () {
                  Navigator.of(sheetCtx).pop();
                  _openDirectWithPeer(peer);
                },
              ),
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
    final bottomClearance =
        MediaQuery.paddingOf(context).bottom + AppConstants.bottomNavContentClearance;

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

    final firestore = context.read<FirestoreService>();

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
                      onTap: () => setState(() => _selectedSegment = 1),
                      enableHaptics: true,
                      child: Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: context.glass.accentSoft,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          CupertinoIcons.square_pencil,
                          size: 18,
                          color: context.colors.primary,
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
                        ? 'Search chats...'
                        : 'Search students by name or class...',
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
                  child: _selectedSegment == 0
                      ? _buildChatsList(firestore, bottomClearance)
                      : _buildPeopleDirectory(firestore, bottomClearance),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildChatsList(FirestoreService firestore, double bottomClearance) {
    _ensureStreams(firestore);
    return StreamBuilder<GroupChatSummary?>(
      stream: _groupStream,
      builder: (context, groupSnap) {
        final group = groupSnap.data;
        final matchesGroup = _searchQuery.isEmpty ||
            'aartav community group'.contains(_searchQuery);

        return StreamBuilder<List<DirectChatRoom>>(
          stream: _directChatsStream,
          builder: (context, directSnap) {
            final rooms = (directSnap.data ?? const []).where((r) {
              if (_searchQuery.isEmpty) return true;
              return r
                      .peerName(widget.profile.uid)
                      .toLowerCase()
                      .contains(_searchQuery) ||
                  r.lastMessage.toLowerCase().contains(_searchQuery);
            }).toList();

            return StreamBuilder<List<DirectoryUser>>(
              stream: _directoryStream,
              builder: (context, dirSnap) {
                final peers = (dirSnap.data ?? const [])
                    .where((u) => u.uid != widget.profile.uid)
                    .toList();

                return ListView(
                  physics: const BouncingScrollPhysics(),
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
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              'AARTAV Community',
                                              style: context
                                                  .textStyles.titleSmall
                                                  ?.copyWith(
                                                fontSize: 15.5,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ),
                                          if (group != null)
                                            Text(
                                              _formatListTime(
                                                group.lastMessageAt,
                                              ),
                                              style: context
                                                  .textStyles.labelSmall,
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
                    ...rooms.map((room) {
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
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              peerName,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: context
                                                  .textStyles.titleSmall,
                                            ),
                                          ),
                                          Text(
                                            _formatListTime(room.lastMessageAt),
                                            style:
                                                context.textStyles.labelSmall,
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 3),
                                      Row(
                                        children: [
                                          if (isMine &&
                                              room.lastMessage.isNotEmpty) ...[
                                            Icon(
                                              Icons.done_all_rounded,
                                              size: 13,
                                              color: context.colors.primary,
                                            ),
                                            const SizedBox(width: 3),
                                          ],
                                          Expanded(
                                            child: Text(
                                              room.lastMessage.isNotEmpty
                                                  ? room.lastMessage
                                                  : 'Tap to start chatting',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style:
                                                  context.textStyles.bodySmall,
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
                    if (peers.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
                        child: Text(
                          'Registered Students (${peers.length})',
                          style: context.textStyles.labelMedium,
                        ),
                      ),
                      ...peers.take(6).map(
                            (peer) => Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: _buildUserRow(peer),
                            ),
                          ),
                    ] else if (rooms.isEmpty)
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
                              'No personal chats yet',
                              style: context.textStyles.titleSmall,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Other students who join AARTAV will appear here automatically. Tap any student to view details or start chatting.',
                              textAlign: TextAlign.center,
                              style: context.textStyles.bodySmall,
                            ),
                          ],
                        ),
                      ),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }

  Widget _buildPeopleDirectory(
    FirestoreService firestore,
    double bottomClearance,
  ) {
    _ensureStreams(firestore);
    return StreamBuilder<List<DirectoryUser>>(
      stream: _directoryStream,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(
            child: CircularProgressIndicator(strokeWidth: 2.2),
          );
        }

        final peers = (snapshot.data ?? const [])
            .where((u) => u.uid != widget.profile.uid)
            .where((u) {
              if (_searchQuery.isEmpty) return true;
              return u.fullName.toLowerCase().contains(_searchQuery) ||
                  u.grade.toLowerCase().contains(_searchQuery) ||
                  u.board.toLowerCase().contains(_searchQuery);
            })
            .toList();

        if (peers.isEmpty) {
          return ListView(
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
                      'No other students found yet',
                      style: context.textStyles.titleSmall,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'As soon as more students register on AARTAV, they will appear here for private 1-to-1 chat. Private phone numbers & emails stay hidden.',
                      textAlign: TextAlign.center,
                      style: context.textStyles.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          );
        }

        return ListView.separated(
          physics: const BouncingScrollPhysics(),
          padding: EdgeInsets.only(bottom: bottomClearance),
          itemCount: peers.length,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (context, index) => _buildUserRow(peers[index]),
        );
      },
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
              onPressed: () => _openDirectWithPeer(peer),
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
