import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'core/constants/app_constants.dart';
import 'core/l10n/locale_provider.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/theme_provider.dart';
import 'features/auth/screens/auth_gate.dart';
import 'features/auth/screens/firebase_setup_screen.dart';
import 'features/auth/services/auth_controller.dart';
import 'features/home/screens/main_shell_screen.dart';
import 'models/user_profile.dart';
import 'services/admin_access_service.dart';
import 'services/auth_service.dart';
import 'services/firebase_service.dart';
import 'services/firestore_service.dart';
import 'services/local_preview_services.dart';
import 'services/push_notification_service.dart';

class NtpsStudyHubApp extends StatefulWidget {
  const NtpsStudyHubApp({
    super.key,
    required this.themeProvider,
    required this.firebaseReady,
    this.localeProvider,
  });

  final ThemeProvider themeProvider;
  final LocaleProvider? localeProvider;
  final bool firebaseReady;

  @override
  State<NtpsStudyHubApp> createState() => _NtpsStudyHubAppState();
}

class _NtpsStudyHubAppState extends State<NtpsStudyHubApp> {
  late bool _firebaseReady = widget.firebaseReady;

  // Memoize services so rebuilds never allocate duplicate instances or reset listeners.
  FirestoreService? _firestoreService;
  AuthService? _authService;
  AdminRoleProvider? _adminRoleProvider;
  PushNotificationService? _pushService;
  LocalPreviewFirestoreService? _previewFirestore;
  LocalPreviewAuthService? _previewAuth;
  LocaleProvider? _fallbackLocaleProvider;

  LocaleProvider get _localeProvider =>
      widget.localeProvider ?? (_fallbackLocaleProvider ??= LocaleProvider());

  @override
  void dispose() {
    _adminRoleProvider?.dispose();
    _pushService?.dispose();
    _previewFirestore?.dispose();
    _fallbackLocaleProvider?.dispose();
    super.dispose();
  }

  Future<void> _retryFirebaseInit() async {
    final ok = await FirebaseService.initialize();
    if (mounted) {
      setState(() {
        _firebaseReady = ok;
        if (ok) {
          _firestoreService ??= FirestoreService();
          _authService ??= AuthService(firestoreService: _firestoreService);
          _adminRoleProvider ??= AdminRoleProvider();
          _pushService ??= PushNotificationService();
          _authService!.setBeforeSignOut(
            (uid) =>
                _pushService!.removeTokenOnSignOut(uid, _firestoreService!),
          );
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final baseProviders = [
      ChangeNotifierProvider<ThemeProvider>.value(value: widget.themeProvider),
      ChangeNotifierProvider<LocaleProvider>.value(value: _localeProvider),
    ];

    if (AppConstants.deferAuth) {
      final previewFirestore =
          _previewFirestore ??= LocalPreviewFirestoreService();
      final previewAuth = _previewAuth ??= const LocalPreviewAuthService();
      final previewAdmin =
          _adminRoleProvider ??= AdminRoleProvider(autoBind: false);

      return MultiProvider(
        providers: [
          ...baseProviders,
          Provider<FirestoreService>.value(value: previewFirestore),
          Provider<AuthService>.value(value: previewAuth),
          ChangeNotifierProvider<AdminRoleProvider>.value(value: previewAdmin),
          ChangeNotifierProvider<AuthController>(
            create: (_) => AuthController(
              authService: previewAuth,
              firestoreService: previewFirestore,
            ),
          ),
        ],
        child: Selector2<ThemeProvider, LocaleProvider,
            ({ThemeMode mode, bool isHindi, Locale locale})>(
          selector: (_, theme, l10n) => (
            mode: theme.themeMode,
            isHindi: l10n.isHindi,
            locale: l10n.locale,
          ),
          builder: (context, state, _) {
            return MaterialApp(
              title: AppConstants.appName,
              debugShowCheckedModeBanner: false,
              locale: state.locale,
              theme: AppTheme.light(isHindi: state.isHindi),
              darkTheme: AppTheme.dark(isHindi: state.isHindi),
              themeMode: state.mode,
              themeAnimationDuration: const Duration(milliseconds: 160),
              themeAnimationCurve: Curves.easeOutCubic,
              home: StreamBuilder<UserProfile?>(
                stream: previewFirestore
                    .streamUserProfile(LocalPreviewFirestoreService.previewUid),
                builder: (context, snapshot) {
                  final profile = snapshot.data;
                  if (profile == null) {
                    return const Scaffold(
                      body: Center(child: CircularProgressIndicator()),
                    );
                  }
                  return MainShellScreen(userProfile: profile);
                },
              ),
            );
          },
        ),
      );
    }

    if (!_firebaseReady) {
      return MultiProvider(
        providers: baseProviders,
        child: Selector2<ThemeProvider, LocaleProvider,
            ({ThemeMode mode, bool isHindi, Locale locale})>(
          selector: (_, theme, l10n) => (
            mode: theme.themeMode,
            isHindi: l10n.isHindi,
            locale: l10n.locale,
          ),
          builder: (context, state, _) {
            return MaterialApp(
              title: AppConstants.appName,
              debugShowCheckedModeBanner: false,
              locale: state.locale,
              theme: AppTheme.light(isHindi: state.isHindi),
              darkTheme: AppTheme.dark(isHindi: state.isHindi),
              themeMode: state.mode,
              themeAnimationDuration: const Duration(milliseconds: 160),
              themeAnimationCurve: Curves.easeOutCubic,
              home: FirebaseSetupScreen(onRetry: _retryFirebaseInit),
            );
          },
        ),
      );
    }

    final firestoreService = _firestoreService ??= FirestoreService();
    final authService =
        _authService ??= AuthService(firestoreService: firestoreService);
    final adminRoleProvider = _adminRoleProvider ??= AdminRoleProvider();
    final pushService = _pushService ??= PushNotificationService();
    authService.setBeforeSignOut((uid) async {
      adminRoleProvider.reset();
      await pushService.removeTokenOnSignOut(uid, firestoreService);
    });

    return MultiProvider(
      providers: [
        ...baseProviders,
        Provider<FirestoreService>.value(value: firestoreService),
        Provider<AuthService>.value(value: authService),
        Provider<PushNotificationService>.value(value: pushService),
        ChangeNotifierProvider<AdminRoleProvider>.value(
          value: adminRoleProvider,
        ),
        ChangeNotifierProvider<AuthController>(
          create: (_) => AuthController(
            authService: authService,
            firestoreService: firestoreService,
          ),
        ),
      ],
      child: Selector2<ThemeProvider, LocaleProvider,
          ({ThemeMode mode, bool isHindi, Locale locale})>(
        selector: (_, theme, l10n) => (
          mode: theme.themeMode,
          isHindi: l10n.isHindi,
          locale: l10n.locale,
        ),
        builder: (context, state, _) {
          return MaterialApp(
            title: AppConstants.appName,
            debugShowCheckedModeBanner: false,
            locale: state.locale,
            theme: AppTheme.light(isHindi: state.isHindi),
            darkTheme: AppTheme.dark(isHindi: state.isHindi),
            themeMode: state.mode,
            themeAnimationDuration: const Duration(milliseconds: 160),
            themeAnimationCurve: Curves.easeOutCubic,
            home: const AuthGate(),
          );
        },
      ),
    );
  }
}
