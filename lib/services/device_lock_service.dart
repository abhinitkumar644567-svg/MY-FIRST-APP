import 'package:flutter/foundation.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Optional local device unlock (fingerprint / face / PIN / pattern / passcode)
/// on app resume AFTER Firebase Auth sign-in.
/// Firebase Auth always remains the sole true identity provider.
class DeviceLockService {
  DeviceLockService({LocalAuthentication? localAuth})
      : _auth = localAuth ?? LocalAuthentication();

  static const String _enabledKey = 'aartav_device_lock_enabled';
  final LocalAuthentication _auth;

  Future<bool> isEnabled() async {
    if (kIsWeb) return false;
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_enabledKey) ?? false;
  }

  Future<void> setEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_enabledKey, enabled);
  }

  Future<bool> isDeviceSupported() async {
    if (kIsWeb) return false;
    try {
      return await _auth.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  /// Prompts native biometric or device passcode verification.
  /// Returns `true` if unlocked or if device has no lock enrolled / unsupported.
  Future<bool> authenticate({
    String reason = 'Unlock AARTAV to continue',
  }) async {
    if (kIsWeb) return true;
    try {
      final supported = await _auth.isDeviceSupported();
      if (!supported) return true;
      return await _auth.authenticate(
        localizedReason: reason,
        biometricOnly: false,
        persistAcrossBackgrounding: true,
      );
    } on LocalAuthException catch (e) {
      debugPrint('Device unlock canceled/failed: ${e.code}');
      return false;
    } catch (e) {
      debugPrint('Device unlock unavailable: $e');
      return false;
    }
  }
}
