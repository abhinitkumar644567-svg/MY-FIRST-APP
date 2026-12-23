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
import '../../../services/firestore_service.dart';
import '../../../services/local_prefs_service.dart';
import '../../home/screens/main_shell_screen.dart';
import '../services/auth_controller.dart';
import 'login_screen.dart';

/// Instant, non-blocking Firebase authentication gate:
/// - Seeds `StreamBuilder` with `authService.currentUser` for zero splash flash.
/// - Hydrates last verified `UserProfile` from local cache immediately so Home
///   and Chat unlock on frame 1 while Firestore syncs silently in the background.
/// - Memoizes Firestore profile streams per UID to prevent listener resets.
class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  final _prefs = const LocalPrefsService();
  final Set<String> _syncedUids = {};

  String? _activeUid;
  Stream<UserProfile?>? _profileStream;
  UserProfile? _cachedProfile;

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
    }

    if (!_syncedUids.contains(user.uid)) {
      _syncedUids.add(user.uid);
      authService.ensureProfileSynced(user).catchError((_) {
        _syncedUids.remove(user.uid);
      });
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
      stream: authService.authStateChanges,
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
          _activeUid = null;
          _profileStream = null;
          _cachedProfile = null;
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

            return MainShellScreen(
              key: ValueKey('shell_${user.uid}'),
              userProfile: effectiveProfile,
            );
          },
        );
      },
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
