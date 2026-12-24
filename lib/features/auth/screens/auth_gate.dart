import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/glass_surface.dart';
import '../../../core/widgets/ntps_logo.dart';
import '../../../core/widgets/primary_button.dart';
import '../../../models/user_profile.dart';
import '../../../services/auth_service.dart';
import '../../../services/device_lock_service.dart';
import '../../../services/firestore_service.dart';
import '../../../services/local_prefs_service.dart';
import '../../home/screens/main_shell_screen.dart';
import '../services/auth_controller.dart';
import 'login_screen.dart';

/// Instant, non-blocking Firebase authentication gate:
/// - Memoizes `authStateChanges` and seeds `StreamBuilder` with `currentUser`
///   for zero splash flash and no redundant listener churn.
/// - Hydrates last verified `UserProfile` from local cache immediately so Home
///   and Chat unlock on frame 1 while Firestore syncs silently in the background.
/// - Guards background profile sync with a post-frame 30s cooldown to prevent
///   retry loops on transient offline/network errors.
/// - Supports optional local device unlock (`local_auth`) after Firebase Auth
///   sign-in, keeping Firebase Auth as the sole true identity provider.
class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> with WidgetsBindingObserver {
  final _prefs = const LocalPrefsService();
  final _deviceLock = DeviceLockService();
  final Set<String> _syncedUids = {};
  final Map<String, DateTime> _syncAttemptAt = {};

  static const Duration _syncRetryCooldown = Duration(seconds: 30);

  Stream<User?>? _authStream;
  String? _activeUid;
  Stream<UserProfile?>? _profileStream;
  UserProfile? _cachedProfile;

  bool _deviceLocked = false;
  bool _wentToBackground = false;
  bool _unlockPromptActive = false;
  bool _checkedInitialLock = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _authStream ??= context.read<AuthService>().authStateChanges;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && !_unlockPromptActive) {
      _wentToBackground = true;
    } else if (state == AppLifecycleState.resumed) {
      if (_activeUid != null) {
        context.read<AuthService>().warmUpTokenInBackground();
      }
      if (_wentToBackground && _activeUid != null && !_unlockPromptActive) {
        _wentToBackground = false;
        unawaited(_maybeLockOnResume());
      }
    }
  }

  Future<void> _maybeLockOnResume() async {
    if (AppConstants.deferAuth || _activeUid == null) return;
    final enabled = await _deviceLock.isEnabled();
    if (!enabled || !mounted || _activeUid == null) return;
    setState(() => _deviceLocked = true);
    await _promptUnlock();
  }

  Future<void> _promptUnlock() async {
    if (_unlockPromptActive) return;
    _unlockPromptActive = true;
    try {
      final ok = await _deviceLock.authenticate(
        reason: 'Unlock AARTAV to access your study hub',
      );
      if (mounted && ok) {
        setState(() => _deviceLocked = false);
      }
    } finally {
      _unlockPromptActive = false;
      _wentToBackground = false;
    }
  }

  void _ensureUidStreams(
    AuthService authService,
    FirestoreService firestore,
    User user,
  ) {
    if (_activeUid != user.uid) {
      _activeUid = user.uid;
      _cachedProfile = null;
      _profileStream = firestore.streamUserProfile(user.uid).map((profile) {
        if (profile != null) {
          unawaited(_prefs.saveCachedProfile(profile));
        }
        return profile;
      });
      // Kick off instant local cache hydration + silent token refresh
      authService.warmUpTokenInBackground();
      _prefs.getCachedProfile(user.uid).then((cached) {
        if (!mounted || _activeUid != user.uid || cached == null) return;
        setState(() => _cachedProfile = cached);
      });
      if (!_checkedInitialLock) {
        _checkedInitialLock = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(_maybeLockOnResume());
        });
      }
    }

    if (!_syncedUids.contains(user.uid)) {
      final lastAttempt = _syncAttemptAt[user.uid];
      final cooledDown = lastAttempt == null ||
          DateTime.now().difference(lastAttempt) >= _syncRetryCooldown;
      if (cooledDown) {
        _syncAttemptAt[user.uid] = DateTime.now();
        _syncedUids.add(user.uid);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || _activeUid != user.uid) return;
          authService.ensureProfileSynced(user).catchError((_) {
            _syncedUids.remove(user.uid);
          });
        });
      }
    }
  }

  UserProfile _fallbackProfileFromAuth(User user) {
    final name = (user.displayName?.trim().isNotEmpty ?? false)
        ? user.displayName!.trim()
        : UserProfile.deriveNameFromEmail(user.email ?? '');
    return UserProfile(
      uid: user.uid,
      fullName: name,
      email: user.email ?? '',
      phone: user.phoneNumber,
      profileImage: user.photoURL,
      createdAt: DateTime.now(),
      lastLogin: DateTime.now(),
      role: AppConstants.defaultRole,
      accountStatus: AppConstants.defaultAccountStatus,
      grade: 'Student',
      board: '',
      section: 'General',
      profileCompleted: false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final authService = context.read<AuthService>();
    final firestore = context.read<FirestoreService>();

    return StreamBuilder<User?>(
      stream: _authStream ?? authService.authStateChanges,
      initialData: authService.currentUser,
      builder: (context, authSnapshot) {
        // Only show splash if we truly have no cached user AND stream is still connecting.
        if (authSnapshot.connectionState == ConnectionState.waiting &&
            authSnapshot.data == null) {
          return const _SplashLoadingView();
        }

        final user = authSnapshot.data;
        if (user == null) {
          _syncedUids.clear();
          _syncAttemptAt.clear();
          _activeUid = null;
          _profileStream = null;
          _cachedProfile = null;
          _deviceLocked = false;
          _checkedInitialLock = false;
          return const AnimatedSwitcher(
            duration: Duration(milliseconds: 260),
            child: LoginScreen(key: ValueKey('login')),
          );
        }

        _ensureUidStreams(authService, firestore, user);

        return StreamBuilder<UserProfile?>(
          stream: _profileStream,
          initialData: _cachedProfile,
          builder: (context, profileSnapshot) {
            final fallback = _fallbackProfileFromAuth(user);
            final profile = profileSnapshot.data ?? _cachedProfile ?? fallback;

            if (!profile.isActive) {
              return _SuspendedAccountView(email: user.email ?? '');
            }

            final effectiveProfile = profile.fullName.trim().isEmpty
                ? profile.copyWith(fullName: fallback.fullName)
                : profile;

            final shell = MainShellScreen(
              key: ValueKey('shell_${user.uid}'),
              userProfile: effectiveProfile,
            );

            if (!_deviceLocked) return shell;

            return Stack(
              children: [
                shell,
                Positioned.fill(
                  child: _DeviceLockView(
                    displayName: effectiveProfile.firstName,
                    onUnlock: _promptUnlock,
                    onSignOut: () => context.read<AuthController>().signOut(),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _DeviceLockView extends StatelessWidget {
  const _DeviceLockView({
    required this.displayName,
    required this.onUnlock,
    required this.onSignOut,
  });

  final String displayName;
  final VoidCallback onUnlock;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.colors.surface,
      body: AmbientBackdrop(
        child: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 380),
                child: GlassSurface(
                  borderRadius: 28,
                  padding: const EdgeInsets.all(26),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 60,
                        height: 60,
                        decoration: BoxDecoration(
                          color: context.colors.primary.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Icon(
                          CupertinoIcons.lock_shield_fill,
                          size: 30,
                          color: context.colors.primary,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'AARTAV Locked',
                        style: context.textStyles.headlineMedium,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Welcome back, $displayName. Unlock with your fingerprint, face, or device passcode.',
                        textAlign: TextAlign.center,
                        style: context.textStyles.bodyMedium,
                      ),
                      const SizedBox(height: 22),
                      PrimaryButton(
                        label: 'Unlock',
                        icon: CupertinoIcons.lock_open_fill,
                        onPressed: onUnlock,
                      ),
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: onSignOut,
                        child: Text(
                          'Sign out instead',
                          style: TextStyle(color: context.glass.textSecondary),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SuspendedAccountView extends StatelessWidget {
  const _SuspendedAccountView({required this.email});

  final String email;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AmbientBackdrop(
        child: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: GlassSurface(
                  borderRadius: 28,
                  padding: const EdgeInsets.all(26),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        CupertinoIcons.shield_slash_fill,
                        size: 48,
                        color: context.colors.error,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Account Restricted',
                        style: context.textStyles.headlineMedium,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Your account ($email) is currently inactive or suspended. '
                        'Please contact AARTAV support for assistance.',
                        textAlign: TextAlign.center,
                        style: context.textStyles.bodyMedium,
                      ),
                      const SizedBox(height: 22),
                      PrimaryButton(
                        label: 'Sign Out',
                        onPressed: () =>
                            context.read<AuthController>().signOut(),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SplashLoadingView extends StatelessWidget {
  const _SplashLoadingView();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      backgroundColor: Colors.transparent,
      body: AmbientBackdrop(
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              NtpsLogo(size: 72),
              SizedBox(height: 18),
              AartavWordmark(fontSize: 22),
              SizedBox(height: 22),
              SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.2),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
