import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../core/constants/app_constants.dart';
import '../models/user_profile.dart';

/// Lightweight local preferences wrapper with in-memory instance caching,
/// cold-start profile cache, strict BYOK-vs-shared Gemini key separation,
/// and daily quota local mirror helpers.
class LocalPrefsService {
  const LocalPrefsService();

  static SharedPreferences? _cachedPrefs;

  Future<SharedPreferences> _prefs() async {
    return _cachedPrefs ??= await SharedPreferences.getInstance();
  }

  /// Pre-warms SharedPreferences once at app startup.
  static Future<void> warmUp() async {
    _cachedPrefs ??= await SharedPreferences.getInstance();
  }

  Future<bool> getRememberLogin() async {
    final prefs = await _prefs();
    return prefs.getBool(AppConstants.rememberLoginKey) ?? true;
  }

  Future<String> getRememberedEmail() async {
    final prefs = await _prefs();
    return prefs.getString(AppConstants.rememberedEmailKey) ?? '';
  }

  Future<void> saveLoginPreference({
    required bool remember,
    required String email,
  }) async {
    final prefs = await _prefs();
    await prefs.setBool(AppConstants.rememberLoginKey, remember);
    if (remember && email.trim().isNotEmpty) {
      await prefs.setString(AppConstants.rememberedEmailKey, email.trim());
    } else {
      await prefs.remove(AppConstants.rememberedEmailKey);
    }
  }

  Future<DateTime?> getNotificationsSeenAt() async {
    final prefs = await _prefs();
    final raw = prefs.getString(AppConstants.notificationsSeenKey);
    return raw == null ? null : DateTime.tryParse(raw);
  }

  Future<void> markNotificationsSeen() async {
    final prefs = await _prefs();
    await prefs.setString(
      AppConstants.notificationsSeenKey,
      DateTime.now().toIso8601String(),
    );
  }

  // ---------------------------------------------------------------------------
  // Cold-start verified profile cache (instant UI launch, zero blocking wait)
  // ---------------------------------------------------------------------------

  Future<UserProfile?> getCachedProfile(String uid) async {
    if (uid.isEmpty) return null;
    try {
      final prefs = await _prefs();
      final raw = prefs.getString('${AppConstants.cachedProfilePrefix}$uid');
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        final profile = UserProfile.fromCacheJson(decoded);
        if (profile.uid == uid) return profile;
      }
    } catch (_) {
      // Corrupt cache entry is safely ignored and overwritten on next sync.
    }
    return null;
  }

  Future<void> saveCachedProfile(UserProfile profile) async {
    if (profile.uid.isEmpty) return;
    try {
      final prefs = await _prefs();
      await prefs.setString(
        '${AppConstants.cachedProfilePrefix}${profile.uid}',
        jsonEncode(profile.toCacheJson()),
      );
    } catch (_) {}
  }

  Future<void> clearCachedProfile(String uid) async {
    if (uid.isEmpty) return;
    final prefs = await _prefs();
    await prefs.remove('${AppConstants.cachedProfilePrefix}$uid');
  }

  // ---------------------------------------------------------------------------
  // Gemini BYOK Key vs Shared App Config (STRICTLY SEPARATED!)
  // ---------------------------------------------------------------------------

  /// Returns ONLY the user's own Bring-Your-Own-Key (never the shared app key).
  /// Use this in the Settings screen so the app's env key is never exposed.
  Future<String> getUserByokApiKey() async {
    final prefs = await _prefs();
    return prefs.getString(AppConstants.geminiApiKeyPref)?.trim() ?? '';
  }

  /// True when the user has saved their own Gemini API key (bypasses daily limit).
  Future<bool> hasUserByokKey() async {
    return (await getUserByokApiKey()).isNotEmpty;
  }

  /// Returns true if a shared app Gemini key or proxy endpoint is configured
  /// via `--dart-define` (never persisted to disk or shown in Settings UI).
  bool get hasSharedAppAi =>
      AppConstants.aiEndpoint.trim().isNotEmpty ||
      AppConstants.geminiApiKeyEnv.trim().isNotEmpty;

  /// Backwards-compatible resolver: returns BYOK key if set, else env key.
  /// Prefer [getUserByokApiKey] for UI display and quota bypass checks.
  Future<String> getGeminiApiKey() async {
    final byok = await getUserByokApiKey();
    if (byok.isNotEmpty) return byok;
    return AppConstants.geminiApiKeyEnv.trim();
  }

  Future<void> saveGeminiApiKey(String apiKey) async {
    final prefs = await _prefs();
    final trimmed = apiKey.trim();
    if (trimmed.isEmpty) {
      await prefs.remove(AppConstants.geminiApiKeyPref);
    } else {
      await prefs.setString(AppConstants.geminiApiKeyPref, trimmed);
    }
  }

  Future<String> getGeminiModel() async {
    final prefs = await _prefs();
    final saved = prefs.getString(AppConstants.geminiModelPref)?.trim() ?? '';
    return saved.isNotEmpty ? saved : AppConstants.defaultGeminiModel;
  }

  Future<void> saveGeminiModel(String model) async {
    final prefs = await _prefs();
    await prefs.setString(
      AppConstants.geminiModelPref,
      model.trim().isNotEmpty ? model.trim() : AppConstants.defaultGeminiModel,
    );
  }

  // ---------------------------------------------------------------------------
  // Daily shared AI quota local mirror (instant display + offline fallback)
  // ---------------------------------------------------------------------------

  Future<int> getLocalQuotaUsed({
    required String uid,
    required String dateKey,
  }) async {
    final prefs = await _prefs();
    return prefs.getInt('${AppConstants.localAiQuotaPrefix}${uid}_$dateKey') ??
        0;
  }

  Future<void> setLocalQuotaUsed({
    required String uid,
    required String dateKey,
    required int count,
  }) async {
    final prefs = await _prefs();
    await prefs.setInt(
      '${AppConstants.localAiQuotaPrefix}${uid}_$dateKey',
      count,
    );
  }

  // ---------------------------------------------------------------------------
  // Profile completion popup counter (strictly capped at 2 reminders)
  // ---------------------------------------------------------------------------

  Future<int> getProfilePromptCount(String uid) async {
    final prefs = await _prefs();
    return prefs.getInt('aartav_profile_prompt_count_$uid') ?? 0;
  }

  Future<int> incrementProfilePromptCount(String uid) async {
    final prefs = await _prefs();
    final key = 'aartav_profile_prompt_count_$uid';
    final next = (prefs.getInt(key) ?? 0) + 1;
    await prefs.setInt(key, next);
    return next;
  }
}
