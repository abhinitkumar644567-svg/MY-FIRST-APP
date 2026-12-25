import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/constants/app_constants.dart';
import '../models/study_models.dart';

class TestBackendException implements Exception {
  const TestBackendException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Thin HTTP client for backend-only test execution & scoring.
/// Never stores answer keys, scoring logic, or integrity rules in the APK.
class TestBackendService {
  TestBackendService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  bool get isConfigured => AppConstants.testBackendEndpoint.trim().isNotEmpty;

  String get _baseUrl =>
      AppConstants.testBackendEndpoint.trim().replaceAll(RegExp(r'/+$'), '');

  void dispose() => _client.close();

  /// Requests a new unique server-tracked attempt and sanitized questions.
  Future<StartedTestSession> startAttempt({
    required String subjectId,
    required String testId,
    required String? idToken,
  }) async {
    if (!isConfigured) {
      throw const TestBackendException(
        'This test is temporarily unavailable. Please try again later.',
      );
    }
    if (idToken == null || idToken.isEmpty) {
      throw const TestBackendException(
        'Please sign in again to start this test.',
      );
    }

    final uri = Uri.parse('$_baseUrl/startTestAttempt');
    final resp = await _client
        .post(
          uri,
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $idToken',
          },
          body: jsonEncode({
            'subjectId': subjectId,
            'testId': testId,
          }),
        )
        .timeout(const Duration(seconds: 20));

    final body = _decodeMap(resp.body);
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw TestBackendException(
        _friendlyError(body, fallback: 'Could not start this test right now.'),
      );
    }
    final session = StartedTestSession.fromJson(body);
    if (session.attemptId.isEmpty || session.questions.isEmpty) {
      throw const TestBackendException(
        'This test is not ready yet. Please check back soon.',
      );
    }
    return session;
  }

  /// Submits selected answers to the backend evaluator and returns only the
  /// server-verified score, accuracy, and points summary.
  Future<TestAttemptResult> submitAttempt({
    required String attemptId,
    required String subjectId,
    required String testId,
    required Map<String, int> responses,
    required String? idToken,
  }) async {
    if (!isConfigured) {
      throw const TestBackendException(
        'Unable to submit right now. Please try again later.',
      );
    }
    if (idToken == null || idToken.isEmpty) {
      throw const TestBackendException(
        'Please sign in again to submit your answers.',
      );
    }

    final uri = Uri.parse('$_baseUrl/submitTestAttempt');
    final resp = await _client
        .post(
          uri,
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $idToken',
          },
          body: jsonEncode({
            'attemptId': attemptId,
            'subjectId': subjectId,
            'testId': testId,
            'responses': responses,
          }),
        )
        .timeout(const Duration(seconds: 25));

    final body = _decodeMap(resp.body);
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw TestBackendException(
        _friendlyError(body, fallback: 'Could not submit your answers.'),
      );
    }
    return TestAttemptResult.fromJson(body);
  }

  Map<String, dynamic> _decodeMap(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {}
    return const <String, dynamic>{};
  }

  String _friendlyError(Map<String, dynamic> body, {required String fallback}) {
    final msg = body['error'];
    if (msg is String && msg.trim().isNotEmpty && msg.length <= 100) {
      return msg.trim();
    }
    return fallback;
  }
}
