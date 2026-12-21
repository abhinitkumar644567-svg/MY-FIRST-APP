import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/constants/app_subjects.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/glass_surface.dart';
import '../../../models/study_models.dart';
import '../../../models/user_profile.dart';
import '../../../services/ai_assistant_service.dart';
import '../../../services/auth_service.dart';
import '../../../services/firestore_service.dart';

/// AI Study Assistant tab with Firestore chat history and optional authenticated
/// HTTPS AI backend endpoint configured via `--dart-define=NTPS_AI_ENDPOINT=...`.
class AiChatScreen extends StatefulWidget {
  const AiChatScreen({super.key, required this.profile});

  final UserProfile profile;

  @override
  State<AiChatScreen> createState() => _AiChatScreenState();
}

class _AiChatScreenState extends State<AiChatScreen> {
  final _inputController = TextEditingController();
  final _scrollController = ScrollController();
  final _aiService = const AiAssistantService();

  String _selectedSubjectId = AppSubjects.all.first.id;
  bool _sending = false;

  static const _starterPrompts = [
    'Summarize Newton\'s three laws with exam examples',
    'Create a 5-point revision checklist for Organic Chemistry',
    'Explain integration by parts step by step',
  ];

  @override
  void dispose() {
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _sendMessage([String? preset]) async {
    final text = (preset ?? _inputController.text).trim();
    if (text.isEmpty || _sending) return;

    _inputController.clear();
    setState(() => _sending = true);

    final firestore = context.read<FirestoreService>();
    final authService = context.read<AuthService>();
    final subject = AppSubjects.byId(_selectedSubjectId);

    try {
      await firestore.addAiMessage(
        uid: widget.profile.uid,
        role: 'user',
        content: text,
        subjectId: _selectedSubjectId,
      );

      final idToken = await authService.getIdToken();
      final reply = await _aiService.sendPrompt(
        prompt: text,
        subjectName: subject.name,
        idToken: idToken,
      );

      await firestore.addAiMessage(
        uid: widget.profile.uid,
        role: 'assistant',
        content: reply,
        subjectId: _selectedSubjectId,
      );

      if (_scrollController.hasClients) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_scrollController.hasClients) {
            _scrollController.animateTo(
              _scrollController.position.maxScrollExtent + 120,
              duration: const Duration(milliseconds: 280),
              curve: Curves.easeOutCubic,
            );
          }
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not send message: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _clearHistory() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dlgCtx) => AlertDialog(
        title: const Text('Clear chat history?'),
        content: const Text(
          'This removes all saved study assistant messages from your Firestore history.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dlgCtx).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dlgCtx).pop(true),
            child: Text(
              'Clear',
              style: TextStyle(color: context.colors.error),
            ),
          ),
        ],
      ),
    );
    if (confirm == true && mounted) {
      await context.read<FirestoreService>().clearAiMessages(widget.profile.uid);
    }
  }

  @override
  Widget build(BuildContext context) {
    final firestore = context.read<FirestoreService>();
    final bottomNavSpace =
        MediaQuery.paddingOf(context).bottom + AppConstants.bottomNavHeight + 24;

    return SafeArea(
      bottom: false,
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: AppConstants.maxContentWidth,
          ),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 16, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'AI Assistant',
                            style: context.textStyles.displayMedium,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _aiService.isEndpointConfigured
                                ? 'Connected to configured study endpoint'
                                : 'Saved to Firestore · Endpoint optional',
                            style: context.textStyles.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Clear history',
                      onPressed: _clearHistory,
                      icon: Icon(
                        CupertinoIcons.trash,
                        size: 19,
                        color: context.glass.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(
                height: 38,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  children: AppSubjects.all.map((s) {
                    final selected = s.id == _selectedSubjectId;
                    return Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(s.name),
                        selected: selected,
                        showCheckmark: false,
                        onSelected: (_) =>
                            setState(() => _selectedSubjectId = s.id),
                        selectedColor: context.colors.primary,
                        backgroundColor: context.glass.cardSurface,
                        labelStyle: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: selected
                              ? Colors.white
                              : context.colors.onSurface,
                        ),
                        side: BorderSide(
                          color: selected
                              ? context.colors.primary
                              : context.glass.cardBorder,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: StreamBuilder<List<AiChatMessage>>(
                  stream: firestore.streamAiMessages(widget.profile.uid),
                  builder: (context, snapshot) {
                    final messages = snapshot.data ?? const [];
                    if (messages.isEmpty) {
                      return ListView(
                        padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                        children: [
                          GlassSurface(
                            borderRadius: 24,
                            padding: const EdgeInsets.all(20),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 44,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    color: context.glass.accentSoft,
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  child: Icon(
                                    CupertinoIcons.sparkles,
                                    color: context.colors.primary,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  'Ask a study question',
                                  style: context.textStyles.titleLarge,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  _aiService.isEndpointConfigured
                                      ? 'Your messages are synced in Firestore and answered by your configured AI backend.'
                                      : 'Configure --dart-define=NTPS_AI_ENDPOINT=https://... to enable live AI replies. Your study prompts are always saved to Firestore.',
                                  style: context.textStyles.bodySmall,
                                ),
                                const SizedBox(height: 16),
                                ..._starterPrompts.map(
                                  (prompt) => Padding(
                                    padding: const EdgeInsets.only(bottom: 8),
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(14),
                                      onTap: () => _sendMessage(prompt),
                                      child: Container(
                                        width: double.infinity,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 14,
                                          vertical: 11,
                                        ),
                                        decoration: BoxDecoration(
                                          color: context.glass.cardMuted,
                                          borderRadius:
                                              BorderRadius.circular(14),
                                        ),
                                        child: Text(
                                          prompt,
                                          style: context.textStyles.bodySmall
                                              ?.copyWith(
                                            color: context.colors.onSurface,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      );
                    }

                    return ListView.builder(
                      controller: _scrollController,
                      physics: const BouncingScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                      itemCount: messages.length,
                      itemBuilder: (context, index) {
                        final msg = messages[index];
                        final isUser = msg.isUser;
                        return Align(
                          alignment: isUser
                              ? Alignment.centerRight
                              : Alignment.centerLeft,
                          child: Container(
                            constraints: const BoxConstraints(maxWidth: 460),
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 15,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              color: isUser
                                  ? context.colors.primary
                                  : context.glass.cardSurface,
                              borderRadius: BorderRadius.only(
                                topLeft: const Radius.circular(18),
                                topRight: const Radius.circular(18),
                                bottomLeft: Radius.circular(isUser ? 18 : 6),
                                bottomRight: Radius.circular(isUser ? 6 : 18),
                              ),
                              border: isUser
                                  ? null
                                  : Border.all(color: context.glass.cardBorder),
                            ),
                            child: Text(
                              msg.content,
                              style: context.textStyles.bodyMedium?.copyWith(
                                color: isUser
                                    ? Colors.white
                                    : context.colors.onSurface,
                                height: 1.42,
                              ),
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(16, 6, 16, bottomNavSpace),
                child: GlassSurface(
                  borderRadius: 24,
                  padding: const EdgeInsets.fromLTRB(14, 6, 8, 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _inputController,
                          minLines: 1,
                          maxLines: 3,
                          textInputAction: TextInputAction.send,
                          onSubmitted: (_) => _sendMessage(),
                          decoration: const InputDecoration(
                            hintText: 'Ask anything about your subject...',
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
                      const SizedBox(width: 8),
                      IconButton.filled(
                        onPressed: _sending ? null : () => _sendMessage(),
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
