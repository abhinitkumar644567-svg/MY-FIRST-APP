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
import '../../home/screens/main_shell_screen.dart';
import '../services/auth_controller.dart';
import 'login_screen.dart';

/// Direct Firebase authentication gate:
/// 1. Unauthenticated -> LoginScreen
/// 2. Account suspended/disabled -> Restricted screen
/// 3. Any authenticated active user (including brand-new Google users!) ->
///    MainShellScreen immediately using their Google/Auth display name.
///    (Profile completion is requested gently via a 2-time popup inside Home,
///    and a phone number is required only before using Chat.)
class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  final Set<String> _syncedUids = {};

  void _triggerBackgroundSync(AuthService authService, User user) {
    if (_syncedUids.contains(user.uid)) return;
    _syncedUids.add(user.uid);
    authService.ensureProfileSynced(user).catchError((_) {
      // Allow retry on next rebuild if transient offline error occurred
      _syncedUids.remove(user.uid);
    });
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
      builder: (context, authSnapshot) {
        if (authSnapshot.connectionState == ConnectionState.waiting) {
          return const _SplashLoadingView();
        }

        final user = authSnapshot.data;
        if (user == null) {
          _syncedUids.clear();
          return const AnimatedSwitcher(
            duration: Duration(milliseconds: 300),
            child: LoginScreen(key: ValueKey('login')),
          );
        }

        _triggerBackgroundSync(authService, user);

        return StreamBuilder<UserProfile?>(
          stream: firestore.streamUserProfile(user.uid),
          builder: (context, profileSnapshot) {
            final fallback = _fallbackProfileFromAuth(user);
            final profile = profileSnapshot.data ?? fallback;

            if (!profile.isActive) {
              return _SuspendedAccountView(email: user.email ?? '');
            }

            // Ensure Google display name shows even if Firestore name is empty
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
