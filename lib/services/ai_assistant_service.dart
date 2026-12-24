import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../core/constants/app_constants.dart';
import '../models/ai_quota.dart';
import 'firestore_service.dart';
import 'local_prefs_service.dart';
import 'offline_ai_engine.dart';

/// Incremental event emitted while streaming an AI answer to the chat UI.
class AiStreamEvent {
  const AiStreamEvent({
    required this.accumulatedText,
    required this.source,
    this.isDone = false,
    this.quotaExhausted = false,
    this.quotaUsed,
    this.quotaLimit,
    this.resetInLabel,
    this.suggestedFollowUps = const [],
  });

  final String accumulatedText;
  final String source; // 'offline' | 'cache' | 'gemini' | 'byok' | 'endpoint' | 'quota'
  final bool isDone;
  final bool quotaExhausted;
  final int? quotaUsed;
  final int? quotaLimit;
  final String? resetInLabel;
  final List<String> suggestedFollowUps;
}

class _CachedAiEntry {
  _CachedAiEntry({required this.text, required this.createdAt});

  final String text;
  final DateTime createdAt;

  bool get isExpired =>
      DateTime.now().difference(createdAt).inMinutes >= 30;
}

/// Maximum-strength Hybrid AI Service for AARTAV:
/// 1. Local indexed [OfflineAiEngine] with confidence scoring (`0.0–1.0`) —
///    instant zero-quota answers for study concepts, math, units & personal data.
/// 2. LRU normalized prompt cache (40 entries, 30-min TTL) — zero duplicate cost.
/// 3. Per-user daily Firestore quota (`users/{uid}/aiQuota/{YYYY-MM-DD}`) for
///    the SHARED app Gemini API (~100 students/day budget).
/// 4. Unlimited **Bring-Your-Own-Key (BYOK)** bypass: users with their own
///    Gemini API key skip the shared daily quota completely.
/// 5. Official Gemini Interactions API (`v1/interactions`) SSE streaming with
///    exponential-backoff retries, concise context summary, and clean errors.
class AiAssistantService {
  AiAssistantService({
    OfflineAiEngine? offlineEngine,
    LocalPrefsService? prefsService,
    http.Client? httpClient,
  })  : _offlineEngine = offlineEngine ?? const OfflineAiEngine(),
        _prefsService = prefsService ?? const LocalPrefsService(),
        _client = httpClient ?? http.Client();

  final OfflineAiEngine _offlineEngine;
  final LocalPrefsService _prefsService;
  final http.Client _client;

  // Bounded LRU cache keyed by normalized (subject, prompt)
  static const int _maxCacheEntries = 40;
  // Shared-mode input/output caps to conserve the ~100 students/day free quota.
  // BYOK users bypass these restrictions completely.
  static const int _sharedMaxPromptChars = 500;
  static const int _sharedMaxOutputTokens = 450;
  final Map<String, _CachedAiEntry> _responseCache = <String, _CachedAiEntry>{};

  bool get isEndpointConfigured => AppConstants.aiEndpoint.trim().isNotEmpty;
  bool get hasSharedAppAi => _prefsService.hasSharedAppAi;

  Future<bool> hasUserByokKey() => _prefsService.hasUserByokKey();

  void dispose() {
    _client.close();
  }

  String _cacheKey(String subject, String prompt) =>
      '${subject.toLowerCase()}::${prompt.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ')}';

  _CachedAiEntry? _getCached(String key) {
    final hit = _responseCache[key];
    if (hit == null) return null;
    if (hit.isExpired) {
      _responseCache.remove(key);
      return null;
    }
    // Refresh LRU recency
    _responseCache.remove(key);
    _responseCache[key] = hit;
    return hit;
  }

  void _putCache(String key, String text) {
    if (text.trim().isEmpty) return;
    _responseCache.remove(key);
    _responseCache[key] = _CachedAiEntry(text: text, createdAt: DateTime.now());
    while (_responseCache.length > _maxCacheEntries) {
      _responseCache.remove(_responseCache.keys.first);
    }
  }

  /// Builds a concise rolling conversation summary so Gemini understands
  /// follow-ups while keeping token usage & latency low.
  /// Shared (non-BYOK) mode caps history more tightly (last 2 turns, <= 500 chars).
  String _buildCompactContext(
    AssistantStudentContext ctx, {
    required bool isSharedMode,
  }) {
    if (ctx.recentHistory.isEmpty) return '';
    final maxTurns = isSharedMode ? 2 : 4;
    final maxTurnChars = isSharedMode ? 140 : 180;
    final maxTotalChars = isSharedMode ? 500 : 900;

    final tail = ctx.recentHistory.length > maxTurns
        ? ctx.recentHistory.sublist(ctx.recentHistory.length - maxTurns)
        : ctx.recentHistory;
    final buf = StringBuffer();
    for (final m in tail) {
      final role = m.isUser ? 'Student' : 'AARTAV';
      final snippet = m.content.replaceAll(RegExp(r'\s+'), ' ').trim();
      final clipped = snippet.length > maxTurnChars
          ? '${snippet.substring(0, maxTurnChars)}…'
          : snippet;
      buf.writeln('$role: $clipped');
    }
    final out = buf.toString().trim();
    return out.length > maxTotalChars
        ? out.substring(out.length - maxTotalChars)
        : out;
  }

  String _capPromptForMode(String prompt, {required bool isSharedMode}) {
    final trimmed = prompt.trim();
    if (!isSharedMode || trimmed.length <= _sharedMaxPromptChars) {
      return trimmed;
    }
    return trimmed.substring(0, _sharedMaxPromptChars);
  }

  /// Streams incremental replies to the UI without jitter or blocking waits.
  Stream<AiStreamEvent> streamPrompt({
    required String prompt,
    required AssistantStudentContext studentContext,
    required FirestoreService firestore,
    String? idToken,
  }) async* {
    // 1. Local indexed AI with confidence scoring (always zero quota cost!)
    final local = _offlineEngine.respond(
      prompt: prompt,
      ctx: studentContext,
    );
    final byokKey = await _prefsService.getUserByokApiKey();
    final hasOnline = byokKey.isNotEmpty || hasSharedAppAi;

    if (local.handledLocally) {
      yield AiStreamEvent(
        accumulatedText: local.reply,
        source: 'offline',
        isDone: true,
        suggestedFollowUps: local.suggestedFollowUps,
      );
      return;
    }

    // 2. Check normalized prompt cache (instant, zero quota cost!)
    final key = _cacheKey(studentContext.selectedSubjectName, prompt);
    final cached = _getCached(key);
    if (cached != null) {
      yield AiStreamEvent(
        accumulatedText: cached.text,
        source: 'cache',
        isDone: true,
      );
      return;
    }

    // 3. No online AI configured at all -> return local guidance cleanly
    if (!hasOnline) {
      yield AiStreamEvent(
        accumulatedText: local.reply,
        source: 'offline',
        isDone: true,
      );
      return;
    }

    // 4. Strict per-user daily quota ONLY for shared app Gemini / endpoint.
    //    BYOK users bypass the daily limit completely!
    final usingByok = byokKey.isNotEmpty;
    AiQuotaStatus? consumedQuota;
    if (!usingByok) {
      final uid = studentContext.profile.uid;
      try {
        consumedQuota = await firestore.tryConsumeAiQuota(uid);
      } catch (_) {
        // Offline / Firestore unavailable: fall back conservatively to local mirror
        final dateKey = AiQuotaStatus.todayUtcKey();
        final localUsed = await _prefsService.getLocalQuotaUsed(
          uid: uid,
          dateKey: dateKey,
        );
        if (localUsed >= AppConstants.dailySharedAiLimit) {
          consumedQuota = null;
        } else {
          await _prefsService.setLocalQuotaUsed(
            uid: uid,
            dateKey: dateKey,
            count: localUsed + 1,
          );
          consumedQuota = AiQuotaStatus(
            dateKey: dateKey,
            used: localUsed + 1,
            limit: AppConstants.dailySharedAiLimit,
          );
        }
      }

      if (consumedQuota == null) {
        final resetIn = AiQuotaStatus.formatResetCountdown();
        yield AiStreamEvent(
          accumulatedText:
              'You have used all **${AppConstants.dailySharedAiLimit}** shared Gemini AI messages for today.\n\n'
              '• Your daily quota resets automatically in **$resetIn** (UTC midnight).\n'
              '• Meanwhile, **AARTAV Offline AI** still works **unlimited** for math, units, progress, notes & 60+ study topics!\n'
              '• Want unlimited live Gemini answers right now? Tap **Settings** above and add your own **Gemini API key (BYOK)**.',
          source: 'quota',
          isDone: true,
          quotaExhausted: true,
          quotaUsed: AppConstants.dailySharedAiLimit,
          quotaLimit: AppConstants.dailySharedAiLimit,
          resetInLabel: resetIn,
        );
        return;
      }

      // Sync local mirror
      unawaited(
        _prefsService.setLocalQuotaUsed(
          uid: uid,
          dateKey: consumedQuota.dateKey,
          count: consumedQuota.used,
        ),
      );
    }

    // 5. Optional custom HTTPS proxy endpoint (preferred for zero client key exposure)
    final isSharedMode = !usingByok;
    if (isSharedMode && isEndpointConfigured) {
      try {
        final reply = await _callProxyEndpoint(
          prompt: _capPromptForMode(prompt, isSharedMode: true),
          studentContext: studentContext,
          idToken: idToken,
          isSharedMode: true,
        );
        if (reply != null && reply.isNotEmpty) {
          _putCache(key, reply);
          yield AiStreamEvent(
            accumulatedText: reply,
            source: 'endpoint',
            isDone: true,
            quotaUsed: consumedQuota?.used,
            quotaLimit: consumedQuota?.limit,
          );
          return;
        }
      } catch (_) {
        // Fall through cleanly to shared Gemini key (if configured) or error message.
      }
    }

    // 6. Gemini Interactions API (`v1/interactions`) streaming with retry + backoff
    final apiKey = usingByok ? byokKey : AppConstants.geminiApiKeyEnv.trim();
    if (apiKey.isEmpty) {
      yield AiStreamEvent(
        accumulatedText: local.reply,
        source: 'offline',
        isDone: true,
      );
      return;
    }

    final model = await _prefsService.getGeminiModel();
    final sourceTag = usingByok ? 'byok' : 'gemini';
    final effectivePrompt = _capPromptForMode(prompt, isSharedMode: isSharedMode);
    final buffer = StringBuffer();

    try {
      await for (final chunk in _streamGeminiWithRetry(
        apiKey: apiKey,
        model: model,
        prompt: effectivePrompt,
        studentContext: studentContext,
        isSharedMode: isSharedMode,
      )) {
        buffer.write(chunk);
        yield AiStreamEvent(
          accumulatedText: buffer.toString(),
          source: sourceTag,
          quotaUsed: consumedQuota?.used,
          quotaLimit: consumedQuota?.limit,
        );
      }

      final finalText = buffer.toString().trim();
      if (finalText.isEmpty) {
        throw const _GeminiError(
          'Gemini returned an empty response. Please rephrase and try again.',
        );
      }
      _putCache(key, finalText);
      yield AiStreamEvent(
        accumulatedText: finalText,
        source: sourceTag,
        isDone: true,
        quotaUsed: consumedQuota?.used,
        quotaLimit: consumedQuota?.limit,
      );
    } on _GeminiError catch (e) {
      yield AiStreamEvent(
        accumulatedText:
            '${e.friendlyMessage}\n\n'
            'Offline commands (math, units, progress, notes & 60+ study topics) remain available anytime.',
        source: 'offline',
        isDone: true,
        quotaUsed: consumedQuota?.used,
        quotaLimit: consumedQuota?.limit,
      );
    } catch (_) {
      yield AiStreamEvent(
        accumulatedText:
            'Unable to reach Gemini right now. Please check your internet connection and retry.\n\n'
            'Meanwhile, offline commands (math, units, progress, notes & 60+ study topics) work instantly!',
        source: 'offline',
        isDone: true,
        quotaUsed: consumedQuota?.used,
        quotaLimit: consumedQuota?.limit,
      );
    }
  }

  Future<String?> _callProxyEndpoint({
    required String prompt,
    required AssistantStudentContext studentContext,
    required bool isSharedMode,
    String? idToken,
  }) async {
    final uri = Uri.parse(AppConstants.aiEndpoint.trim());
    final response = await _client
        .post(
          uri,
          headers: {
            'Content-Type': 'application/json',
            if (idToken != null && idToken.isNotEmpty)
              'Authorization': 'Bearer $idToken',
          },
          body: jsonEncode({
            'prompt': prompt,
            'subject': studentContext.selectedSubjectName,
            'context': _buildCompactContext(
              studentContext,
              isSharedMode: isSharedMode,
            ),
            if (isSharedMode) 'maxOutputTokens': _sharedMaxOutputTokens,
          }),
        )
        .timeout(const Duration(seconds: 25));

    if (response.statusCode >= 200 && response.statusCode < 300) {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) {
        final reply = decoded['reply'] ?? decoded['text'] ?? decoded['answer'];
        if (reply is String && reply.trim().isNotEmpty) return reply.trim();
      }
    }
    return null;
  }

  Stream<String> _streamGeminiWithRetry({
    required String apiKey,
    required String model,
    required String prompt,
    required AssistantStudentContext studentContext,
    required bool isSharedMode,
  }) async* {
    const maxAttempts = 3;
    for (var attempt = 1; attempt <= maxAttempts; attempt++) {
      var emittedAny = false;
      try {
        await for (final delta in _streamGeminiSse(
          apiKey: apiKey,
          model: model,
          prompt: prompt,
          studentContext: studentContext,
          isSharedMode: isSharedMode,
        )) {
          emittedAny = true;
          yield delta;
        }
        return;
      } on _GeminiError catch (e) {
        if (emittedAny || !e.retryable || attempt == maxAttempts) rethrow;
        await Future<void>.delayed(Duration(milliseconds: 500 * attempt * attempt));
      } on SocketException {
        if (emittedAny || attempt == maxAttempts) {
          throw const _GeminiError(
            'No internet connection detected. Please reconnect and retry.',
          );
        }
        await Future<void>.delayed(Duration(milliseconds: 500 * attempt));
      } on TimeoutException {
        if (emittedAny || attempt == maxAttempts) {
          throw const _GeminiError(
            'Gemini took too long to respond. Please try a shorter question or retry.',
          );
        }
        await Future<void>.delayed(Duration(milliseconds: 500 * attempt));
      }
    }
  }

  /// Parses official Gemini Interactions API (`v1/interactions`) SSE stream.
  Stream<String> _streamGeminiSse({
    required String apiKey,
    required String model,
    required String prompt,
    required AssistantStudentContext studentContext,
    required bool isSharedMode,
  }) async* {
    final uri = Uri.parse(
      'https://generativelanguage.googleapis.com/v1/interactions',
    );
    final compactContext = _buildCompactContext(
      studentContext,
      isSharedMode: isSharedMode,
    );
    final systemInstruction =
        'You are AARTAV AI, a sharp, encouraging study companion inside the AARTAV educational app. '
        'Reply concisely and clearly in the user\'s language (English, Hindi, or Hinglish) using short paragraphs, bullets, and formulas. '
        'Student: ${studentContext.profile.firstName}, '
        'track: ${studentContext.profile.grade ?? "Student"}, '
        'active subject: ${studentContext.selectedSubjectName}, '
        'syllabus progress: ${studentContext.overallPercent.round()}%.'
        '${compactContext.isEmpty ? "" : "\nRecent chat context:\n$compactContext"}';

    final request = http.Request('POST', uri)
      ..headers['Content-Type'] = 'application/json'
      ..headers['Accept'] = 'text/event-stream'
      ..headers['x-goog-api-key'] = apiKey
      ..body = jsonEncode({
        'model': model,
        'system_instruction': systemInstruction,
        'input': prompt,
        if (isSharedMode)
          'generation_config': {
            'max_output_tokens': _sharedMaxOutputTokens,
          },
        'stream': true,
        'store': false,
      });

    final streamed = await _client.send(request).timeout(
          const Duration(seconds: 30),
        );

    if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
      final errBody = await streamed.stream.bytesToString();
      throw _mapHttpError(streamed.statusCode, errBody);
    }

    final contentType = streamed.headers['content-type'] ?? '';
    if (!contentType.contains('event-stream')) {
      // Fallback: server returned non-SSE JSON response
      final body = await streamed.stream.bytesToString();
      final text = _extractInteractionText(body);
      if (text != null && text.isNotEmpty) {
        yield text;
        return;
      }
      throw const _GeminiError(
        'Unexpected response format from Gemini API. Please retry.',
      );
    }

    String? currentEvent;
    await for (final line in streamed.stream
        .transform(utf8.decoder)
        .transform(const LineSplitter())) {
      if (line.isEmpty) {
        currentEvent = null;
        continue;
      }
      if (line.startsWith('event:')) {
        currentEvent = line.substring(6).trim();
        continue;
      }
      if (!line.startsWith('data:')) continue;
      final raw = line.substring(5).trim();
      if (raw == '[DONE]' || currentEvent == 'done') return;

      try {
        final decoded = jsonDecode(raw);
        if (decoded is! Map<String, dynamic>) continue;
        final eventType =
            (decoded['event_type'] as String?) ?? currentEvent ?? '';

        if (eventType == 'error') {
          final errObj = decoded['error'];
          final msg = errObj is Map<String, dynamic>
              ? (errObj['message'] as String?)
              : null;
          throw _GeminiError(
            msg?.isNotEmpty == true
                ? 'Gemini error: $msg'
                : 'Gemini encountered an error while generating your answer.',
          );
        }

        if (eventType == 'step.delta') {
          final delta = decoded['delta'];
          if (delta is Map<String, dynamic> &&
              delta['type'] == 'text' &&
              delta['text'] is String) {
            final chunk = delta['text'] as String;
            if (chunk.isNotEmpty) yield chunk;
          }
        }
      } on _GeminiError {
        rethrow;
      } catch (_) {
        // Ignore non-JSON keep-alive/comment frames cleanly.
      }
    }
  }

  String? _extractInteractionText(String body) {
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) return null;
    final direct = decoded['output_text'];
    if (direct is String && direct.trim().isNotEmpty) return direct.trim();
    final steps = decoded['steps'];
    if (steps is List) {
      for (final step in steps.reversed) {
        if (step is Map<String, dynamic> && step['type'] == 'model_output') {
          final content = step['content'];
          if (content is List) {
            final text = content
                .whereType<Map<String, dynamic>>()
                .where((i) => i['type'] == 'text' && i['text'] is String)
                .map((i) => i['text'] as String)
                .join('');
            if (text.trim().isNotEmpty) return text.trim();
          }
        }
      }
    }
    return null;
  }

  _GeminiError _mapHttpError(int statusCode, String body) {
    String? apiMsg;
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic> && decoded['error'] is Map) {
        final m = (decoded['error'] as Map)['message'];
        if (m is String && m.isNotEmpty) apiMsg = m;
      }
    } catch (_) {}

    if (statusCode == 429) {
      return const _GeminiError(
        'Gemini rate limit / quota reached right now. Wait a moment or add your own Gemini API key in **Settings**.',
        retryable: true,
      );
    }
    if (statusCode == 401 || statusCode == 403) {
      return const _GeminiError(
        'The configured Gemini API key appears invalid or restricted. Check your key in **Settings**.',
      );
    }
    if (statusCode >= 500) {
      return _GeminiError(
        'Gemini service is temporarily busy (HTTP $statusCode). Please retry shortly.',
        retryable: true,
      );
    }
    return _GeminiError(
      apiMsg != null
          ? 'Could not get Gemini response: $apiMsg'
          : 'Could not get Gemini response (HTTP $statusCode).',
    );
  }
}

class _GeminiError implements Exception {
  const _GeminiError(this.friendlyMessage, {this.retryable = false});

  final String friendlyMessage;
  final bool retryable;
}
