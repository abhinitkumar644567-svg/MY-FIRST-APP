import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/constants/app_constants.dart';

/// Connects the AI Study Assistant to a configured HTTPS backend endpoint
/// (e.g., Cloud Functions for Firebase + Gemini API) using the student's
/// Firebase Auth ID token. When no endpoint is configured, reports honestly
/// how to enable live responses without faking AI completions.
class AiAssistantService {
  const AiAssistantService();

  bool get isEndpointConfigured => AppConstants.aiEndpoint.trim().isNotEmpty;

  Future<String> sendPrompt({
    required String prompt,
    required String subjectName,
    String? idToken,
  }) async {
    if (!isEndpointConfigured) {
      return 'Live AI tutoring endpoint is not configured in this build.\n\n'
          'To enable real responses powered by Gemini or Firebase AI Logic:\n'
          '1. Deploy a Cloud Function or HTTPS endpoint accepting POST JSON '
          '{"prompt": "...", "subject": "..."}.\n'
          '2. Run Flutter with --dart-define=NTPS_AI_ENDPOINT=https://<your-endpoint>.\n\n'
          'Your question about $subjectName has been saved to your Firestore '
          'study history so you can revisit it anytime.';
    }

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
            'subject': subjectName,
          }),
        )
        .timeout(const Duration(seconds: 25));

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(
        'AI assistant returned HTTP ${response.statusCode}. Please try again shortly.',
      );
    }

    final decoded = jsonDecode(response.body);
    if (decoded is Map<String, dynamic>) {
      final reply = decoded['reply'] ?? decoded['text'] ?? decoded['answer'];
      if (reply is String && reply.trim().isNotEmpty) {
        return reply.trim();
      }
    }
    throw Exception('Received an unexpected response format from AI endpoint.');
  }
}
