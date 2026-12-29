import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/app_notifier.dart';
import '../../../core/widgets/glass_surface.dart';
import '../../../models/chat_models.dart';
import '../../../models/study_models.dart';
import '../../../models/user_profile.dart';
import '../../../services/admin_access_service.dart';
import '../../../services/firestore_service.dart';
import '../../../services/push_notification_service.dart';
import '../../../services/send_sound_service.dart';

/// Polished WhatsApp-style chat room screen supporting both 1-to-1 Personal
/// Chat and the shared AARTAV Community Group Chat:
/// - Memoized Firestore stream (zero listener resets on `setState`)
/// - Optimistic instant message rendering with clock / double-check / retry icons
/// - Grouped consecutive message bubbles & day dividers
/// - Auto-scroll anchored strictly to `maxScrollExtent` + "Jump to latest" pill
/// - Distinct crisp offline "tick" send sound (rate-limited, non-overlapping)
/// - Deduplicated error/status notices via [AppNotifier]
/// - Locked header height & localized keyboard-safe composer bar
class ChatRoomScreen extends StatefulWidget {
  const ChatRoomScreen.direct({
    super.key,
    required this.me,
    required this.chatId,
    required this.peerUid,
    required this.peerName,
    this.peerGrade = '',
  })  : isGroup = false,
        adminAccessService = null;

  const ChatRoomScreen.group({
    super.key,
    required this.me,
    this.adminAccessService,
  })  : isGroup = true,
        chatId = AppConstants.globalGroupRoomId,
        peerUid = '',
        peerName = 'AARTAV Community',
        peerGrade = 'Group chat for all AARTAV students';

  final UserProfile me;
  final bool isGroup;
  final String chatId;
  final String peerUid;
  final String peerName;
  final String peerGrade;
  final AdminAccessService? adminAccessService;

  @override
  State<ChatRoomScreen> createState() => _ChatRoomScreenState();
}

class _ChatRoomScreenState extends State<ChatRoomScreen> {
  final _messageController = TextEditingController();
  final _scrollController = ScrollController(keepScrollOffset: true);

  late final Stream<List<ChatMessage>> _messagesStream;
  final List<ChatMessage> _optimisticMessages = [];
  final Set<String> _locallyHiddenIds = {};
  ChatMessage? _selectedMessage;
  bool _showJumpToLatest = false;
  bool _scrollQueued = false;
  int _lastSeenCount = 0;
  bool _canPostInCommunity = true;
  bool _checkingAdmin = false;
  AdminAccessStatus? _adminStatus;

  static const _quickEmojis = [
    '👍', '❤️', '😂', '🙏', '🔥', '👏', '✨', '📚',
    '🎯', '💡', '✅', '🚀', '😊', '🤔', '💯', '🎉',
  ];

  PushNotificationService? _pushService;

  @override
  void initState() {
    super.initState();
    final firestore = context.read<FirestoreService>();
    _messagesStream = widget.isGroup
        ? firestore.streamGroupMessages()
        : firestore.streamDirectMessages(widget.chatId);
    _scrollController.addListener(_handleScroll);
    if (widget.isGroup) {
      // Fail-closed until verified against admins/{email} or role fallback.
      _canPostInCommunity = false;
      _checkingAdmin = true;
      unawaited(_resolveCommunityPostingAccess());
    }
    try {
      _pushService = context.read<PushNotificationService>();
      _pushService?.setActiveChat(widget.chatId);
    } on ProviderNotFoundException {
      // Safe no-op in isolated widget tests without PushNotificationService.
    }
  }

  Future<void> _resolveCommunityPostingAccess({bool forceRefresh = false}) async {
    if (mounted && forceRefresh) {
      setState(() => _checkingAdmin = true);
    }
    final service = widget.adminAccessService ?? AdminAccessService.instance;
    final status = await service.resolveAccess(
      profile: widget.me,
      forceRefresh: forceRefresh,
    );
    if (!mounted) return;
    setState(() {
      _adminStatus = status;
      _canPostInCommunity = status.canPostInCommunity;
      _checkingAdmin = false;
    });
  }

  void _handleScroll() {
    if (!_scrollController.hasClients) return;
    final dist =
        _scrollController.position.maxScrollExtent - _scrollController.offset;
    final shouldShow = dist > 180;
    if (shouldShow != _showJumpToLatest && mounted) {
      setState(() => _showJumpToLatest = shouldShow);
    }
  }

  @override
  void dispose() {
    if (_pushService?.activeChatId == widget.chatId) {
      _pushService?.setActiveChat(null);
    }
    _scrollController.removeListener(_handleScroll);
    _scrollController.dispose();
    _messageController.dispose();
    super.dispose();
  }

  Future<void> _send([String? overrideText]) async {
    if (widget.isGroup && !_canPostInCommunity) {
      AppNotifier.showOnce(
        context,
        key: 'community_admin_only',
        duration: AppNotifier.actionDuration,
        message: AdminAccessService.communityRestrictedMessageHi,
      );
      return;
    }
    if (!widget.me.hasValidPhone) {
      AppNotifier.showOnce(
        context,
        key: 'chat_phone_required',
        message: 'Please add your phone number in Profile to send messages.',
      );
      return;
    }
    final text = (overrideText ?? _messageController.text).trim();
    if (text.isEmpty) return;
    if (overrideText == null) _messageController.clear();

    // Subtle crisp "tick" sound (offline, rate-limited, respects silent mode)
    unawaited(SendSoundService.instance.playLiveChatSend());

    // Instant optimistic message rendering (clock icon while in-flight)
    final tempId = 'local_${DateTime.now().microsecondsSinceEpoch}';
    final optimistic = ChatMessage(
      id: tempId,
      senderId: widget.me.uid,
      senderName:
          widget.me.fullName.isEmpty ? 'Student' : widget.me.fullName,
      senderGrade: widget.me.grade ?? 'Student',
      text: text,
      createdAt: DateTime.now(),
      isPending: true,
    );
    setState(() => _optimisticMessages.add(optimistic));
    _scrollToBottom();

    final firestore = context.read<FirestoreService>();
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (widget.isGroup) {
        await firestore.sendGroupMessage(
          sender: widget.me,
          text: text,
        );
      } else {
        await firestore.sendDirectMessage(
          chatId: widget.chatId,
          sender: widget.me,
          peerUid: widget.peerUid,
          peerName: widget.peerName,
          peerGrade: widget.peerGrade,
          text: text,
        );
      }
      if (mounted) {
        setState(() {
          _optimisticMessages.removeWhere((m) => m.id == tempId);
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          final idx = _optimisticMessages.indexWhere((m) => m.id == tempId);
          if (idx != -1) {
            _optimisticMessages[idx] = ChatMessage(
              id: tempId,
              senderId: optimistic.senderId,
              senderName: optimistic.senderName,
              senderGrade: optimistic.senderGrade,
              text: optimistic.text,
              createdAt: optimistic.createdAt,
              isFailed: true,
            );
          }
        });
      }
      AppNotifier.showMessengerOnce(
        messenger,
        key: 'chat_send_failed',
        isError: true,
        message: AppNotifier.sanitizeErrorMessage(
          e,
          fallback: 'Message could not be sent. Tap the bubble to retry.',
        ),
      );
    }
  }

  void _retryFailed(ChatMessage msg) {
    setState(() => _optimisticMessages.removeWhere((m) => m.id == msg.id));
    unawaited(_send(msg.text));
  }

  void _scrollToBottom() {
    if (_scrollQueued) return;
    _scrollQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollQueued = false;
      if (!mounted || !_scrollController.hasClients) return;
      final maxExtent = _scrollController.position.maxScrollExtent;
      if ((maxExtent - _scrollController.offset).abs() < 2) return;
      _scrollController.animateTo(
        maxExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    });
  }

  Future<void> _confirmDelete(ChatMessage msg) async {
    if (msg.isPending) return;
    if (msg.isFailed) {
      setState(() {
        _optimisticMessages.removeWhere((m) => m.id == msg.id);
        _selectedMessage = null;
      });
      return;
    }

    final isMine = msg.isMine(widget.me.uid);
    final canDeleteForEveryone = isMine && !msg.isDeleted;

    final action = await showDialog<String>(
      context: context,
      builder: (dlgCtx) => AlertDialog(
        title: const Text('Delete message?'),
        content: Text(
          canDeleteForEveryone
              ? 'Choose whether to hide this message only for you or delete it for everyone.'
              : 'This message will be removed from your view only.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dlgCtx).pop('cancel'),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dlgCtx).pop('me'),
            child: const Text('Delete for me'),
          ),
          if (canDeleteForEveryone)
            TextButton(
              onPressed: () => Navigator.of(dlgCtx).pop('everyone'),
              child: Text(
                'Delete for everyone',
                style: TextStyle(color: dlgCtx.colors.error),
              ),
            ),
        ],
      ),
    );

    if (!mounted) return;
    setState(() => _selectedMessage = null);
    if (action == null || action == 'cancel') return;

    final firestore = context.read<FirestoreService>();
    final messenger = ScaffoldMessenger.of(context);
    final uid = widget.me.uid;

    if (action == 'me') {
      // Optimistically hide locally without jumping scroll position
      setState(() => _locallyHiddenIds.add(msg.id));
      try {
        if (widget.isGroup) {
          await firestore.deleteGroupMessageForMe(
            messageId: msg.id,
            uid: uid,
          );
        } else {
          await firestore.deleteDirectMessageForMe(
            chatId: widget.chatId,
            messageId: msg.id,
            uid: uid,
          );
        }
        AppNotifier.showMessengerOnce(
          messenger,
          key: 'chat_deleted_me_${msg.id}',
          message: 'Message deleted for you.',
          duration: AppNotifier.actionDuration,
          cooldown: const Duration(seconds: 1),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () {
              if (mounted) {
                setState(() => _locallyHiddenIds.remove(msg.id));
              }
              unawaited(
                (widget.isGroup
                        ? firestore.undoDeleteGroupMessageForMe(
                            messageId: msg.id,
                            uid: uid,
                          )
                        : firestore.undoDeleteDirectMessageForMe(
                            chatId: widget.chatId,
                            messageId: msg.id,
                            uid: uid,
                          ))
                    .catchError((Object e) {
                  AppNotifier.showMessengerOnce(
                    messenger,
                    key: 'chat_undo_failed',
                    isError: true,
                    duration: AppNotifier.actionDuration,
                    message: AppNotifier.sanitizeErrorMessage(
                      e,
                      fallback: 'Could not restore message.',
                    ),
                  );
                }),
              );
            },
          ),
        );
      } catch (e) {
        if (mounted) {
          setState(() => _locallyHiddenIds.remove(msg.id));
        }
        AppNotifier.showMessengerOnce(
          messenger,
          key: 'chat_delete_failed',
          isError: true,
          duration: AppNotifier.actionDuration,
          message: AppNotifier.sanitizeErrorMessage(
            e,
            fallback: 'Could not delete message right now.',
          ),
        );
      }
      return;
    }

    if (action == 'everyone') {
      try {
        if (widget.isGroup) {
          await firestore.deleteGroupMessageForEveryone(
            messageId: msg.id,
            deletedBy: uid,
          );
        } else {
          await firestore.deleteDirectMessageForEveryone(
            chatId: widget.chatId,
            messageId: msg.id,
            deletedBy: uid,
          );
        }
        AppNotifier.showMessengerOnce(
          messenger,
          key: 'chat_deleted_everyone',
          message: 'Message deleted for everyone.',
          duration: AppNotifier.actionDuration,
          cooldown: const Duration(seconds: 2),
        );
      } catch (e) {
        AppNotifier.showMessengerOnce(
          messenger,
          key: 'chat_delete_failed',
          isError: true,
          duration: AppNotifier.actionDuration,
          message: AppNotifier.sanitizeErrorMessage(
            e,
            fallback: 'Could not delete message for everyone.',
          ),
        );
      }
    }
  }

  void _showEmojiSheet() {
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetCtx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Quick Emoji', style: sheetCtx.textStyles.titleMedium),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: _quickEmojis.map((emoji) {
                return InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () {
                    final text = _messageController.text;
                    _messageController.value = TextEditingValue(
                      text: '$text$emoji',
                      selection: TextSelection.collapsed(
                        offset: text.length + emoji.length,
                      ),
                    );
                    Navigator.of(sheetCtx).pop();
                  },
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: sheetCtx.glass.cardMuted,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(emoji, style: const TextStyle(fontSize: 22)),
                  ),
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showShareNoteSheet() async {
    final firestore = context.read<FirestoreService>();
    List<StudyNote> notes = const [];
    try {
      notes = await firestore
          .streamNotes(widget.me.uid)
          .first
          .timeout(const Duration(seconds: 3));
    } catch (_) {}
    if (!mounted) return;

    showModalBottomSheet<void>(
      context: context,
      builder: (sheetCtx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Share Study Note', style: sheetCtx.textStyles.titleLarge),
            const SizedBox(height: 6),
            if (notes.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  'No saved notes yet. Create a note in the Study tab to share it cleanly in chat.',
                  style: sheetCtx.textStyles.bodySmall,
                ),
              )
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 280),
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: notes.length,
                  itemBuilder: (_, i) {
                    final n = notes[i];
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        CupertinoIcons.doc_text_fill,
                        color: sheetCtx.colors.primary,
                      ),
                      title: Text(n.title, maxLines: 1),
                      subtitle: Text(n.content, maxLines: 1),
                      onTap: () {
                        Navigator.of(sheetCtx).pop();
                        final snippet = n.content.length > 500
                            ? '${n.content.substring(0, 500)}…'
                            : n.content;
                        unawaited(_send('📝 ${n.title}\n$snippet'));
                      },
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  String _dayLabel(DateTime date) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final msgDay = DateTime(date.year, date.month, date.day);
    final diff = today.difference(msgDay).inDays;
    if (diff == 0) return 'Today';
    if (diff == 1) return 'Yesterday';
    return DateFormat('d MMM yyyy').format(date);
  }

  String _initials(String name) {
    final parts =
        name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return 'S';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    return Scaffold(
      resizeToAvoidBottomInset: false,
      backgroundColor: Colors.transparent,
      body: AmbientBackdrop(
        child: SafeArea(
          child: Padding(
            padding: EdgeInsets.only(bottom: keyboardInset),
            child: Column(
              children: [
                // Fixed-height sticky Liquid Glass top bar (never shifts on send)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
                  child: SizedBox(
                    height: 58,
                    child: GlassSurface(
                      borderRadius: 22,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 6,
                      ),
                      child: _selectedMessage != null
                          ? Row(
                              children: [
                                IconButton(
                                  tooltip: 'Cancel selection',
                                  onPressed: () =>
                                      setState(() => _selectedMessage = null),
                                  icon: const Icon(
                                    CupertinoIcons.xmark,
                                    size: 19,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    '1 message selected',
                                    style:
                                        context.textStyles.titleSmall?.copyWith(
                                      fontSize: 15,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Delete message',
                                  onPressed: () =>
                                      _confirmDelete(_selectedMessage!),
                                  icon: Icon(
                                    CupertinoIcons.trash,
                                    size: 20,
                                    color: context.colors.error,
                                  ),
                                ),
                              ],
                            )
                          : Row(
                    children: [
                      IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(CupertinoIcons.chevron_back, size: 20),
                      ),
                      if (widget.isGroup)
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(13),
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
                            size: 19,
                          ),
                        )
                      else
                        Stack(
                          children: [
                            CircleAvatar(
                              radius: 20,
                              backgroundColor: context.glass.accentSoft,
                              child: Text(
                                _initials(widget.peerName),
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: context.colors.primary,
                                ),
                              ),
                            ),
                            Positioned(
                              right: 0,
                              bottom: 0,
                              child: Container(
                                width: 10,
                                height: 10,
                                decoration: BoxDecoration(
                                  color: context.glass.success,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: context.glass.cardSurface,
                                    width: 1.8,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.peerName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.textStyles.titleSmall?.copyWith(
                                fontSize: 15.5,
                              ),
                            ),
                            Text(
                              widget.peerGrade.isNotEmpty
                                  ? widget.peerGrade
                                  : 'AARTAV Student',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.textStyles.labelSmall?.copyWith(
                                color: context.glass.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                  ),
                ),
                  ),
                ),
              Expanded(
                child: Stack(
                  children: [
                    StreamBuilder<List<ChatMessage>>(
                      stream: _messagesStream,
                      builder: (context, snapshot) {
                        if (snapshot.connectionState == ConnectionState.waiting &&
                            _optimisticMessages.isEmpty) {
                          return const Center(
                            child: CircularProgressIndicator(strokeWidth: 2.2),
                          );
                        }

                        final serverMsgs = snapshot.data ?? const [];
                        // Merge server messages + unconfirmed optimistic bubbles,
                        // excluding messages soft-deleted only for this user.
                        final pendingOnly = _optimisticMessages.where((opt) {
                          return opt.isFailed ||
                              !serverMsgs.any(
                                (s) =>
                                    s.senderId == opt.senderId &&
                                    s.text == opt.text &&
                                    s.createdAt
                                            .difference(opt.createdAt)
                                            .inSeconds
                                            .abs() <
                                        15,
                              );
                        }).toList();
                        final messages = [...serverMsgs, ...pendingOnly]
                            .where(
                              (m) =>
                                  !m.isHiddenFor(widget.me.uid) &&
                                  !_locallyHiddenIds.contains(m.id),
                            )
                            .toList();

                        if (messages.length > _lastSeenCount) {
                          final wasNearBottom = !_showJumpToLatest;
                          _lastSeenCount = messages.length;
                          if (wasNearBottom) _scrollToBottom();
                        } else if (messages.length < _lastSeenCount) {
                          // Deleting/hiding keeps scroll position anchored (no jump!).
                          _lastSeenCount = messages.length;
                        }

                        if (messages.isEmpty) {
                          return Center(
                            child: Padding(
                              padding: const EdgeInsets.all(28),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    widget.isGroup
                                        ? CupertinoIcons.person_3
                                        : CupertinoIcons.chat_bubble_text,
                                    size: 42,
                                    color: context.glass.textTertiary,
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    widget.isGroup
                                        ? 'Welcome to AARTAV Community'
                                        : 'Say hello to ${widget.peerName}',
                                    style: context.textStyles.titleMedium,
                                    textAlign: TextAlign.center,
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    widget.isGroup
                                        ? 'Everyone on AARTAV can discuss doubts, notes, and exams here.'
                                        : 'Messages are private to you and ${widget.peerName}.',
                                    style: context.textStyles.bodySmall,
                                    textAlign: TextAlign.center,
                                  ),
                                ],
                              ),
                            ),
                          );
                        }

                        return ListView.builder(
                          key: PageStorageKey('chat_room_${widget.chatId}'),
                          controller: _scrollController,
                          physics: const ClampingScrollPhysics(),
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                          itemCount: messages.length,
                          itemBuilder: (context, index) {
                            final msg = messages[index];
                            final isMine = msg.isMine(widget.me.uid);
                            final isSelected = _selectedMessage?.id == msg.id;
                            final prev = index > 0 ? messages[index - 1] : null;
                            final sameSenderAsPrev =
                                prev != null && prev.senderId == msg.senderId;
                            final showDatePill = prev == null ||
                                _dayLabel(prev.createdAt) !=
                                    _dayLabel(msg.createdAt);
                            final showSender = widget.isGroup &&
                                !isMine &&
                                (!sameSenderAsPrev || showDatePill);

                            return Column(
                              children: [
                                if (showDatePill)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 10,
                                    ),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: context.glass.cardMuted,
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Text(
                                        _dayLabel(msg.createdAt),
                                        style: context.textStyles.labelSmall
                                            ?.copyWith(
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ),
                                Align(
                                  alignment: isMine
                                      ? Alignment.centerRight
                                      : Alignment.centerLeft,
                                  child: GestureDetector(
                                    onTap: () {
                                      if (_selectedMessage != null) {
                                        setState(() => _selectedMessage = null);
                                        return;
                                      }
                                      if (msg.isFailed) _retryFailed(msg);
                                    },
                                    onLongPress: msg.isPending
                                        ? null
                                        : () => setState(
                                              () => _selectedMessage = msg,
                                            ),
                                    child: Container(
                                      constraints:
                                          const BoxConstraints(maxWidth: 315),
                                      margin: EdgeInsets.only(
                                        bottom: sameSenderAsPrev ? 3 : 8,
                                      ),
                                      padding: const EdgeInsets.fromLTRB(
                                        13,
                                        8,
                                        11,
                                        6,
                                      ),
                                      decoration: BoxDecoration(
                                        color: msg.isFailed
                                            ? context.colors.error
                                                .withValues(alpha: 0.9)
                                            : msg.isDeleted
                                                ? context.glass.cardMuted
                                                : isMine
                                                    ? context.colors.primary
                                                    : context.glass.cardSurface,
                                        borderRadius: BorderRadius.only(
                                          topLeft: Radius.circular(
                                            !isMine && sameSenderAsPrev
                                                ? 6
                                                : 18,
                                          ),
                                          topRight: Radius.circular(
                                            isMine && sameSenderAsPrev ? 6 : 18,
                                          ),
                                          bottomLeft: Radius.circular(
                                            isMine ? 18 : 5,
                                          ),
                                          bottomRight: Radius.circular(
                                            isMine ? 5 : 18,
                                          ),
                                        ),
                                        border: isSelected
                                            ? Border.all(
                                                color: context.colors.error,
                                                width: 1.8,
                                              )
                                            : (isMine && !msg.isDeleted)
                                                ? null
                                                : Border.all(
                                                    color: context
                                                        .glass.cardBorder,
                                                  ),
                                      ),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          if (showSender && !msg.isDeleted)
                                            Padding(
                                              padding: const EdgeInsets.only(
                                                bottom: 3,
                                              ),
                                              child: Text(
                                                msg.senderGrade.isNotEmpty
                                                    ? '${msg.senderName} · ${msg.senderGrade}'
                                                    : msg.senderName,
                                                style: TextStyle(
                                                  fontSize: 11.5,
                                                  fontWeight: FontWeight.w700,
                                                  color: context.colors.primary,
                                                ),
                                              ),
                                            ),
                                          if (msg.isDeleted)
                                            Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(
                                                  CupertinoIcons
                                                      .nosign,
                                                  size: 13.5,
                                                  color: context
                                                      .glass.textTertiary,
                                                ),
                                                const SizedBox(width: 5),
                                                Text(
                                                  'This message was deleted',
                                                  style: context
                                                      .textStyles.bodyMedium
                                                      ?.copyWith(
                                                    fontStyle: FontStyle.italic,
                                                    color: context
                                                        .glass.textTertiary,
                                                    height: 1.36,
                                                  ),
                                                ),
                                              ],
                                            )
                                          else
                                            Text(
                                              msg.text,
                                              style: context
                                                  .textStyles.bodyMedium
                                                  ?.copyWith(
                                                color: isMine
                                                    ? Colors.white
                                                    : context.colors.onSurface,
                                                height: 1.36,
                                              ),
                                            ),
                                          const SizedBox(height: 3),
                                          Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                msg.isFailed
                                                    ? 'Tap to retry'
                                                    : DateFormat('h:mm a')
                                                        .format(msg.createdAt),
                                                style: TextStyle(
                                                  fontSize: 10.2,
                                                  color: (isMine &&
                                                          !msg.isDeleted)
                                                      ? Colors.white.withValues(
                                                          alpha: 0.78,
                                                        )
                                                      : context
                                                          .glass.textTertiary,
                                                ),
                                              ),
                                              if (isMine && !msg.isDeleted) ...[
                                                const SizedBox(width: 4),
                                                Icon(
                                                  msg.isFailed
                                                      ? Icons.error_outline
                                                      : msg.isPending
                                                          ? Icons
                                                              .schedule_rounded
                                                          : Icons
                                                              .done_all_rounded,
                                                  size: 13,
                                                  color: Colors.white.withValues(
                                                    alpha: 0.88,
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            );
                          },
                        );
                      },
                    ),
                    if (_showJumpToLatest)
                      Positioned(
                        right: 16,
                        bottom: 10,
                        child: FloatingActionButton.small(
                          heroTag: 'chat_jump_latest',
                          onPressed: _scrollToBottom,
                          backgroundColor: context.glass.cardSurface,
                          foregroundColor: context.colors.primary,
                          child: const Icon(CupertinoIcons.chevron_down),
                        ),
                      ),
                  ],
                ),
              ),
              // Keyboard-safe WhatsApp-style composer (Admin-only in AARTAV Community)
              if (widget.isGroup && !_canPostInCommunity)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
                  child: GlassSurface(
                    key: const ValueKey('community_readonly_banner'),
                    borderRadius: 20,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              _checkingAdmin
                                  ? CupertinoIcons.clock
                                  : CupertinoIcons.lock_fill,
                              size: 16,
                              color: context.glass.textSecondary,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                _checkingAdmin
                                    ? 'अनुमति की जाँच हो रही है...'
                                    : AdminAccessService
                                        .communityRestrictedMessageHi,
                                style: context.textStyles.bodySmall?.copyWith(
                                  color: context.colors.onSurface,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                            if (!_checkingAdmin &&
                                (_adminStatus?.hasError ?? false))
                              TextButton(
                                onPressed: () => unawaited(
                                  _resolveCommunityPostingAccess(
                                    forceRefresh: true,
                                  ),
                                ),
                                child: const Text('Retry'),
                              ),
                          ],
                        ),
                        if (!_checkingAdmin &&
                            _adminStatus?.diagnosticMessage != null) ...[
                          const SizedBox(height: 4),
                          Padding(
                            padding: const EdgeInsets.only(left: 26),
                            child: Text(
                              _adminStatus!.diagnosticMessage!,
                              style: context.textStyles.labelSmall,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
                  child: GlassSurface(
                    borderRadius: 26,
                    padding: const EdgeInsets.fromLTRB(4, 4, 6, 4),
                    child: Row(
                      children: [
                        IconButton(
                          tooltip: 'Emoji',
                          onPressed: _showEmojiSheet,
                          icon: Icon(
                            CupertinoIcons.smiley,
                            size: 20,
                            color: context.glass.textSecondary,
                          ),
                        ),
                        Expanded(
                          child: TextField(
                            controller: _messageController,
                            minLines: 1,
                            maxLines: 4,
                            textCapitalization: TextCapitalization.sentences,
                            textInputAction: TextInputAction.send,
                            onSubmitted: (_) => _send(),
                            decoration: const InputDecoration(
                              hintText: 'Message...',
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              fillColor: Colors.transparent,
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 10,
                              ),
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Share study note',
                          onPressed: _showShareNoteSheet,
                          icon: Icon(
                            CupertinoIcons.paperclip,
                            size: 19,
                            color: context.glass.textSecondary,
                          ),
                        ),
                        IconButton.filled(
                          onPressed: _send,
                          style: IconButton.styleFrom(
                            backgroundColor: context.colors.primary,
                            foregroundColor: Colors.white,
                          ),
                          icon: const Icon(CupertinoIcons.arrow_up, size: 18),
                        ),
                      ],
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
}
