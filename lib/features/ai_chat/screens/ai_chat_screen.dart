import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/constants/app_subjects.dart';
import '../../../core/l10n/locale_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/app_notifier.dart';
import '../../../core/widgets/glass_surface.dart';
import '../../../core/widgets/math_renderer.dart';
import '../../../core/widgets/ntps_logo.dart';
import '../../../core/widgets/primary_button.dart';
import '../../../models/ai_quota.dart';
import '../../../models/study_models.dart';
import '../../../models/user_profile.dart';
import '../../../services/ai_assistant_service.dart';
import '../../../services/auth_service.dart';
import '../../../services/firestore_service.dart';
import '../../../services/local_prefs_service.dart';
import '../../../services/offline_ai_engine.dart';
import '../../../services/send_sound_service.dart';

/// Maximum-strength AARTAV AI Chat screen:
/// - Memoized Firestore streams (zero listener churn)
/// - Real-time SSE streaming bubble isolated via ValueNotifier (no parent jump)
/// - Distinct soft futuristic AI send chime (rate-limited, non-overlapping)
/// - Deduplicated error/status notices via [AppNotifier]
/// - Follow-up chips, date dividers, jump-to-latest pill & keyboard-safe bar
class AiChatScreen extends StatefulWidget {
  const AiChatScreen({super.key, required this.profile});

  final UserProfile profile;

  @override
  State<AiChatScreen> createState() => _AiChatScreenState();
}

class _AiChatScreenState extends State<AiChatScreen> {
  final _inputController = TextEditingController();
  final _scrollController = ScrollController(keepScrollOffset: true);
  final _aiService = AiAssistantService();
  final _prefs = const LocalPrefsService();
  final ValueNotifier<String> _streamingTextNotifier = ValueNotifier<String>('');

  Stream<List<AiChatMessage>>? _messagesStream;
  Stream<AiQuotaStatus>? _quotaStream;
  StreamSubscription<Map<String, SubjectProgress>>? _progressSub;
  StreamSubscription<List<StudyNote>>? _notesSub;
  StreamSubscription<List<TestAttempt>>? _attemptsSub;
  StreamSubscription<AiStreamEvent>? _activeAiSub;

  Map<String, SubjectProgress> _progressCache = const {};
  List<StudyNote> _notesCache = const [];
  List<TestAttempt> _attemptsCache = const [];
  List<AiChatMessage> _latestHistory = const [];

  String _selectedSubjectId = AppSubjects.all.first.id;
  bool _sending = false;
  bool _hasByokKey = false;
  bool _showJumpToLatest = false;
  bool _quotaExhaustedBanner = false;
  bool _scrollQueued = false;
  DateTime? _lastStreamScrollAt;
  String _selectedModel = AppConstants.defaultGeminiModel;
  String _streamingSource = 'gemini';
  String? _lastReplySource;
  List<String> _followUps = const [];

  static const _starterPrompts = [
    'Hi AARTAV',
    'My progress',
    'quad 1 -5 6',
    '36 km/h to m/s',
    'Newton laws',
    'Study plan',
  ];

  static const _availableModels = [
    ('gemini-4-hydrogen', 'Gemini 4 Hydrogen (Recommended)'),
    ('gemini-3.5-flash-lite', 'Gemini 3.5 Flash-Lite (Fastest)'),
  ];

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_handleScroll);
    _initStreams();
    _loadAiStatus();
  }

  void _initStreams() {
    final firestore = context.read<FirestoreService>();
    final uid = widget.profile.uid;
    _messagesStream = firestore.streamAiMessages(uid);
    _quotaStream = firestore.streamAiQuota(uid);
    _progressSub = firestore.streamSubjectProgress(uid).listen(
          (m) => _progressCache = m,
          onError: (_) {},
        );
    _notesSub = firestore.streamNotes(uid).listen(
          (n) => _notesCache = n,
          onError: (_) {},
        );
    _attemptsSub = firestore.streamTestAttempts(uid).listen(
          (a) => _attemptsCache = a,
          onError: (_) {},
        );
  }

  void _handleScroll() {
    if (!_scrollController.hasClients) return;
    final distFromBottom =
        _scrollController.position.maxScrollExtent - _scrollController.offset;
    final shouldShow = distFromBottom > 180;
    if (shouldShow != _showJumpToLatest && mounted) {
      setState(() => _showJumpToLatest = shouldShow);
    }
  }

  Future<void> _loadAiStatus() async {
    final hasByok = await _prefs.hasUserByokKey();
    final model = await _prefs.getGeminiModel();
    if (!mounted) return;
    setState(() {
      _hasByokKey = hasByok;
      _selectedModel = model;
      if (hasByok) _quotaExhaustedBanner = false;
    });
  }

  @override
  void dispose() {
    _activeAiSub?.cancel();
    _progressSub?.cancel();
    _notesSub?.cancel();
    _attemptsSub?.cancel();
    _scrollController.removeListener(_handleScroll);
    _scrollController.dispose();
    _streamingTextNotifier.dispose();
    _inputController.dispose();
    _aiService.dispose();
    super.dispose();
  }

  void _scrollToBottom({bool animated = true, bool throttled = false}) {
    if (throttled) {
      final now = DateTime.now();
      if (_lastStreamScrollAt != null &&
          now.difference(_lastStreamScrollAt!).inMilliseconds < 120) {
        return;
      }
      _lastStreamScrollAt = now;
    }
    if (_scrollQueued) return;
    _scrollQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollQueued = false;
      if (!mounted || !_scrollController.hasClients) return;
      final maxExtent = _scrollController.position.maxScrollExtent;
      if ((maxExtent - _scrollController.offset).abs() < 2) return;
      if (animated) {
        _scrollController.animateTo(
          maxExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        );
      } else {
        _scrollController.jumpTo(maxExtent);
      }
    });
  }

  Future<void> _sendMessage([String? preset]) async {
    final text = (preset ?? _inputController.text).trim();
    if (text.isEmpty || _sending) return;

    // Distinct soft futuristic AI pulse chime (offline, rate-limited)
    unawaited(SendSoundService.instance.playAiSend());

    _inputController.clear();
    _streamingTextNotifier.value = '';
    setState(() {
      _sending = true;
      _streamingSource = _hasByokKey ? 'byok' : 'gemini';
      _followUps = const [];
    });
    _scrollToBottom();

    final firestore = context.read<FirestoreService>();
    final authService = context.read<AuthService>();
    final subject = AppSubjects.byId(_selectedSubjectId);
    final uid = widget.profile.uid;

    try {
      // Save user prompt asynchronously without blocking local AI response!
      unawaited(
        firestore.addAiMessage(
          uid: uid,
          role: 'user',
          content: text,
          subjectId: _selectedSubjectId,
        ),
      );

      final studentContext = AssistantStudentContext(
        profile: widget.profile,
        progressMap: _progressCache,
        notes: _notesCache,
        attempts: _attemptsCache,
        selectedSubjectName: subject.name,
        recentHistory: _latestHistory,
      );

      final idToken = await authService.getIdToken();
      final completer = Completer<AiStreamEvent?>();
      AiStreamEvent? lastEvent;

      await _activeAiSub?.cancel();
      _activeAiSub = _aiService
          .streamPrompt(
            prompt: text,
            studentContext: studentContext,
            firestore: firestore,
            idToken: idToken,
          )
          .listen(
            (event) {
              lastEvent = event;
              if (!mounted) return;
              if (!event.isDone) {
                _streamingSource = event.source;
                _streamingTextNotifier.value = event.accumulatedText;
                if (!_showJumpToLatest) {
                  _scrollToBottom(animated: false, throttled: true);
                }
              }
            },
            onError: (Object err) {
              if (!completer.isCompleted) completer.completeError(err);
            },
            onDone: () {
              if (!completer.isCompleted) completer.complete(lastEvent);
            },
          );

      final finalEvent = await completer.future;
      if (finalEvent != null && finalEvent.accumulatedText.trim().isNotEmpty) {
        await firestore.addAiMessage(
          uid: uid,
          role: 'assistant',
          content: finalEvent.accumulatedText.trim(),
          subjectId: _selectedSubjectId,
        );
        if (mounted) {
          setState(() {
            _lastReplySource = finalEvent.source;
            _followUps = finalEvent.suggestedFollowUps;
            _quotaExhaustedBanner = finalEvent.quotaExhausted;
          });
        }
      }
      _scrollToBottom();
    } catch (e) {
      if (mounted) {
        AppNotifier.showOnce(
          context,
          key: 'ai_send_failed',
          isError: true,
          message: AppNotifier.sanitizeErrorMessage(
            e,
            fallback: 'Could not get a response right now. Please try again.',
          ),
        );
      }
    } finally {
      _streamingTextNotifier.value = '';
      if (mounted) {
        setState(() => _sending = false);
      }
    }
  }

  /// Opens BYOK settings sheet. Strictly reads ONLY the user's saved key
  /// (`getUserByokApiKey`), NEVER displaying the shared app env key!
  Future<void> _openGeminiSettings() async {
    final existingByok = await _prefs.getUserByokApiKey();
    final keyController = TextEditingController(text: existingByok);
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
                      sheetCtx.t('ai.settingsTitle', 'AARTAV AI Settings'),
                      style: sheetCtx.textStyles.headlineMedium,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Local offline AI is always free and unlimited. '
                      '${_aiService.hasSharedAppAi ? "Shared Gemini AI allows ${AppConstants.dailySharedAiLimit} live queries per student per day (resets UTC midnight)." : "No shared server key is configured in this build."} '
                      'Add your own Gemini API key below (stored only on your device) to bypass the daily limit.',
                      style: sheetCtx.textStyles.bodySmall,
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: keyController,
                      obscureText: obscure,
                      decoration: InputDecoration(
                        labelText: 'Your Gemini API Key (BYOK — Optional)',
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
                      label: sheetCtx.t('ai.saveSettings', 'Save Settings'),
                      onPressed: () async {
                        final messenger = ScaffoldMessenger.of(context);
                        await _prefs.saveGeminiApiKey(keyController.text);
                        await _prefs.saveGeminiModel(model);
                        await _loadAiStatus();
                        if (sheetCtx.mounted) {
                          Navigator.of(sheetCtx).pop();
                        }
                        AppNotifier.showMessengerOnce(
                          messenger,
                          key: 'ai_settings_saved',
                          message: keyController.text.trim().isEmpty
                              ? (_aiService.hasSharedAppAi
                                  ? 'Switched to shared daily mode.'
                                  : 'Offline mode active.')
                              : 'Personal Gemini API key saved on this device.',
                        );
                      },
                    ),
                    if (existingByok.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      TextButton(
                        onPressed: () async {
                          await _prefs.saveGeminiApiKey('');
                          await _loadAiStatus();
                          if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                        },
                        child: Text(
                          'Remove Personal API Key',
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
      if (mounted) {
        setState(() {
          _followUps = const [];
          _lastReplySource = null;
        });
      }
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

  String _sourceLabel(String src) {
    return switch (src) {
      'byok' => 'BYOK Gemini',
      'gemini' => 'Gemini Live',
      'endpoint' => 'AARTAV Cloud',
      'cache' => 'Instant Cache',
      'quota' => 'Daily Limit',
      _ => 'Offline AI',
    };
  }

  @override
  Widget build(BuildContext context) {
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    final bottomPadding = keyboardInset > 0
        ? keyboardInset + 8.0
        : MediaQuery.paddingOf(context).bottom +
            AppConstants.bottomNavHeight +
            20;
    final sharedConfigured = _aiService.hasSharedAppAi;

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
              // Fixed-height sticky Liquid Glass top bar (never shifts on send)
              SizedBox(
                height: 58,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 12, 6),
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
                          const SizedBox(height: 2),
                          StreamBuilder<AiQuotaStatus>(
                            stream: _quotaStream,
                            initialData: AiQuotaStatus.initial(),
                            builder: (context, qSnap) {
                              final quota =
                                  qSnap.data ?? AiQuotaStatus.initial();
                              final String label;
                              final Color dotColor;
                              if (_hasByokKey) {
                                label = 'BYOK · Unlimited Gemini';
                                dotColor = const Color(0xFFA855F7);
                              } else if (sharedConfigured) {
                                label = quota.isExhausted
                                    ? '0/${quota.limit} left · Resets in ${AiQuotaStatus.formatResetCountdown()}'
                                    : '${quota.remaining}/${quota.limit} Gemini left today';
                                dotColor = quota.isExhausted
                                    ? context.colors.error
                                    : const Color(0xFF0EA5E9);
                              } else {
                                label = 'Offline AI Unlimited';
                                dotColor = const Color(0xFF14B8A6);
                              }
                              return Row(
                                children: [
                                  Container(
                                    width: 7,
                                    height: 7,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: dotColor,
                                    ),
                                  ),
                                  const SizedBox(width: 5),
                                  Flexible(
                                    child: Text(
                                      label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: context.textStyles.labelSmall
                                          ?.copyWith(
                                        color: context.glass.textSecondary,
                                      ),
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'AI & BYOK settings',
                      onPressed: _openGeminiSettings,
                      icon: Icon(
                        CupertinoIcons.slider_horizontal_3,
                        size: 19,
                        color: _hasByokKey || sharedConfigured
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
              ),
              // Subject pills
              SizedBox(
                height: 36,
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
              if (_quotaExhaustedBanner && !_hasByokKey)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: GlassSurface(
                    borderRadius: 16,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          CupertinoIcons.hourglass,
                          size: 18,
                          color: context.colors.error,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Daily shared limit reached. Offline AI is still unlimited!',
                            style: context.textStyles.labelSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: _openGeminiSettings,
                          child: const Text('Add Key'),
                        ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 8),
              // Message list + streaming bubble + jump-to-latest button
              Expanded(
                child: Stack(
                  children: [
                    StreamBuilder<List<AiChatMessage>>(
                      stream: _messagesStream,
                      builder: (context, snapshot) {
                        final messages = snapshot.data ?? const [];
                        _latestHistory = messages;

                        if (messages.isEmpty && !_sending) {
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
                                      _hasByokKey
                                          ? 'Instant local AI + your unlimited Gemini ($_selectedModel) streaming.'
                                          : sharedConfigured
                                              ? 'Unlimited offline AI + ${AppConstants.dailySharedAiLimit} free shared Gemini answers/day. Add your own key anytime in Settings.'
                                              : '60+ bilingual study topics, math, units & personal data work offline instantly. Connect Gemini API in Settings for live answers.',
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
                                          backgroundColor:
                                              context.glass.cardMuted,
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
                                            borderRadius:
                                                BorderRadius.circular(14),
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

                        final totalItems = messages.length +
                            (_sending ? 1 : 0) +
                            (!_sending && _followUps.isNotEmpty ? 1 : 0);

                        return ListView.builder(
                          key: const PageStorageKey('ai_chat_scroll'),
                          controller: _scrollController,
                          physics: const ClampingScrollPhysics(),
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
                          itemCount: totalItems,
                          itemBuilder: (context, index) {
                            // Streaming / typing indicator bubble (isolated rebuild!)
                            if (_sending && index == messages.length) {
                              return Align(
                                alignment: Alignment.centerLeft,
                                child: Container(
                                  constraints:
                                      const BoxConstraints(maxWidth: 460),
                                  margin: const EdgeInsets.only(bottom: 10),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 11,
                                  ),
                                  decoration: BoxDecoration(
                                    color: context.glass.cardSurface,
                                    borderRadius: const BorderRadius.only(
                                      topLeft: Radius.circular(18),
                                      topRight: Radius.circular(18),
                                      bottomLeft: Radius.circular(5),
                                      bottomRight: Radius.circular(18),
                                    ),
                                    border: Border.all(
                                      color: context.glass.cardBorder,
                                    ),
                                  ),
                                  child: ValueListenableBuilder<String>(
                                    valueListenable: _streamingTextNotifier,
                                    builder: (context, streamedText, _) {
                                      if (streamedText.isEmpty) {
                                        return Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const SizedBox(
                                              width: 14,
                                              height: 14,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                              ),
                                            ),
                                            const SizedBox(width: 10),
                                            Text(
                                              'Thinking (${_sourceLabel(_streamingSource)})...',
                                              style:
                                                  context.textStyles.bodySmall,
                                            ),
                                          ],
                                        );
                                      }
                                      return _FormattedMessageText(
                                        text: '$streamedText ▌',
                                        color: context.colors.onSurface,
                                      );
                                    },
                                  ),
                                ),
                              );
                            }

                            // Follow-up chips after latest assistant reply
                            if (!_sending &&
                                _followUps.isNotEmpty &&
                                index == messages.length) {
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  children: _followUps
                                      .map(
                                        (chip) => ActionChip(
                                          label: Text(chip),
                                          onPressed: () => _sendMessage(chip),
                                          visualDensity: VisualDensity.compact,
                                          backgroundColor:
                                              context.glass.accentSoft,
                                          side: BorderSide.none,
                                          labelStyle: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: context.colors.primary,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius:
                                                BorderRadius.circular(12),
                                          ),
                                        ),
                                      )
                                      .toList(),
                                ),
                              );
                            }

                            final msg = messages[index];
                            final isUser = msg.isUser;
                            final prev = index > 0 ? messages[index - 1] : null;
                            final showDatePill = prev == null ||
                                _dayLabel(prev.createdAt) !=
                                    _dayLabel(msg.createdAt);
                            final isLatestAssistant = !isUser &&
                                index == messages.length - 1 &&
                                _lastReplySource != null;

                            return Column(
                              children: [
                                if (showDatePill)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 8,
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
                                  alignment: isUser
                                      ? Alignment.centerRight
                                      : Alignment.centerLeft,
                                  child: Container(
                                    constraints:
                                        const BoxConstraints(maxWidth: 460),
                                    margin: const EdgeInsets.only(bottom: 8),
                                    padding: const EdgeInsets.fromLTRB(
                                      14,
                                      10,
                                      12,
                                      8,
                                    ),
                                    decoration: BoxDecoration(
                                      color: isUser
                                          ? context.colors.primary
                                          : context.glass.cardSurface,
                                      borderRadius: BorderRadius.only(
                                        topLeft: const Radius.circular(18),
                                        topRight: const Radius.circular(18),
                                        bottomLeft:
                                            Radius.circular(isUser ? 18 : 5),
                                        bottomRight:
                                            Radius.circular(isUser ? 5 : 18),
                                      ),
                                      border: isUser
                                          ? null
                                          : Border.all(
                                              color: context.glass.cardBorder,
                                            ),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        _FormattedMessageText(
                                          text: msg.content,
                                          color: isUser
                                              ? Colors.white
                                              : context.colors.onSurface,
                                        ),
                                        const SizedBox(height: 4),
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            if (isLatestAssistant) ...[
                                              Text(
                                                _sourceLabel(_lastReplySource!),
                                                style: TextStyle(
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w700,
                                                  color: context.colors.primary,
                                                ),
                                              ),
                                              const SizedBox(width: 6),
                                            ],
                                            Text(
                                              DateFormat('h:mm a')
                                                  .format(msg.createdAt),
                                              style: TextStyle(
                                                fontSize: 10,
                                                color: isUser
                                                    ? Colors.white
                                                        .withValues(alpha: 0.78)
                                                    : context
                                                        .glass.textTertiary,
                                              ),
                                            ),
                                            if (isUser) ...[
                                              const SizedBox(width: 3),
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
                          heroTag: 'ai_jump_latest',
                          onPressed: _scrollToBottom,
                          backgroundColor: context.glass.cardSurface,
                          foregroundColor: context.colors.primary,
                          child: const Icon(CupertinoIcons.chevron_down),
                        ),
                      ),
                  ],
                ),
              ),
              // Keyboard-safe WhatsApp-style composer
              Padding(
                padding: EdgeInsets.fromLTRB(14, 4, 14, bottomPadding),
                child: GlassSurface(
                  borderRadius: 26,
                  padding: const EdgeInsets.fromLTRB(12, 4, 6, 4),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: 'Quick prompts',
                        onPressed: () => _showQuickPromptSheet(context),
                        icon: Icon(
                          CupertinoIcons.sparkles,
                          size: 19,
                          color: context.glass.textSecondary,
                        ),
                      ),
                      Expanded(
                        child: TextField(
                          controller: _inputController,
                          minLines: 1,
                          maxLines: 4,
                          textInputAction: TextInputAction.send,
                          onSubmitted: (_) => _sendMessage(),
                          decoration: const InputDecoration(
                            hintText: 'Ask in English, हिंदी or math...',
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
                      const SizedBox(width: 4),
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

  void _showQuickPromptSheet(BuildContext context) {
    const prompts = [
      ('📊 My progress', 'My progress'),
      ('🧮 Quadratic solver', 'quad 1 -5 6'),
      ('📐 Unit convert', '36 km/h to m/s'),
      ('🇮🇳 न्यूटन के नियम', 'न्यूटन के नियम बताओ'),
      ('🚀 ISRO missions', 'Tell me about ISRO'),
      ('⏱️ Study plan', 'Study plan'),
    ];
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetCtx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 26),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Quick Offline Prompts', style: sheetCtx.textStyles.titleLarge),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: prompts
                  .map(
                    (p) => ActionChip(
                      label: Text(p.$1),
                      onPressed: () {
                        Navigator.of(sheetCtx).pop();
                        _sendMessage(p.$2);
                      },
                    ),
                  )
                  .toList(),
            ),
          ],
        ),
      ),
    );
  }
}

/// Lightweight inline renderer supporting **bold** and LTR `math/code` spans.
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
        final rawMath = match.group(2)!;
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: MathFormulaView(
              formula: rawMath,
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: color,
              scrollable: false,
            ),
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
          height: 1.45,
        ),
        children: spans,
      ),
    );
  }
}
