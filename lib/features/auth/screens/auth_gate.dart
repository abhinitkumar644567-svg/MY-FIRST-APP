import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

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
import 'profile_setup_screen.dart';

/// Strict Firebase authentication & profile gate.
/// 1. Unauthenticated -> LoginScreen
/// 2. Account suspended/disabled -> Blocked status screen
/// 3. Incomplete profile (missing name/phone/class) -> ProfileSetupScreen
/// 4. Complete active profile -> MainShellScreen
class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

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
          return const AnimatedSwitcher(
            duration: Duration(milliseconds: 300),
            child: LoginScreen(key: ValueKey('login')),
          );
        }

        return StreamBuilder<UserProfile?>(
          stream: firestore.streamUserProfile(user.uid),
          builder: (context, profileSnapshot) {
            if (profileSnapshot.connectionState == ConnectionState.waiting) {
              return const _SplashLoadingView();
            }

            if (profileSnapshot.hasError) {
              return ProfileSetupScreen(
                uid: user.uid,
                fallbackName: user.displayName ?? '',
                email: user.email ?? '',
              );
            }

            final profile = profileSnapshot.data;
            if (profile != null && !profile.isActive) {
              return _SuspendedAccountView(email: user.email ?? '');
            }

            if (profile == null || !profile.isComplete) {
              return ProfileSetupScreen(
                key: ValueKey('setup_${user.uid}'),
                uid: user.uid,
                initialProfile: profile,
                fallbackName: user.displayName ?? '',
                email: user.email ?? '',
              );
            }

            return MainShellScreen(
              key: ValueKey('shell_${user.uid}'),
              userProfile: profile,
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
              AartavWordmark(fontSize: 24),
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
