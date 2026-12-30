import 'package:flutter/foundation.dart';

import '../../../services/auth_service.dart';
import '../../../services/firestore_service.dart';
import '../../../services/local_prefs_service.dart';

/// Coordinates authentication actions, loading states, and user feedback.
class AuthController extends ChangeNotifier {
  AuthController({
    required this._authService,
    required this._firestoreService,
    LocalPrefsService? prefsService,
  }) : _prefsService = prefsService ?? const LocalPrefsService();

  final AuthService _authService;
  final FirestoreService _firestoreService;
  final LocalPrefsService _prefsService;

  bool _isBusy = false;
  bool _isGoogleBusy = false;
  String? _errorMessage;

  bool get isBusy => _isBusy;
  bool get isGoogleBusy => _isGoogleBusy;
  bool get anyBusy => _isBusy || _isGoogleBusy;
  String? get errorMessage => _errorMessage;

  void clearError() {
    if (_errorMessage == null) return;
    _errorMessage = null;
    notifyListeners();
  }

  Future<bool> signInWithEmail({
    required String email,
    required String password,
    required bool rememberLogin,
  }) async {
    _setBusy(true);
    try {
      await _authService.signInWithEmail(
        email: email,
        password: password,
        rememberLogin: rememberLogin,
      );
      await _prefsService.saveLoginPreference(
        remember: rememberLogin,
        email: email,
      );
      return true;
    } on AuthFailure catch (e) {
      _errorMessage = e.message;
      return false;
    } catch (_) {
      _errorMessage = 'Something went wrong while signing in. Please try again.';
      return false;
    } finally {
      _setBusy(false);
    }
  }

  Future<bool> registerWithEmail({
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
    _setBusy(true);
    try {
      await _authService.registerWithEmail(
        fullName: fullName,
        phone: phone,
        grade: grade,
        board: board,
        section: section,
        school: school,
        city: city,
        goal: goal,
        email: email,
        password: password,
      );
      await _prefsService.saveLoginPreference(
        remember: true,
        email: email,
      );
      return true;
    } on AuthFailure catch (e) {
      _errorMessage = e.message;
      return false;
    } catch (_) {
      _errorMessage = 'Could not create your account. Please try again.';
      return false;
    } finally {
      _setBusy(false);
    }
  }

  Future<bool> signInWithGoogle({String? loginHint}) async {
    _isGoogleBusy = true;
    _errorMessage = null;
    notifyListeners();
    try {
      final result = await _authService.signInWithGoogle(loginHint: loginHint);
      return result != null;
    } on AuthFailure catch (e) {
      _errorMessage = e.message;
      return false;
    } catch (_) {
      _errorMessage = 'Google sign-in failed. Please try again.';
      return false;
    } finally {
      _isGoogleBusy = false;
      notifyListeners();
    }
  }

  Future<bool> sendPasswordReset(String email) async {
    _setBusy(true);
    try {
      await _authService.sendPasswordResetEmail(email);
      return true;
    } on AuthFailure catch (e) {
      _errorMessage = e.message;
      return false;
    } catch (_) {
      _errorMessage = 'Could not send reset email. Please verify your address.';
      return false;
    } finally {
      _setBusy(false);
    }
  }

  List<String> get linkedProviderIds => _authService.linkedProviderIds;

  Future<bool> sendEmailLink(String email) async {
    _setBusy(true);
    try {
      await _authService.sendSignInEmailLink(email);
      return true;
    } on AuthFailure catch (e) {
      _errorMessage = e.message;
      return false;
    } catch (_) {
      _errorMessage =
          'Could not send sign-in link right now. Please try again.';
      return false;
    } finally {
      _setBusy(false);
    }
  }

  Future<bool> completeEmailLinkSignIn({
    required String email,
    required String emailLink,
  }) async {
    _setBusy(true);
    try {
      await _authService.completeSignInWithEmailLink(
        email: email,
        emailLink: emailLink,
      );
      await _prefsService.saveLoginPreference(
        remember: true,
        email: email,
      );
      return true;
    } on AuthFailure catch (e) {
      _errorMessage = e.message;
      return false;
    } catch (_) {
      _errorMessage =
          'Could not verify the sign-in link. Please request a fresh one.';
      return false;
    } finally {
      _setBusy(false);
    }
  }

  Future<bool> linkGoogleAccount() async {
    _isGoogleBusy = true;
    _errorMessage = null;
    notifyListeners();
    try {
      await _authService.linkGoogleAccount();
      return true;
    } on AuthFailure catch (e) {
      _errorMessage = e.message;
      return false;
    } catch (_) {
      _errorMessage = 'Could not link Google to this account. Please retry.';
      return false;
    } finally {
      _isGoogleBusy = false;
      notifyListeners();
    }
  }

  Future<bool> linkEmailPasswordAccount({required String password}) async {
    _setBusy(true);
    try {
      await _authService.linkEmailPasswordAccount(password: password);
      return true;
    } on AuthFailure catch (e) {
      _errorMessage = e.message;
      return false;
    } catch (_) {
      _errorMessage =
          'Could not link Email & Password to this account. Please retry.';
      return false;
    } finally {
      _setBusy(false);
    }
  }

  Future<bool> completeProfileSetup({
    required String uid,
    required String fullName,
    required String phone,
    required String grade,
    String? track,
    String? selectedClass,
    String? trackKey,
    required String board,
    String? section,
    String? school,
    String? city,
    String? goal,
  }) async {
    _setBusy(true);
    try {
      await _authService.updateDisplayName(fullName);
      await _firestoreService.updateUserProfile(
        uid: uid,
        fullName: fullName,
        phone: phone,
        grade: grade,
        track: track,
        selectedClass: selectedClass,
        trackKey: trackKey,
        board: board,
        section: section,
        school: school,
        city: city,
        goal: goal,
        profileCompleted: true,
      );
      await _firestoreService.logActivity(
        uid: uid,
        type: 'account',
        title: 'Completed student profile',
        subtitle: '$grade · $board',
      );
      return true;
    } catch (_) {
      _errorMessage = 'Could not save your profile right now. Please retry.';
      return false;
    } finally {
      _setBusy(false);
    }
  }

  Future<void> signOut() async {
    _setBusy(true);
    try {
      await _authService.signOut();
    } on AuthFailure catch (e) {
      _errorMessage = e.message;
    } finally {
      _setBusy(false);
    }
  }

  void _setBusy(bool value) {
    _isBusy = value;
    if (value) _errorMessage = null;
    notifyListeners();
  }
}
