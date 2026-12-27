import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/app_constants.dart';
import 'app_strings.dart';

/// Manages bilingual English ('en') <-> Hindi ('hi') UI locale with:
/// - Cached `SharedPreferences` instance (zero blocking disk I/O on tap).
/// - [codeNotifier] (`ValueNotifier<String>`) for lightweight scoped rebuilds.
/// - Memoized `AppStrings` lookup for high-FPS toggles.
class LocaleProvider extends ChangeNotifier {
  LocaleProvider({String initialCode = 'en', SharedPreferences? prefs})
      : _languageCode = normalize(initialCode),
        _prefs = prefs,
        codeNotifier = ValueNotifier<String>(normalize(initialCode));

  String _languageCode;
  SharedPreferences? _prefs;
  bool _initialized = false;

  /// Scoped notifier for widgets that only need to react to `'en'`/`'hi'` changes.
  final ValueNotifier<String> codeNotifier;

  String get languageCode => _languageCode;
  bool get isHindi => _languageCode == 'hi';
  bool get isInitialized => _initialized;
  Locale get locale => Locale(_languageCode);

  static String normalize(String? code) =>
      code?.trim().toLowerCase() == 'hi' ? 'hi' : 'en';

  static Future<LocaleProvider> load() async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString(AppConstants.languageCodeKey);
    // Warm up memoized lookup cache once off the critical tap frame.
    AppStrings.warmUpCache();
    return LocaleProvider(initialCode: normalize(stored), prefs: prefs)
      .._initialized = true;
  }

  /// Updates locale immediately in memory and persists asynchronously without
  /// blocking the UI frame on SharedPreferences initialization or disk I/O.
  Future<void> setLanguageCode(String code) async {
    final next = normalize(code);
    if (_languageCode == next) return;
    _languageCode = next;
    codeNotifier.value = next;
    notifyListeners();
    unawaited(_persist(next));
  }

  Future<void> _persist(String code) async {
    try {
      final prefs = _prefs ??= await SharedPreferences.getInstance();
      await prefs.setString(AppConstants.languageCodeKey, code);
    } catch (_) {}
  }

  Future<void> toggleLanguage() =>
      setLanguageCode(_languageCode == 'hi' ? 'en' : 'hi');

  /// Safe, memoized translation lookup that never shows raw keys, enum names,
  /// JSON blobs, or literal `"null"`.
  String t(
    String key,
    String fallback, {
    Map<String, String>? params,
  }) {
    return AppStrings.lookup(_languageCode, key, fallback, params: params);
  }

  @override
  void dispose() {
    codeNotifier.dispose();
    super.dispose();
  }
}

final LocaleProvider _fallbackEnglishLocale = LocaleProvider(initialCode: 'en');

extension LocaleContextX on BuildContext {
  /// Watches [LocaleProvider] when present, or returns a shared immutable
  /// English fallback provider (avoids per-build allocations in isolated tests).
  LocaleProvider get l10n {
    try {
      return watch<LocaleProvider>();
    } on ProviderNotFoundException {
      return _fallbackEnglishLocale;
    }
  }

  /// Non-subscribing lookup for button callbacks and snackbars.
  LocaleProvider get readL10n {
    try {
      return read<LocaleProvider>();
    } on ProviderNotFoundException {
      return _fallbackEnglishLocale;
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
