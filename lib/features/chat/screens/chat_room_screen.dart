import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/glass_surface.dart';
import '../../../models/chat_models.dart';
import '../../../models/user_profile.dart';
import '../../../services/firestore_service.dart';

/// Unified WhatsApp-style chat room screen supporting both 1-to-1 Personal
/// Chat and the shared AARTAV Community Group Chat.
class ChatRoomScreen extends StatefulWidget {
  const ChatRoomScreen.direct({
    super.key,
    required this.me,
    required this.chatId,
    required this.peerUid,
    required this.peerName,
    this.peerGrade = '',
  }) : isGroup = false;

  const ChatRoomScreen.group({
    super.key,
    required this.me,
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

  @override
  State<ChatRoomScreen> createState() => _ChatRoomScreenState();
}

class _ChatRoomScreenState extends State<ChatRoomScreen> {
  final _messageController = TextEditingController();
  final _scrollController = ScrollController();
  bool _sending = false;

  @override
  void dispose() {
    _messageController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (!widget.me.hasValidPhone) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please add your phone number in Profile to send messages.'),
        ),
      );
      return;
    }
    final text = _messageController.text.trim();
    if (text.isEmpty || _sending) return;
    _messageController.clear();
    setState(() => _sending = true);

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
      _scrollToBottom();
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text('Message not sent: $e')),
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent + 120,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  Future<void> _confirmDelete(ChatMessage msg) async {
    if (!msg.isMine(widget.me.uid)) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dlgCtx) => AlertDialog(
        title: const Text('Delete message?'),
        content: const Text('Remove this message from the chat?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dlgCtx).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dlgCtx).pop(true),
            child: Text(
              'Delete',
              style: TextStyle(color: context.colors.error),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final firestore = context.read<FirestoreService>();
    if (widget.isGroup) {
      await firestore.deleteGroupMessage(messageId: msg.id);
    } else {
      await firestore.deleteDirectMessage(
        chatId: widget.chatId,
        messageId: msg.id,
      );
    }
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
    final firestore = context.read<FirestoreService>();
    final stream = widget.isGroup
        ? firestore.streamGroupMessages()
        : firestore.streamDirectMessages(widget.chatId);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AmbientBackdrop(
        child: SafeArea(
          child: Column(
            children: [
              // Liquid glass top chat header
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
                child: GlassSurface(
                  borderRadius: 22,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 8,
                  ),
                  child: Row(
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
              Expanded(
                child: StreamBuilder<List<ChatMessage>>(
                  stream: stream,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Center(
                        child: CircularProgressIndicator(strokeWidth: 2.2),
                      );
                    }
                    final messages = snapshot.data ?? const [];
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
                      controller: _scrollController,
                      physics: const BouncingScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                      itemCount: messages.length,
                      itemBuilder: (context, index) {
                        final msg = messages[index];
                        final isMine = msg.isMine(widget.me.uid);
                        final prev = index > 0 ? messages[index - 1] : null;
                        final showDatePill = prev == null ||
                            _dayLabel(prev.createdAt) !=
                                _dayLabel(msg.createdAt);
                        final showSender = widget.isGroup &&
                            !isMine &&
                            (prev == null || prev.senderId != msg.senderId);

                        return Column(
                          children: [
                            if (showDatePill)
                              Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 10),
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
                                    style: context.textStyles.labelSmall?.copyWith(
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
                                onLongPress:
                                    isMine ? () => _confirmDelete(msg) : null,
                                child: Container(
                                  constraints:
                                      const BoxConstraints(maxWidth: 310),
                                  margin: const EdgeInsets.only(bottom: 7),
                                  padding: const EdgeInsets.fromLTRB(
                                    13,
                                    9,
                                    11,
                                    7,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isMine
                                        ? context.colors.primary
                                        : context.glass.cardSurface,
                                    borderRadius: BorderRadius.only(
                                      topLeft: const Radius.circular(18),
                                      topRight: const Radius.circular(18),
                                      bottomLeft:
                                          Radius.circular(isMine ? 18 : 5),
                                      bottomRight:
                                          Radius.circular(isMine ? 5 : 18),
                                    ),
                                    border: isMine
                                        ? null
                                        : Border.all(
                                            color: context.glass.cardBorder,
                                          ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: context.glass.cardShadow,
                                        blurRadius: 8,
                                        offset: const Offset(0, 3),
                                        spreadRadius: -2,
                                      ),
                                    ],
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      if (showSender)
                                        Padding(
                                          padding:
                                              const EdgeInsets.only(bottom: 3),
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
                                      Text(
                                        msg.text,
                                        style: context.textStyles.bodyMedium
                                            ?.copyWith(
                                          color: isMine
                                              ? Colors.white
                                              : context.colors.onSurface,
                                          height: 1.38,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            DateFormat('h:mm a')
                                                .format(msg.createdAt),
                                            style: TextStyle(
                                              fontSize: 10.5,
                                              color: isMine
                                                  ? Colors.white
                                                      .withValues(alpha: 0.78)
                                                  : context.glass.textTertiary,
                                            ),
                                          ),
                                          if (isMine) ...[
                                            const SizedBox(width: 4),
                                            Icon(
                                              Icons.done_all_rounded,
                                              size: 13,
                                              color: Colors.white
                                                  .withValues(alpha: 0.85),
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
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
                child: GlassSurface(
                  borderRadius: 26,
                  padding: const EdgeInsets.fromLTRB(14, 5, 6, 5),
                  child: Row(
                    children: [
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
                              horizontal: 6,
                              vertical: 10,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      IconButton.filled(
                        onPressed: _sending ? null : _send,
                        style: IconButton.styleFrom(
                          backgroundColor: context.colors.primary,
                          foregroundColor: Colors.white,
                        ),
                        icon: _sending
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(CupertinoIcons.arrow_up, size: 18),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
