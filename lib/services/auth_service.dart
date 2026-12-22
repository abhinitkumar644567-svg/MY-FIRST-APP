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
/// Using `signInWithProvider(GoogleAuthProvider())` eliminates Credential Manager
/// / `ApiException: 10` SHA-1 mismatch crashes across debug/CI builds and natively
/// supports Google 2-Step Verification (OTP codes, passkeys, and "Yes, it's me"
/// number-matching prompts on the user's phone).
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
        await _firestore.createUserProfile(profile);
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
        await _ensureUserProfileExists(user);
        await _firestore.touchLastLogin(user.uid);
      }
      return credential;
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_mapFirebaseAuthError(e), code: e.code);
    }
  }

  /// Official Firebase Google OAuth flow supporting full 2-Step Verification
  /// (OTP codes, passkeys, and "Yes, it's me" number-matching prompts) with
  /// zero Credential Manager SHA-1 / `ApiException: 10` errors.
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
        await _ensureUserProfileExists(user);
        await _firestore.touchLastLogin(user.uid);
      }
      return credential;
    } on FirebaseAuthException catch (e) {
      if (e.code == 'popup-closed-by-user' ||
          e.code == 'cancelled-popup-request' ||
          e.code == 'web-context-canceled' ||
          e.code == 'canceled' ||
          e.code == 'user-cancelled') {
        return null;
      }
      throw AuthFailure(_mapFirebaseAuthError(e), code: e.code);
    } catch (_) {
      throw const AuthFailure(
        'Google sign-in could not be completed right now. Please check your internet connection and try again.',
      );
    }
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

  Future<void> _ensureUserProfileExists(User user) async {
    final existing = await _firestore.fetchUserProfile(user.uid);
    if (existing != null) return;

    final profile = UserProfile(
      uid: user.uid,
      fullName: (user.displayName?.trim().isNotEmpty ?? false)
          ? user.displayName!.trim()
          : '',
      email: user.email ?? '',
      phone: user.phoneNumber,
      profileImage: user.photoURL,
      createdAt: DateTime.now(),
      lastLogin: DateTime.now(),
      role: AppConstants.defaultRole,
      accountStatus: AppConstants.defaultAccountStatus,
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
        'This sign-in method is not enabled yet in Firebase Authentication.',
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
      _ => 'Sign-in could not be completed. Please try again in a moment.',
    };
  }
}
