import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import '../firebase_options.dart';

/// Handles Firebase Core initialization with safe diagnostic reporting.
class FirebaseService {
  FirebaseService._();

  static bool _isInitialized = false;
  static bool _isConfigured = false;
  static String? _errorMessage;

  static bool get isInitialized => _isInitialized;
  static bool get isConfigured => _isConfigured;
  static String? get errorMessage => _errorMessage;

  static Future<bool> initialize() async {
    if (_isInitialized) return true;

    if (!DefaultFirebaseOptions.isConfigured) {
      _isConfigured = false;
      _errorMessage =
          'Firebase is not yet linked to a project. Run `flutterfire configure` '
          'to generate lib/firebase_options.dart with your project keys.';
      return false;
    }

    _isConfigured = true;
    try {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
      _isInitialized = true;
      _errorMessage = null;
      return true;
    } catch (e, stack) {
      _isInitialized = false;
      _errorMessage = 'Could not initialize Firebase: $e';
      debugPrint('Firebase initialization error: $e\n$stack');
      return false;
    }
  }
}
