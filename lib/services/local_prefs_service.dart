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
}
