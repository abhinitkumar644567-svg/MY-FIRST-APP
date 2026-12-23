import 'package:shared_preferences/shared_preferences.dart';

import '../core/constants/app_constants.dart';

/// Lightweight local preferences wrapper for remember-login state & UI flags.
class LocalPrefsService {
  const LocalPrefsService();

  Future<bool> getRememberLogin() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(AppConstants.rememberLoginKey) ?? true;
  }

  Future<String> getRememberedEmail() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(AppConstants.rememberedEmailKey) ?? '';
  }

  Future<void> saveLoginPreference({
    required bool remember,
    required String email,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(AppConstants.rememberLoginKey, remember);
    if (remember && email.trim().isNotEmpty) {
      await prefs.setString(AppConstants.rememberedEmailKey, email.trim());
    } else {
      await prefs.remove(AppConstants.rememberedEmailKey);
    }
  }

  Future<DateTime?> getNotificationsSeenAt() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(AppConstants.notificationsSeenKey);
    return raw == null ? null : DateTime.tryParse(raw);
  }

  Future<void> markNotificationsSeen() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      AppConstants.notificationsSeenKey,
      DateTime.now().toIso8601String(),
    );
  }

  Future<String> getGeminiApiKey() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(AppConstants.geminiApiKeyPref)?.trim() ?? '';
    if (saved.isNotEmpty) return saved;
    return AppConstants.geminiApiKeyEnv.trim();
  }

  Future<void> saveGeminiApiKey(String apiKey) async {
    final prefs = await SharedPreferences.getInstance();
    final trimmed = apiKey.trim();
    if (trimmed.isEmpty) {
      await prefs.remove(AppConstants.geminiApiKeyPref);
    } else {
      await prefs.setString(AppConstants.geminiApiKeyPref, trimmed);
    }
  }

  Future<String> getGeminiModel() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(AppConstants.geminiModelPref)?.trim() ?? '';
    return saved.isNotEmpty ? saved : AppConstants.defaultGeminiModel;
  }

  Future<void> saveGeminiModel(String model) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      AppConstants.geminiModelPref,
      model.trim().isNotEmpty ? model.trim() : AppConstants.defaultGeminiModel,
    );
  }

  Future<int> getProfilePromptCount(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt('aartav_profile_prompt_count_$uid') ?? 0;
  }

  Future<int> incrementProfilePromptCount(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    final key = 'aartav_profile_prompt_count_$uid';
    final next = (prefs.getInt(key) ?? 0) + 1;
    await prefs.setInt(key, next);
    return next;
  }
}
