// Generated from Firebase project `planning-with-ai-a815d` (MY FIRST APP).
// Contains public client identifiers for Android and Web Firebase apps.

import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) return web;
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      default:
        throw UnsupportedError(
          'DefaultFirebaseOptions are configured for Android and Web on '
          'project planning-with-ai-a815d. Register this platform in Firebase '
          'Console or run `flutterfire configure` to add it.',
        );
    }
  }

  /// Returns true when real Firebase credentials are present for this platform.
  static bool get isConfigured {
    try {
      final opts = currentPlatform;
      return opts.apiKey.isNotEmpty &&
          opts.projectId.isNotEmpty &&
          opts.appId.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyDrTiK60Jwv47xHtvi7UFaRESeczMxy9V4',
    appId: '1:980773868063:web:7d5f2d1581fe4556e7fb2a',
    messagingSenderId: '980773868063',
    projectId: 'planning-with-ai-a815d',
    authDomain: 'planning-with-ai-a815d.firebaseapp.com',
    storageBucket: 'planning-with-ai-a815d.firebasestorage.app',
  );

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyDb_hz0FLZ0lM4tRJoKtVVZdgWTGGeat9E',
    appId: '1:980773868063:android:dda4a9d4c6696dcae7fb2a',
    messagingSenderId: '980773868063',
    projectId: 'planning-with-ai-a815d',
    storageBucket: 'planning-with-ai-a815d.firebasestorage.app',
  );
}
