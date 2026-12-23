import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../core/constants/app_constants.dart';
import '../models/user_profile.dart';
import 'firestore_service.dart';

/// User-friendly authentication exception carrying a clean UI message.
class AuthFailure implements Exception {
  const AuthFailure(this.message, {this.code});

  final String message;
  final String? code;

  @override
  String toString() => message;
}

/// Real Firebase Authentication service using Firebase's official OAuth provider
/// flow for Google Sign-In on Android/iOS (`signInWithProvider`) and popup on Web.
///
/// New Google users are allowed straight into the app using their Google account
/// name, while Firestore profile & public directory docs are created reliably
/// without ever failing the sign-in itself if Firestore is slow to initialize.
class AuthService {
  AuthService({
    FirebaseAuth? auth,
    FirestoreService? firestoreService,
  })  : _auth = auth ?? FirebaseAuth.instance,
        _firestore = firestoreService ?? FirestoreService();

  final FirebaseAuth _auth;
  final FirestoreService _firestore;

  Stream<User?> get authStateChanges => _auth.authStateChanges();

  User? get currentUser => _auth.currentUser;

  Future<String?> getIdToken() async {
    final user = _auth.currentUser;
    if (user == null) return null;
    return user.getIdToken();
  }

  /// Registers a student account with email & password and atomically creates
  /// private `users/{uid}` and public chat-safe `userDirectory/{uid}` docs.
  Future<UserCredential> registerWithEmail({
    required String fullName,
    required String phone,
    required String grade,
    required String board,
    String? section,
    String? school,
    String? city,
    String? goal,
    required String email,
    required String password,
  }) async {
    try {
      final credential = await _auth.createUserWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
      final user = credential.user;
      if (user != null) {
        final cleanName = fullName.trim();
        await user.updateDisplayName(cleanName);
        final cleanPhone = phone.trim();
        final profile = UserProfile(
          uid: user.uid,
          fullName: cleanName,
          email: email.trim(),
          phone: cleanPhone,
          profileImage: user.photoURL,
          createdAt: DateTime.now(),
          lastLogin: DateTime.now(),
          role: AppConstants.defaultRole,
          accountStatus: AppConstants.defaultAccountStatus,
          grade: grade.trim(),
          board: board.trim(),
          section: section?.trim(),
          school: school?.trim(),
          city: city?.trim(),
          goal: goal?.trim(),
          profileCompleted: cleanName.length >= 2 && cleanPhone.length >= 10,
        );
        try {
          await _firestore.createUserProfile(profile);
        } catch (e) {
          debugPrint('Deferred profile sync after register: $e');
        }
      }
      return credential;
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_mapFirebaseAuthError(e), code: e.code);
    } on FirebaseException catch (e) {
      throw AuthFailure(
        e.message ?? 'Could not save your student profile. Please try again.',
        code: e.code,
      );
    }
  }

  /// Signs in an existing student with email & password.
  Future<UserCredential> signInWithEmail({
    required String email,
    required String password,
    required bool rememberLogin,
  }) async {
    try {
      if (kIsWeb) {
        await _auth.setPersistence(
          rememberLogin ? Persistence.LOCAL : Persistence.SESSION,
        );
      }
      final credential = await _auth.signInWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
      final user = credential.user;
      if (user != null) {
        // Non-fatal sync so transient Firestore latency never blocks login
        try {
          await _ensureUserProfileExists(user);
          await _firestore.touchLastLogin(user.uid);
        } catch (e) {
          debugPrint('Non-fatal profile sync error on email sign-in: $e');
        }
      }
      return credential;
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_mapFirebaseAuthError(e), code: e.code);
    }
  }

  /// Direct Google Authentication supporting both existing and brand-new users.
  /// Opens Google's official OAuth screen (with full 2-Step Verification code
  /// and "Yes, it's me" phone number-matching prompt support).
  Future<UserCredential?> signInWithGoogle() async {
    try {
      final provider = GoogleAuthProvider()
        ..addScope('email')
        ..addScope('profile')
        ..setCustomParameters({'prompt': 'select_account'});

      final UserCredential credential = kIsWeb
          ? await _auth.signInWithPopup(provider)
          : await _auth.signInWithProvider(provider);

      final user = credential.user;
      if (user != null) {
        // Never fail a valid Google sign-in if Firestore profile write hits delay
        try {
          await _ensureUserProfileExists(user);
          await _firestore.touchLastLogin(user.uid);
        } catch (e) {
          debugPrint('Non-fatal Firestore sync error on Google sign-in: $e');
        }
      }
      return credential;
    } on FirebaseAuthException catch (e) {
      if (_isCanceledError(e.code)) return null;
      throw AuthFailure(_mapFirebaseAuthError(e), code: e.code);
    } on FirebaseException catch (e) {
      if (_isCanceledError(e.code)) return null;
      throw AuthFailure(
        e.message?.isNotEmpty == true
            ? e.message!
            : 'Google sign-in could not finish. Please retry.',
        code: e.code,
      );
    } catch (e) {
      debugPrint('Unexpected Google sign-in error: $e');
      throw const AuthFailure(
        'Google sign-in could not be completed. Please check internet connection and try again.',
      );
    }
  }

  bool _isCanceledError(String code) {
    return const {
      'popup-closed-by-user',
      'cancelled-popup-request',
      'web-context-canceled',
      'canceled',
      'user-cancelled',
      'USER_CANCELLED',
    }.contains(code);
  }

  /// Sends a password reset link to the specified email address.
  Future<void> sendPasswordResetEmail(String email) async {
    try {
      await _auth.sendPasswordResetEmail(email: email.trim());
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_mapFirebaseAuthError(e), code: e.code);
    }
  }

  /// Sends an email verification link to the current signed-in user.
  Future<void> sendEmailVerification() async {
    final user = _auth.currentUser;
    if (user == null || user.emailVerified) return;
    await user.sendEmailVerification();
  }

  /// Updates the Firebase Auth display name cleanly alongside Firestore.
  Future<void> updateDisplayName(String fullName) async {
    final user = _auth.currentUser;
    if (user == null) return;
    await user.updateDisplayName(fullName.trim());
  }

  /// Signs out cleanly from Firebase Auth.
  Future<void> signOut() async {
    try {
      await _auth.signOut();
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_mapFirebaseAuthError(e), code: e.code);
    }
  }

  /// Guarantees both `users/{uid}` and public chat-safe `userDirectory/{uid}`
  /// exist for any signed-in user (including brand-new Google logins).
  Future<void> ensureProfileSynced(User user) async {
    await _ensureUserProfileExists(user);
  }

  Future<void> _ensureUserProfileExists(User user) async {
    final existing = await _firestore.fetchUserProfile(user.uid);
    final googleName = (user.displayName?.trim().isNotEmpty ?? false)
        ? user.displayName!.trim()
        : UserProfile.deriveNameFromEmail(user.email ?? '');

    if (existing != null) {
      // Also make sure older accounts are present in public chat directory
      await _firestore.syncDirectoryOnly(
        existing.copyWith(
          fullName: existing.fullName.trim().isNotEmpty
              ? existing.fullName
              : googleName,
        ),
      );
      return;
    }

    final profile = UserProfile(
      uid: user.uid,
      fullName: googleName,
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
    await _firestore.createUserProfile(profile);
  }

  String _mapFirebaseAuthError(FirebaseAuthException e) {
    return switch (e.code) {
      'invalid-email' => 'Please enter a valid email address.',
      'user-disabled' =>
        'This account has been disabled. Please contact AARTAV support.',
      'user-not-found' => 'No account was found with this email address.',
      'wrong-password' => 'Incorrect password. Please try again.',
      'invalid-credential' =>
        'The email or password you entered is incorrect.',
      'email-already-in-use' =>
        'An account already exists with this email address.',
      'weak-password' =>
        'Please choose a stronger password (at least 8 characters with letters and numbers).',
      'operation-not-allowed' =>
        'Google / Email sign-in is disabled in Firebase Console. Please enable it in Authentication.',
      'too-many-requests' =>
        'Too many attempts. Please wait a moment and try again.',
      'network-request-failed' =>
        'No internet connection. Please check your network and retry.',
      'unauthorized-domain' =>
        'This domain is not authorized in Firebase Auth settings.',
      'popup-blocked' =>
        'Your browser blocked the sign-in popup. Please allow popups and retry.',
      'account-exists-with-different-credential' =>
        'This email is already registered with a different sign-in method. Try signing in with Email & Password or Google.',
      'missing-android-pkg-name' ||
      'invalid-continue-uri' =>
        'Reset link configuration is incomplete. Please contact support.',
      _ => 'Sign-in could not be completed (${e.code}). Please try again.',
    };
  }
}
