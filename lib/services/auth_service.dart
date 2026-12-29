import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../core/constants/app_constants.dart';
import '../models/user_profile.dart';
import 'admin_access_service.dart';
import 'firestore_service.dart';
import 'local_prefs_service.dart';

/// User-friendly authentication exception carrying a clean UI message.
class AuthFailure implements Exception {
  const AuthFailure(this.message, {this.code});

  final String message;
  final String? code;

  @override
  String toString() => message;
}

/// High-speed Firebase Authentication service with:
/// - Official Google OAuth flow (`signInWithProvider` on Android/iOS, popup on Web)
/// - Zero blocking Firestore waterfalls on login / Google Sign-In
/// - Cached ID token with silent background refresh
/// - Local verified profile caching for instant cold-start hydration
class AuthService {
  AuthService({
    FirebaseAuth? auth,
    FirestoreService? firestoreService,
    LocalPrefsService? prefsService,
  })  : _auth = auth ?? FirebaseAuth.instance,
        _firestore = firestoreService ?? FirestoreService(),
        _prefs = prefsService ?? const LocalPrefsService();

  final FirebaseAuth _auth;
  final FirestoreService _firestore;
  final LocalPrefsService _prefs;

  String? _cachedIdToken;
  DateTime? _cachedTokenAt;
  String? _cachedTokenUid;
  Future<String?>? _inFlightTokenRefresh;
  Future<void> Function(String uid)? _onBeforeSignOut;

  /// Optional callback invoked before Firebase Auth signs out (used to
  /// detach the device's FCM token from `users/{uid}.fcmTokens`).
  void setBeforeSignOut(Future<void> Function(String uid)? callback) {
    _onBeforeSignOut = callback;
  }

  Stream<User?> get authStateChanges => _auth.authStateChanges();

  User? get currentUser => _auth.currentUser;

  /// Returns a cached ID token immediately when fresh (< 45 min), or refreshes
  /// silently in the background / coalesces concurrent requests.
  Future<String?> getIdToken({bool forceRefresh = false}) async {
    final user = _auth.currentUser;
    if (user == null) {
      _clearTokenCache();
      return null;
    }

    final now = DateTime.now();
    final isFresh = !forceRefresh &&
        _cachedIdToken != null &&
        _cachedTokenUid == user.uid &&
        _cachedTokenAt != null &&
        now.difference(_cachedTokenAt!).inMinutes < 45;

    if (isFresh) return _cachedIdToken;

    final existing = _inFlightTokenRefresh;
    if (existing != null && !forceRefresh) return existing;

    final future = user.getIdToken(forceRefresh).then((token) {
      if (token != null && token.isNotEmpty) {
        _cachedIdToken = token;
        _cachedTokenUid = user.uid;
        _cachedTokenAt = DateTime.now();
      }
      return token;
    }).catchError((Object e) {
      debugPrint('Silent token refresh skipped: $e');
      return _cachedIdToken;
    }).whenComplete(() {
      _inFlightTokenRefresh = null;
    });

    _inFlightTokenRefresh = future;
    return future;
  }

  /// Triggers a non-blocking token refresh after cold launch / resume.
  void warmUpTokenInBackground() {
    if (_auth.currentUser == null) return;
    unawaited(getIdToken());
  }

  void _clearTokenCache() {
    _cachedIdToken = null;
    _cachedTokenAt = null;
    _cachedTokenUid = null;
  }

  /// Registers a student account with email & password and writes both private
  /// `users/{uid}` and public `userDirectory/{uid}` docs without hanging login.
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
        // Cache immediately for instant UI display
        unawaited(_prefs.saveCachedProfile(profile));
        // Run displayName + Firestore write in parallel so registration feels snappy
        unawaited(
          Future.wait<void>([
            user.updateDisplayName(cleanName).catchError((Object e) {
              debugPrint('Non-fatal displayName update error: $e');
            }),
            _firestore.createUserProfile(profile).catchError((Object e) {
              debugPrint('Deferred profile sync after register: $e');
            }),
          ]),
        );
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

  /// Signs in with email & password. Post-login Firestore sync runs in the
  /// background so login transitions to Home instantly!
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
        warmUpTokenInBackground();
        unawaited(_syncInBackground(user));
      }
      return credential;
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_mapFirebaseAuthError(e), code: e.code);
    }
  }

  /// Direct Google Authentication supporting both existing and brand-new users.
  /// Never blocks UI routing on Firestore reads/writes.
  /// Always uses `prompt: select_account` (without `login_hint`) so all
  /// Google/Gmail accounts on the device appear in the picker after logout.
  Future<UserCredential?> signInWithGoogle({String? loginHint}) async {
    try {
      final provider = GoogleAuthProvider()
        ..addScope('email')
        ..addScope('profile')
        ..setCustomParameters(const {'prompt': 'select_account'});

      final UserCredential credential = kIsWeb
          ? await _auth.signInWithPopup(provider)
          : await _auth.signInWithProvider(provider);

      final user = credential.user;
      if (user != null) {
        final email = user.email?.trim() ?? '';
        if (email.isNotEmpty) {
          unawaited(_persistHintIfRemembered(email));
        }
        warmUpTokenInBackground();
        unawaited(_syncInBackground(user));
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
        'Google sign-in could not be completed. Please check your internet connection and try again.',
      );
    }
  }

  Future<void> _persistHintIfRemembered(String email) async {
    try {
      if (await _prefs.getRememberLogin()) {
        await _prefs.saveLoginPreference(remember: true, email: email);
      }
    } catch (_) {}
  }

  Future<void> _syncInBackground(User user) async {
    try {
      await _ensureUserProfileExists(user);
      await _firestore.touchLastLogin(user.uid);
    } catch (e) {
      debugPrint('Non-fatal background profile sync error: $e');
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

  /// Sends a passwordless Firebase Email Sign-In Link (server-verified OTP link
  /// — zero hardcoded SMTP/API keys and never verified solely on the client).
  Future<void> sendSignInEmailLink(String email) async {
    final cleanEmail = email.trim();
    final recentSends = await _prefs.getEmailLinkSendsLastHour();
    if (recentSends >= 5) {
      throw const AuthFailure(
        'Too many sign-in links requested. Please wait up to an hour and try again.',
        code: 'rate-limit-local',
      );
    }
    try {
      final settings = ActionCodeSettings(
        url: 'https://planning-with-ai-a815d.firebaseapp.com/login',
        handleCodeInApp: true,
        androidPackageName: 'com.ntps.studyhub.ntps_study_hub',
        androidInstallApp: true,
        androidMinimumVersion: '24',
      );
      await _auth.sendSignInLinkToEmail(
        email: cleanEmail,
        actionCodeSettings: settings,
      );
      await _prefs.savePendingEmailLink(email: cleanEmail);
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_mapFirebaseAuthError(e), code: e.code);
    }
  }

  /// Completes sign-in using a Firebase Email Link (from deep link or pasted URL)
  /// with 15-minute client expiry UX check + full Firebase server validation.
  Future<UserCredential> completeSignInWithEmailLink({
    required String email,
    required String emailLink,
  }) async {
    final pending = await _prefs.getPendingEmailLink();
    if (pending.sentAt != null &&
        DateTime.now().difference(pending.sentAt!).inMinutes >= 15) {
      await _prefs.clearPendingEmailLink();
      throw const AuthFailure(
        'This sign-in link has expired (15-minute window). Please request a new link.',
        code: 'expired-action-code',
      );
    }
    if (!_auth.isSignInWithEmailLink(emailLink.trim())) {
      throw const AuthFailure(
        'That does not look like a valid Firebase sign-in link. Paste the complete link from your email.',
        code: 'invalid-action-code',
      );
    }
    try {
      final credential = await _auth.signInWithEmailLink(
        email: email.trim(),
        emailLink: emailLink.trim(),
      );
      await _prefs.clearPendingEmailLink();
      final user = credential.user;
      if (user != null) {
        warmUpTokenInBackground();
        unawaited(_syncInBackground(user));
      }
      return credential;
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_mapFirebaseAuthError(e), code: e.code);
    }
  }

  /// Returns provider IDs currently linked to the signed-in Firebase UID
  /// (e.g. `['password', 'google.com']`).
  List<String> get linkedProviderIds {
    final user = _auth.currentUser;
    if (user == null) return const [];
    return user.providerData.map((p) => p.providerId).toList();
  }

  /// Safely links Google Sign-In to the CURRENT signed-in UID so the existing
  /// `users/{uid}` Firestore profile is preserved without creating a duplicate.
  Future<void> linkGoogleAccount() async {
    final user = _auth.currentUser;
    if (user == null) {
      throw const AuthFailure('Please sign in first to link Google.');
    }
    if (linkedProviderIds.contains('google.com')) return;
    try {
      final provider = GoogleAuthProvider()
        ..addScope('email')
        ..addScope('profile')
        ..setCustomParameters({'prompt': 'select_account'});
      if (kIsWeb) {
        await user.linkWithPopup(provider);
      } else {
        await user.linkWithProvider(provider);
      }
      await user.reload();
    } on FirebaseAuthException catch (e) {
      if (_isCanceledError(e.code)) return;
      throw AuthFailure(_mapFirebaseAuthError(e), code: e.code);
    }
  }

  /// Safely links Email/Password sign-in to the CURRENT Google-authenticated UID
  /// so the student can sign in with either method using the exact same UID.
  Future<void> linkEmailPasswordAccount({
    required String password,
  }) async {
    final user = _auth.currentUser;
    final email = user?.email?.trim() ?? '';
    if (user == null || email.isEmpty) {
      throw const AuthFailure('No verified email found on this account.');
    }
    if (linkedProviderIds.contains('password')) return;
    try {
      final cred = EmailAuthProvider.credential(
        email: email,
        password: password,
      );
      await user.linkWithCredential(cred);
      await user.reload();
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

  /// Signs out cleanly and wipes in-memory token + cached profile.
  Future<void> signOut() async {
    final uid = _auth.currentUser?.uid;
    _clearTokenCache();
    AdminAccessService.instance.clearCache();
    if (uid != null && _onBeforeSignOut != null) {
      try {
        await _onBeforeSignOut!(uid).timeout(const Duration(seconds: 3));
      } catch (e) {
        debugPrint('Non-fatal pre-sign-out hook skipped: $e');
      }
    }
    try {
      await _auth.signOut();
      if (uid != null) {
        unawaited(_prefs.clearCachedProfile(uid));
      }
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
      unawaited(_prefs.saveCachedProfile(existing));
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
    unawaited(_prefs.saveCachedProfile(profile));
  }

  String _mapFirebaseAuthError(FirebaseAuthException e) {
    switch (e.code) {
      case 'invalid-email':
        return 'Please enter a valid email address.';
      case 'user-disabled':
        return 'This account has been disabled. Contact AARTAV support.';
      case 'user-not-found':
      case 'invalid-credential':
      case 'wrong-password':
        return 'Incorrect email or password. Please double-check and try again.';
      case 'email-already-in-use':
        return 'An account already exists for this email. Try signing in instead.';
      case 'weak-password':
        return 'Please choose a stronger password (at least 6 characters).';
      case 'network-request-failed':
        return 'No internet connection detected. Check your network and retry.';
      case 'too-many-requests':
        return 'Too many attempts. Please wait a moment and try again.';
      case 'operation-not-allowed':
        return 'This sign-in method is not enabled in Firebase Authentication yet.';
      case 'account-exists-with-different-credential':
        return 'This email already uses another sign-in method. Sign in with your original method (or Forgot Password -> Email Link), then link both under Profile -> Linked Sign-In Methods.';
      case 'internal-error':
        return 'Google sign-in encountered a temporary error. Please retry.';
      default:
        return e.message?.isNotEmpty == true
            ? '${e.message!} (${e.code})'
            : 'Authentication could not be completed (${e.code}). Please try again.';
    }
  }
}
