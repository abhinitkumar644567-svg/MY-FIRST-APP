import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/constants/app_constants.dart';
import 'local_prefs_service.dart';
import 'offline_ai_engine.dart';

/// Reply payload describing whether the answer came from offline engine,
/// Gemini API, or a custom HTTPS endpoint.
class AiAssistantReply {
  const AiAssistantReply({
    required this.text,
    required this.source,
  });

  final String text;
  final String source; // 'offline' | 'gemini' | 'endpoint'
}

/// Hybrid AI Study Assistant for AARTAV:
/// 1. Runs [OfflineAiEngine] first for instant zero-cost offline greetings,
///    personal access (profile/progress/notes/scores), math, and study plans.
/// 2. Falls back to the official Gemini Interactions API (`v1/interactions`,
///    default `gemini-4-hydrogen`) when a Gemini API key is saved locally or
///    supplied via `--dart-define=GEMINI_API_KEY=...`.
/// 3. Also supports optional custom HTTPS backend via `NTPS_AI_ENDPOINT`.
class AiAssistantService {
  const AiAssistantService({
    OfflineAiEngine? offlineEngine,
    LocalPrefsService? prefsService,
  })  : _offlineEngine = offlineEngine ?? const OfflineAiEngine(),
        _prefsService = prefsService ?? const LocalPrefsService();

  final OfflineAiEngine _offlineEngine;
  final LocalPrefsService _prefsService;

  bool get isEndpointConfigured => AppConstants.aiEndpoint.trim().isNotEmpty;

  Future<bool> hasGeminiKey() async {
    final key = await _prefsService.getGeminiApiKey();
    return key.isNotEmpty;
  }

  Future<AiAssistantReply> sendPrompt({
    required String prompt,
    required AssistantStudentContext studentContext,
    String? idToken,
  }) async {
    // Step 1: Always check lightweight offline personal assistant first.
    final offline = _offlineEngine.respond(
      prompt: prompt,
      ctx: studentContext,
    );
    if (offline.handledLocally) {
      return AiAssistantReply(text: offline.reply, source: 'offline');
    }

    // Step 2: Optional custom HTTPS backend endpoint.
    if (isEndpointConfigured) {
      try {
        final uri = Uri.parse(AppConstants.aiEndpoint.trim());
        final response = await http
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
              }),
            )
            .timeout(const Duration(seconds: 25));

        if (response.statusCode >= 200 && response.statusCode < 300) {
          final decoded = jsonDecode(response.body);
          if (decoded is Map<String, dynamic>) {
            final reply =
                decoded['reply'] ?? decoded['text'] ?? decoded['answer'];
            if (reply is String && reply.trim().isNotEmpty) {
              return AiAssistantReply(text: reply.trim(), source: 'endpoint');
            }
          }
        }
      } catch (_) {
        // Fall through gracefully to Gemini / offline guidance.
      }
    }

    // Step 3: Optional direct Gemini Interactions API (v1/interactions).
    final apiKey = await _prefsService.getGeminiApiKey();
    if (apiKey.isNotEmpty) {
      final model = await _prefsService.getGeminiModel();
      try {
        final reply = await _callGeminiInteractions(
          apiKey: apiKey,
          model: model,
          prompt: prompt,
          studentContext: studentContext,
        );
        return AiAssistantReply(text: reply, source: 'gemini');
      } catch (e) {
        return AiAssistantReply(
          text:
              'Abhi Gemini API se connect nahi ho pa raha ($e).\n\n'
              'Aap offline commands jaise **my progress**, **my notes**, **date/time**, ya quick math jaise `25 * 14` kabhi bhi use kar sakte hain.',
          source: 'offline',
        );
      }
    }

    // Step 4: Honest offline fallback with setup guidance.
    return AiAssistantReply(text: offline.reply, source: 'offline');
  }

  Future<String> _callGeminiInteractions({
    required String apiKey,
    required String model,
    required String prompt,
    required AssistantStudentContext studentContext,
  }) async {
    final uri = Uri.parse(
      'https://generativelanguage.googleapis.com/v1/interactions',
    );
    final systemInstruction =
        'You are AARTAV AI, a concise, encouraging study companion inside the AARTAV educational app. '
        'Reply clearly in the user\'s language (English, Hindi, or Hinglish). '
        'Current student: ${studentContext.profile.firstName}, '
        'track: ${studentContext.profile.grade ?? "Student"}, '
        'active subject: ${studentContext.selectedSubjectName}, '
        'syllabus progress: ${studentContext.overallPercent.round()}%.';

    final response = await http
        .post(
          uri,
          headers: {
            'Content-Type': 'application/json',
            'x-goog-api-key': apiKey,
          },
          body: jsonEncode({
            'model': model,
            'system_instruction': systemInstruction,
            'input': prompt,
            'store': false,
          }),
        )
        .timeout(const Duration(seconds: 30));

    if (response.statusCode < 200 || response.statusCode >= 300) {
      String detail = 'HTTP ${response.statusCode}';
      try {
        final err = jsonDecode(response.body);
        if (err is Map<String, dynamic> && err['error'] is Map) {
          final msg = (err['error'] as Map)['message'];
          if (msg is String && msg.isNotEmpty) {
            detail = msg;
          }
        }
      } catch (_) {}
      throw Exception(detail);
    }

    final decoded = jsonDecode(response.body);
    if (decoded is Map<String, dynamic>) {
      final direct = decoded['output_text'];
      if (direct is String && direct.trim().isNotEmpty) {
        return direct.trim();
      }
      final steps = decoded['steps'];
      if (steps is List) {
        final buffer = StringBuffer();
        for (final step in steps.reversed) {
          if (step is Map<String, dynamic> && step['type'] == 'model_output') {
            final content = step['content'];
            if (content is List) {
              final parts = <String>[];
              for (final item in content) {
                if (item is Map<String, dynamic> &&
                    item['type'] == 'text' &&
                    item['text'] is String) {
                  parts.add(item['text'] as String);
                }
              }
              if (parts.isNotEmpty) {
                buffer.write(parts.join(''));
                break;
              }
            }
          }
        }
        final text = buffer.toString().trim();
        if (text.isNotEmpty) return text;
      }
    }
    throw Exception('Empty reply received from Gemini API.');
  }
}
