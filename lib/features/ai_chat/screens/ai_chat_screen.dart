import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/constants/app_subjects.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/glass_surface.dart';
import '../../../core/widgets/ntps_logo.dart';
import '../../../core/widgets/primary_button.dart';
import '../../../models/study_models.dart';
import '../../../models/user_profile.dart';
import '../../../services/ai_assistant_service.dart';
import '../../../services/auth_service.dart';
import '../../../services/firestore_service.dart';
import '../../../services/local_prefs_service.dart';
import '../../../services/offline_ai_engine.dart';

/// AARTAV AI hybrid assistant: instant lightweight offline personal engine
/// (greetings, profile/progress/notes/scores, math, study plans) with optional
/// live Gemini API fallback configured safely on-device or via `--dart-define`.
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
  final _prefs = const LocalPrefsService();

  String _selectedSubjectId = AppSubjects.all.first.id;
  bool _sending = false;
  bool _hasGeminiKey = false;
  String _selectedModel = AppConstants.defaultGeminiModel;

  static const _starterPrompts = [
    'Hi AARTAV',
    'My progress',
    'My notes',
    '25 * 14',
    'Study plan',
  ];

  static const _availableModels = [
    ('gemini-4-hydrogen', 'Gemini 4 Hydrogen (Recommended)'),
    ('gemini-3.5-flash-lite', 'Gemini 3.5 Flash-Lite (Fastest)'),
  ];

  @override
  void initState() {
    super.initState();
    _loadAiStatus();
  }

  Future<void> _loadAiStatus() async {
    final hasKey = await _aiService.hasGeminiKey();
    final model = await _prefs.getGeminiModel();
    if (!mounted) return;
    setState(() {
      _hasGeminiKey = hasKey;
      _selectedModel = model;
    });
  }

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
    final uid = widget.profile.uid;

    try {
      await firestore.addAiMessage(
        uid: uid,
        role: 'user',
        content: text,
        subjectId: _selectedSubjectId,
      );

      // Snapshot live student data for offline personal access intents
      final progressMap = await firestore.streamSubjectProgress(uid).first;
      final notes = await firestore.streamNotes(uid).first;
      final attempts = await firestore.streamTestAttempts(uid).first;

      final studentContext = AssistantStudentContext(
        profile: widget.profile,
        progressMap: progressMap,
        notes: notes,
        attempts: attempts,
        selectedSubjectName: subject.name,
      );

      final idToken = await authService.getIdToken();
      final reply = await _aiService.sendPrompt(
        prompt: text,
        studentContext: studentContext,
        idToken: idToken,
      );

      await firestore.addAiMessage(
        uid: uid,
        role: 'assistant',
        content: reply.text,
        subjectId: _selectedSubjectId,
      );

      if (_scrollController.hasClients) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_scrollController.hasClients) {
            _scrollController.animateTo(
              _scrollController.position.maxScrollExtent + 160,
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

  Future<void> _openGeminiSettings() async {
    final existingKey = await _prefs.getGeminiApiKey();
    final keyController = TextEditingController(text: existingKey);
    var model = _selectedModel;
    var obscure = true;

    if (!mounted) {
      keyController.dispose();
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (sheetCtx, setSheetState) {
            return Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                6,
                20,
                MediaQuery.viewInsetsOf(sheetCtx).bottom + 24,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'AARTAV AI Settings',
                      style: sheetCtx.textStyles.headlineMedium,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'AARTAV AI runs offline by default for greetings, personal progress, notes, scores, math, and study plans. '
                      'Optionally add your own Gemini API key below (stored only on this device) for deep/external questions.',
                      style: sheetCtx.textStyles.bodySmall,
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: keyController,
                      obscureText: obscure,
                      decoration: InputDecoration(
                        labelText: 'Gemini API Key (Optional)',
                        hintText: 'AIza...',
                        prefixIcon: const Icon(CupertinoIcons.lock, size: 18),
                        suffixIcon: IconButton(
                          icon: Icon(
                            obscure
                                ? CupertinoIcons.eye
                                : CupertinoIcons.eye_slash,
                            size: 18,
                          ),
                          onPressed: () =>
                              setSheetState(() => obscure = !obscure),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: _availableModels.any((m) => m.$1 == model)
                          ? model
                          : AppConstants.defaultGeminiModel,
                      decoration: const InputDecoration(
                        labelText: 'Gemini Model',
                        prefixIcon: Icon(CupertinoIcons.sparkles, size: 18),
                      ),
                      items: _availableModels
                          .map(
                            (m) => DropdownMenuItem(
                              value: m.$1,
                              child: Text(m.$2),
                            ),
                          )
                          .toList(),
                      onChanged: (val) {
                        if (val != null) setSheetState(() => model = val);
                      },
                    ),
                    const SizedBox(height: 18),
                    PrimaryButton(
                      label: 'Save Settings',
                      onPressed: () async {
                        final messenger = ScaffoldMessenger.of(context);
                        await _prefs.saveGeminiApiKey(keyController.text);
                        await _prefs.saveGeminiModel(model);
                        await _loadAiStatus();
                        if (sheetCtx.mounted) {
                          Navigator.of(sheetCtx).pop();
                        }
                        messenger.showSnackBar(
                          SnackBar(
                            content: Text(
                              keyController.text.trim().isEmpty
                                  ? 'Offline-only mode active.'
                                  : 'Gemini API saved locally on device.',
                            ),
                          ),
                        );
                      },
                    ),
                    if (existingKey.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      TextButton(
                        onPressed: () async {
                          await _prefs.saveGeminiApiKey('');
                          await _loadAiStatus();
                          if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                        },
                        child: Text(
                          'Remove Saved API Key',
                          style: TextStyle(color: sheetCtx.colors.error),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    keyController.dispose();
  }

  Future<void> _clearHistory() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dlgCtx) => AlertDialog(
        title: const Text('Clear chat history?'),
        content: const Text(
          'This removes all saved AARTAV AI messages from your chat history.',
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
    final onlineEnabled = _hasGeminiKey || _aiService.isEndpointConfigured;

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
                padding: const EdgeInsets.fromLTRB(20, 14, 12, 10),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(11),
                      child: Image.asset(
                        'assets/images/mebai_logo.png',
                        width: 36,
                        height: 36,
                      ),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              const AartavWordmark(
                                fontSize: 17,
                                showUnderline: false,
                              ),
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(6),
                                  gradient: const LinearGradient(
                                    colors: [
                                      Color(0xFF0EA5E9),
                                      Color(0xFF9333EA),
                                    ],
                                  ),
                                ),
                                child: const Text(
                                  'AI',
                                  style: TextStyle(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                    letterSpacing: 0.4,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 1),
                          Row(
                            children: [
                              Container(
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: onlineEnabled
                                      ? const Color(0xFFA855F7)
                                      : const Color(0xFF14B8A6),
                                ),
                              ),
                              const SizedBox(width: 5),
                              Flexible(
                                child: Text(
                                  onlineEnabled
                                      ? 'Offline + Gemini Ready'
                                      : 'Lightweight Offline Mode',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: context.textStyles.labelSmall?.copyWith(
                                    color: context.glass.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Gemini API settings',
                      onPressed: _openGeminiSettings,
                      icon: Icon(
                        CupertinoIcons.slider_horizontal_3,
                        size: 19,
                        color: onlineEnabled
                            ? context.colors.primary
                            : context.glass.textSecondary,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Clear history',
                      onPressed: _clearHistory,
                      icon: Icon(
                        CupertinoIcons.trash,
                        size: 18,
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
                                    gradient: const LinearGradient(
                                      colors: [
                                        Color(0xFF38BDF8),
                                        Color(0xFF2DD4BF),
                                        Color(0xFFA855F7),
                                      ],
                                    ),
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  child: const Icon(
                                    CupertinoIcons.sparkles,
                                    color: Colors.white,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  'Hi ${widget.profile.firstName}, ask AARTAV anything',
                                  style: context.textStyles.titleLarge,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  onlineEnabled
                                      ? 'Instant offline personal assistant + Gemini ($_selectedModel) for deep answers.'
                                      : 'Works offline instantly for greetings, progress, notes, scores, math & study tips. Tap the settings icon anytime to connect Gemini API.',
                                  style: context.textStyles.bodySmall,
                                ),
                                const SizedBox(height: 14),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: _starterPrompts.map((prompt) {
                                    return ActionChip(
                                      label: Text(prompt),
                                      onPressed: () => _sendMessage(prompt),
                                      backgroundColor: context.glass.cardMuted,
                                      side: BorderSide(
                                        color: context.glass.cardBorder,
                                      ),
                                      labelStyle: context
                                          .textStyles.bodySmall
                                          ?.copyWith(
                                        color: context.colors.onSurface,
                                        fontWeight: FontWeight.w600,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                    );
                                  }).toList(),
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
                            child: _FormattedMessageText(
                              text: msg.content,
                              color: isUser
                                  ? Colors.white
                                  : context.colors.onSurface,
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
                            hintText: 'Say hi, ask progress, or math...',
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

/// Lightweight inline renderer supporting **bold** and `code` spans cleanly.
class _FormattedMessageText extends StatelessWidget {
  const _FormattedMessageText({
    required this.text,
    required this.color,
  });

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final spans = <InlineSpan>[];
    final pattern = RegExp(r'\*\*(.+?)\*\*|`([^`]+)`');
    var lastEnd = 0;

    for (final match in pattern.allMatches(text)) {
      if (match.start > lastEnd) {
        spans.add(TextSpan(text: text.substring(lastEnd, match.start)));
      }
      if (match.group(1) != null) {
        spans.add(
          TextSpan(
            text: match.group(1),
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        );
      } else if (match.group(2) != null) {
        spans.add(
          TextSpan(
            text: match.group(2),
            style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
          ),
        );
      }
      lastEnd = match.end;
    }
    if (lastEnd < text.length) {
      spans.add(TextSpan(text: text.substring(lastEnd)));
    }

    return SelectableText.rich(
      TextSpan(
        style: context.textStyles.bodyMedium?.copyWith(
          color: color,
          height: 1.42,
        ),
        children: spans,
      ),
    );
  }
}
