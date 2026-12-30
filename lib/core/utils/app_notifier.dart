import 'package:flutter/material.dart';

/// Deduplicates snackbars, status notices, and error alerts using an event key
/// plus cooldown window so the same message never spams repeatedly.
/// Also sanitizes raw backend/system chatter into clean, user-friendly copy.
class AppNotifier {
  AppNotifier._();

  static final Map<String, DateTime> _lastShownAt = <String, DateTime>{};
  static DateTime Function() _now = DateTime.now;

  static const Duration defaultCooldown = Duration(seconds: 6);
  static const Duration defaultDuration = Duration(seconds: 5);
  static const Duration actionDuration = Duration(seconds: 5);

  /// Exposed strictly for unit tests to advance or mock the clock.
  @visibleForTesting
  static void debugConfigure({DateTime Function()? clock}) {
    _now = clock ?? DateTime.now;
    _lastShownAt.clear();
  }

  /// Clears tracked cooldown keys (for unit tests).
  @visibleForTesting
  static void debugReset() => _lastShownAt.clear();

  /// Returns true (and records timestamp) only if [key] has not been shown
  /// within [cooldown].
  static bool shouldShow(
    String key, {
    Duration cooldown = defaultCooldown,
  }) {
    final now = _now();
    final previous = _lastShownAt[key];
    if (previous != null && now.difference(previous) < cooldown) {
      return false;
    }
    _lastShownAt[key] = now;
    // Prune stale entries so map remains bounded.
    if (_lastShownAt.length > 64) {
      _lastShownAt.removeWhere(
        (_, time) => now.difference(time) > const Duration(minutes: 5),
      );
    }
    return true;
  }

  /// Displays a deduplicated snackbar once per [cooldown] for [key].
  static bool showOnce(
    BuildContext context, {
    required String key,
    required String message,
    bool isError = false,
    Duration cooldown = defaultCooldown,
    Duration duration = defaultDuration,
    SnackBarAction? action,
  }) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return false;
    return showMessengerOnce(
      messenger,
      key: key,
      message: message,
      isError: isError,
      cooldown: cooldown,
      duration: duration,
      action: action,
    );
  }

  /// Displays a deduplicated snackbar on a captured [ScaffoldMessengerState]
  /// (safe across async gaps). Explicitly sets `persist: false` so action/Undo
  /// snackbars auto-dismiss cleanly after [duration] (strict 5s by default).
  static bool showMessengerOnce(
    ScaffoldMessengerState messenger, {
    required String key,
    required String message,
    bool isError = false,
    Duration cooldown = defaultCooldown,
    Duration duration = defaultDuration,
    SnackBarAction? action,
  }) {
    final clean = message.trim();
    if (clean.isEmpty) return false;
    if (!shouldShow(key, cooldown: cooldown)) return false;

    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(clean),
          behavior: SnackBarBehavior.floating,
          duration: duration,
          persist: false,
          backgroundColor: isError ? const Color(0xFFDC2626) : null,
          action: action,
        ),
      );
    return true;
  }

  /// Suppresses raw Firebase/gRPC/stack/backend codes from surfacing to users.
  static String sanitizeErrorMessage(
    Object error, {
    String fallback = 'Could not complete that right now. Please try again.',
  }) {
    final raw = error.toString().trim();
    if (raw.isEmpty) return fallback;

    final lower = raw.toLowerCase();
    if (lower.contains('network') ||
        lower.contains('socketexception') ||
        lower.contains('unavailable') ||
        lower.contains('connection')) {
      return 'You appear to be offline. Check your connection and try again.';
    }
    if (lower.contains('permission-denied') || lower.contains('permission')) {
      return 'Unable to complete this action right now.';
    }
    if (lower.contains('timeout') || lower.contains('deadline-exceeded')) {
      return 'That took too long. Please try again.';
    }
    if (lower.contains('resource-exhausted') || lower.contains('too many')) {
      return 'Too many requests right now. Please wait a moment.';
    }
    // Never expose raw plugin codes, class names, or stack fragments.
    if (raw.contains('[') ||
        raw.contains('Exception') ||
        raw.contains('cloud_firestore') ||
        raw.contains('firebase_') ||
        raw.contains('http') ||
        raw.length > 110) {
      return fallback;
    }
    return raw;
  }

  /// Surfaces the exact Firestore error code (e.g. `permission-denied`,
  /// `unavailable`, `not-found`) with a clear bilingual Hindi/English message
  /// so chat initiation/send issues are never masked by a generic red toast.
  static String formatChatError(
    Object error, {
    required bool isHindi,
    String action = 'open',
  }) {
    String code = '';
    String? detail;
    try {
      final dynamic dyn = error;
      final dynamic rawCode = dyn.code;
      if (rawCode is String && rawCode.trim().isNotEmpty) {
        code = rawCode.trim().toLowerCase();
      }
      final dynamic rawMsg = dyn.message;
      if (rawMsg is String && rawMsg.trim().isNotEmpty) {
        detail = rawMsg.trim();
      }
    } catch (_) {
      // Not a plugin exception with `.code` / `.message`.
    }

    final lower = '${code.isNotEmpty ? code : error.toString()}'.toLowerCase();
    if (code.isEmpty) {
      for (final known in const [
        'permission-denied',
        'unavailable',
        'unauthenticated',
        'not-found',
        'deadline-exceeded',
        'resource-exhausted',
        'invalid-argument',
        'failed-precondition',
      ]) {
        if (lower.contains(known)) {
          code = known;
          break;
        }
      }
    }

    final base = switch (code) {
      'permission-denied' => isHindi
          ? 'चैट अनुमति अस्वीकृत (permission-denied)। कृपया लॉगिन दोबारा चेक करें।'
          : 'Chat permission denied (permission-denied). Please sign in again or retry.',
      'unauthenticated' => isHindi
          ? 'सत्र समाप्त हो गया (unauthenticated)। कृपया फिर से साइन इन करें।'
          : 'Session expired (unauthenticated). Please sign in again.',
      'unavailable' => isHindi
          ? 'नेटवर्क उपलब्ध नहीं है (unavailable)। इंटरनेट कनेक्शन जांचें।'
          : 'Service unavailable (unavailable). Check your internet connection.',
      'not-found' => isHindi
          ? 'चैट रूम नहीं मिला (not-found)। कृपया दोबारा कोशिश करें।'
          : 'Chat room not found (not-found). Please try again.',
      'deadline-exceeded' => isHindi
          ? 'समय समाप्त हो गया (deadline-exceeded)। कृपया फिर से प्रयास करें।'
          : 'Request timed out (deadline-exceeded). Please try again.',
      'resource-exhausted' => isHindi
          ? 'अभी बहुत अधिक अनुरोध हैं (resource-exhausted)। थोड़ी देर बाद कोशिश करें।'
          : 'Too many requests (resource-exhausted). Please wait a moment.',
      'invalid-argument' => isHindi
          ? 'चैट जानकारी अमान्य है (invalid-argument)।'
          : 'Invalid chat details (invalid-argument).',
      _ => action == 'send'
          ? (isHindi
              ? 'संदेश नहीं भेजा जा सका${code.isNotEmpty ? ' ($code)' : ''}।'
              : 'Message could not be sent${code.isNotEmpty ? ' ($code)' : ''}.')
          : (isHindi
              ? 'चैट नहीं खुल सकी${code.isNotEmpty ? ' ($code)' : ''}।'
              : 'Could not open this chat${code.isNotEmpty ? ' ($code)' : ''}.'),
    };

    if (code.isEmpty && detail != null && detail.length <= 72) {
      return '$base $detail';
    }
    return base;
  }
}
