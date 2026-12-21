import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app.dart';
import 'core/constants/app_constants.dart';
import 'core/theme/theme_provider.dart';
import 'services/firebase_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Enable edge-to-edge rendering for floating glass navigation bar.
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarDividerColor: Colors.transparent,
    ),
  );

  final themeProvider = await ThemeProvider.load();
  final firebaseReady =
      AppConstants.deferAuth ? false : await FirebaseService.initialize();

  runApp(
    NtpsStudyHubApp(
      themeProvider: themeProvider,
      firebaseReady: firebaseReady,
    ),
  );
}
