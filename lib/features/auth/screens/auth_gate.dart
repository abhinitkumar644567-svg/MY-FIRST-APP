import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/widgets/glass_surface.dart';
import '../../../core/widgets/ntps_logo.dart';
import '../../../models/user_profile.dart';
import '../../../services/auth_service.dart';
import '../../../services/firestore_service.dart';
import '../../home/screens/main_shell_screen.dart';
import 'login_screen.dart';
import 'profile_setup_screen.dart';

/// Listens to Firebase `authStateChanges()` and Firestore `users/{uid}` to
/// route seamlessly between Login, Profile Setup, and the Home Shell.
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
          return AnimatedSwitcher(
            duration: const Duration(milliseconds: 300),
            child: const LoginScreen(key: ValueKey('login')),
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
              NtpsLogo(size: 64),
              SizedBox(height: 22),
              SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2.2),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
