import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app.dart';
import 'core/constants/app_constants.dart';
import 'core/l10n/locale_provider.dart';
import 'core/theme/theme_provider.dart';
import 'services/firebase_service.dart';
import 'services/local_prefs_service.dart';
import 'services/push_notification_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Global error boundaries so uncaught framework/async errors log cleanly
  // instead of crashing the release UI silently.
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    debugPrint('FlutterError: ${details.exceptionAsString()}');
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    debugPrint('Unhandled async error: $error\n$stack');
    return true;
  };

  // Edge-to-edge rendering for floating Liquid Glass navigation bar.
  unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarDividerColor: Colors.transparent,
    ),
  );

  // Parallel cold-start initialization eliminates sequential startup waterfall.
  final results = await Future.wait<Object>([
    LocalPrefsService.warmUp().then((_) => ThemeProvider.load()),
    LocalPrefsService.warmUp().then((_) => LocaleProvider.load()),
    AppConstants.deferAuth
        ? Future<bool>.value(false)
        : FirebaseService.initialize(),
  ]);

  final themeProvider = results[0] as ThemeProvider;
  final localeProvider = results[1] as LocaleProvider;
  final firebaseReady = results[2] as bool;

  if (firebaseReady && !kIsWeb) {
    FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
  }

  runApp(
    NtpsStudyHubApp(
      themeProvider: themeProvider,
      localeProvider: localeProvider,
      firebaseReady: firebaseReady,
    ),
  );
}
