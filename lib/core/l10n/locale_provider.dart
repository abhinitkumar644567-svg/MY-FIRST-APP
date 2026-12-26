import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/app_constants.dart';
import 'app_strings.dart';

/// Manages bilingual English ('en') <-> Hindi ('hi') UI locale with
/// SharedPreferences persistence and immediate reactive updates.
class LocaleProvider extends ChangeNotifier {
  LocaleProvider({String initialCode = 'en'})
      : _languageCode = normalize(initialCode);

  String _languageCode;
  bool _initialized = false;

  String get languageCode => _languageCode;
  bool get isHindi => _languageCode == 'hi';
  bool get isInitialized => _initialized;
  Locale get locale => Locale(_languageCode);

  static String normalize(String? code) =>
      code?.trim().toLowerCase() == 'hi' ? 'hi' : 'en';

  static Future<LocaleProvider> load() async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString(AppConstants.languageCodeKey);
    return LocaleProvider(initialCode: normalize(stored)).._initialized = true;
  }

  Future<void> setLanguageCode(String code) async {
    final next = normalize(code);
    if (_languageCode == next) return;
    _languageCode = next;
    notifyListeners();

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(AppConstants.languageCodeKey, next);
  }

  Future<void> toggleLanguage() =>
      setLanguageCode(_languageCode == 'hi' ? 'en' : 'hi');

  /// Safe translation lookup that always falls back cleanly instead of
  /// showing raw keys, enum names, JSON, or "null".
  String t(
    String key,
    String fallback, {
    Map<String, String>? params,
  }) {
    return AppStrings.lookup(_languageCode, key, fallback, params: params);
  }
}

extension LocaleContextX on BuildContext {
  /// Watches [LocaleProvider] when present, or safely returns an English
  /// fallback provider (keeps isolated widget tests stable).
  LocaleProvider get l10n {
    try {
      return watch<LocaleProvider>();
    } on ProviderNotFoundException {
      return LocaleProvider(initialCode: 'en');
    }
  }

  /// Non-subscribing lookup for button callbacks and snackbars.
  LocaleProvider get readL10n {
    try {
      return read<LocaleProvider>();
    } on ProviderNotFoundException {
      return LocaleProvider(initialCode: 'en');
    }
  }

  /// Convenience `t(key, fallback)` watching the active locale.
  String t(
    String key,
    String fallback, {
    Map<String, String>? params,
  }) {
    return l10n.t(key, fallback, params: params);
  }
}
