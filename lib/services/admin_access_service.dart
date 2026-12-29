import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../core/constants/app_constants.dart';
import '../models/user_profile.dart';

/// Resolved capability flags and diagnostics for the currently signed-in account.
class AdminAccessStatus {
  const AdminAccessStatus({
    required this.normalizedEmail,
    required this.emailVerified,
    required this.isAllowlisted,
    required this.hasAdminRole,
    this.errorCode,
    this.diagnosticMessage,
  });

  static const AdminAccessStatus denied = AdminAccessStatus(
    normalizedEmail: '',
    emailVerified: false,
    isAllowlisted: false,
    hasAdminRole: false,
  );

  final String normalizedEmail;
  final bool emailVerified;
  final bool isAllowlisted;
  final bool hasAdminRole;
  final String? errorCode;
  final String? diagnosticMessage;

  bool get isAdmin => emailVerified && (isAllowlisted || hasAdminRole);
  bool get hasError => errorCode != null;

  /// Only verified allowlisted/admin Gmail accounts may post in AARTAV Community.
  bool get canPostInCommunity => isAdmin;

  /// Only verified allowlisted/admin Gmail accounts may upload, edit, or delete
  /// Tests and CUET JSON mock tests.
  bool get canUploadTests => isAdmin;
}

/// Admin Gmail allowlist guard backed by Firestore `admins/{normalizedEmail}`
/// with a smart cache (positive 5m, negative 15s, never caches errors),
/// stale `emailVerified` reload recovery, and fallback check on
/// `users/{uid}.role == 'admin'`.
///
/// Always requires a normalized non-empty email AND `emailVerified == true`.
class AdminAccessService {
  AdminAccessService({
    FirebaseAuth? auth,
    FirebaseFirestore? firestore,
    Future<bool> Function(String normalizedEmail)? allowlistChecker,
    Future<bool> Function(String uid)? roleAdminChecker,
    String? Function()? emailProvider,
    bool Function()? emailVerifiedProvider,
    Duration positiveCacheTtl = const Duration(minutes: 5),
    Duration negativeCacheTtl = const Duration(seconds: 15),
  })  : _authOverride = auth,
        _firestoreOverride = firestore,
        _allowlistChecker = allowlistChecker,
        _roleAdminChecker = roleAdminChecker,
        _emailProvider = emailProvider,
        _emailVerifiedProvider = emailVerifiedProvider,
        _positiveCacheTtl = positiveCacheTtl,
        _negativeCacheTtl = negativeCacheTtl;

  static final AdminAccessService instance = AdminAccessService();

  static const String adminsCollection = 'admins';
  static const String communityRestrictedMessageHi =
      'केवल अधिकृत एडमिन (Admin) ही AARTAV Community में संदेश भेज सकते हैं।';
  static const String testUploadRestrictedMessageHi =
      'टेस्ट JSON अपलोड, संपादन या हटाने की अनुमति केवल अधिकृत एडमिन (Admin) को है।';

  final FirebaseAuth? _authOverride;
  final FirebaseFirestore? _firestoreOverride;
  final Future<bool> Function(String normalizedEmail)? _allowlistChecker;
  final Future<bool> Function(String uid)? _roleAdminChecker;
  final String? Function()? _emailProvider;
  final bool Function()? _emailVerifiedProvider;
  final Duration _positiveCacheTtl;
  final Duration _negativeCacheTtl;

  final Map<String, _CachedAdminResult> _cache = {};

  static String normalizeEmail(String? rawEmail) =>
      (rawEmail ?? '').trim().toLowerCase();

  FirebaseAuth? get _auth {
    if (AppConstants.deferAuth) return null;
    try {
      return _authOverride ?? FirebaseAuth.instance;
    } catch (_) {
      return null;
    }
  }

  FirebaseFirestore? get _firestore {
    if (AppConstants.deferAuth) return null;
    try {
      return _firestoreOverride ?? FirebaseFirestore.instance;
    } catch (_) {
      return null;
    }
  }

  /// Clears cached lookups (useful on logout, retry, or unit tests).
  void clearCache() => _cache.clear();

  /// Resolves `canPostInCommunity`, `canUploadTests`, and clear diagnostics
  /// for the signed-in user.
  Future<AdminAccessStatus> resolveAccess({
    UserProfile? profile,
    String? emailOverride,
    bool? emailVerifiedOverride,
    String? uidOverride,
    bool forceRefresh = false,
  }) async {
    User? currentUser;
    if ((emailOverride == null && _emailProvider == null) ||
        (emailVerifiedOverride == null && _emailVerifiedProvider == null) ||
        uidOverride == null) {
      currentUser = _auth?.currentUser;
    }

    // If FirebaseAuth reports unverified locally, reload once on refresh or
    // initial check so newly verified admin Gmails are not falsely locked out.
    if (emailVerifiedOverride == null &&
        _emailVerifiedProvider == null &&
        currentUser != null &&
        !currentUser.emailVerified) {
      try {
        await currentUser.reload().timeout(const Duration(seconds: 3));
        currentUser = _auth?.currentUser ?? currentUser;
      } catch (_) {}
    }

    final uid = (uidOverride ?? currentUser?.uid ?? profile?.uid ?? '').trim();
    final rawEmail = emailOverride ??
        _emailProvider?.call() ??
        currentUser?.email ??
        profile?.email;
    final normalizedEmail = normalizeEmail(rawEmail);
    final emailVerified = emailVerifiedOverride ??
        _emailVerifiedProvider?.call() ??
        currentUser?.emailVerified ??
        false;

    if (normalizedEmail.isEmpty) {
      return const AdminAccessStatus(
        normalizedEmail: '',
        emailVerified: false,
        isAllowlisted: false,
        hasAdminRole: false,
        errorCode: 'missing-email',
        diagnosticMessage:
            'No Gmail address found on this session. Sign out and sign in again with your verified admin Gmail.',
      );
    }

    if (!emailVerified) {
      return AdminAccessStatus(
        normalizedEmail: normalizedEmail,
        emailVerified: false,
        isAllowlisted: false,
        hasAdminRole: false,
        errorCode: 'email-unverified',
        diagnosticMessage:
            'Verify $normalizedEmail first, then tap Retry to unlock admin controls.',
      );
    }

    final cacheKey = '$uid|$normalizedEmail';
    final cached = _cache[cacheKey];
    if (!forceRefresh && cached != null) {
      final ttl = cached.status.isAdmin ? _positiveCacheTtl : _negativeCacheTtl;
      if (DateTime.now().difference(cached.checkedAt) < ttl) {
        return cached.status;
      }
    }

    var isAllowlisted = false;
    var hasAdminRole = false;
    String? errorCode;
    String? diagnosticMessage;

    // 1. Primary check: Firestore `admins/{normalizedEmail}` allowlist doc.
    try {
      if (_allowlistChecker != null) {
        isAllowlisted = await _allowlistChecker(normalizedEmail);
      } else {
        final db = _firestore;
        if (db != null) {
          final snap = await db
              .collection(adminsCollection)
              .doc(normalizedEmail)
              .get()
              .timeout(const Duration(seconds: 5));
          if (snap.exists) {
            final data = snap.data();
            // Respect explicit active: false flag while keeping legacy empty docs valid.
            isAllowlisted = data == null || data['active'] != false;
          }
        }
      }
    } on FirebaseException catch (e) {
      errorCode = e.code;
      diagnosticMessage = e.code == 'permission-denied'
          ? 'Admin check blocked by Firestore rules for $normalizedEmail. Ensure rules are deployed and your Gmail is verified.'
          : 'Could not verify admin access right now (${e.code}). Check connection and tap Retry.';
      isAllowlisted = false;
    } catch (_) {
      errorCode = 'unavailable';
      diagnosticMessage =
          'Could not reach Firestore to verify admin access. Check internet and tap Retry.';
      isAllowlisted = false;
    }

    // 2. Fallback check: `users/{uid}.role == 'admin'`.
    if (!isAllowlisted) {
      if (profile != null && profile.role.trim().toLowerCase() == 'admin') {
        hasAdminRole = true;
        errorCode = null;
        diagnosticMessage = null;
      } else if (uid.isNotEmpty) {
        try {
          if (_roleAdminChecker != null) {
            hasAdminRole = await _roleAdminChecker(uid);
          } else {
            final db = _firestore;
            if (db != null) {
              final snap = await db
                  .collection(AppConstants.usersCollection)
                  .doc(uid)
                  .get()
                  .timeout(const Duration(seconds: 5));
              final role =
                  (snap.data()?['role'] as String?)?.trim().toLowerCase();
              hasAdminRole = role == 'admin';
            }
          }
          if (hasAdminRole) {
            errorCode = null;
            diagnosticMessage = null;
          }
        } on FirebaseException catch (e) {
          errorCode ??= e.code;
          diagnosticMessage ??=
              'Unable to confirm admin role (${e.code}). Tap Retry or request admin access.';
          hasAdminRole = false;
        } catch (_) {
          errorCode ??= 'unavailable';
          diagnosticMessage ??=
              'Could not verify admin role right now. Check connection and tap Retry.';
          hasAdminRole = false;
        }
      }
    }

    final status = AdminAccessStatus(
      normalizedEmail: normalizedEmail,
      emailVerified: emailVerified,
      isAllowlisted: isAllowlisted,
      hasAdminRole: hasAdminRole,
      errorCode: errorCode,
      diagnosticMessage: diagnosticMessage,
    );

    // NEVER cache transient/permission errors so a valid admin is never locked out.
    if (!status.hasError) {
      _cache[cacheKey] =
          _CachedAdminResult(status: status, checkedAt: DateTime.now());
    }
    return status;
  }

  /// Convenience helper matching the required capability name.
  Future<bool> canPostInCommunity({
    UserProfile? profile,
    String? emailOverride,
    bool? emailVerifiedOverride,
    String? uidOverride,
    bool forceRefresh = false,
  }) async {
    final status = await resolveAccess(
      profile: profile,
      emailOverride: emailOverride,
      emailVerifiedOverride: emailVerifiedOverride,
      uidOverride: uidOverride,
      forceRefresh: forceRefresh,
    );
    return status.canPostInCommunity;
  }

  /// Convenience helper matching the required capability name.
  Future<bool> canUploadTests({
    UserProfile? profile,
    String? emailOverride,
    bool? emailVerifiedOverride,
    String? uidOverride,
    bool forceRefresh = false,
  }) async {
    final status = await resolveAccess(
      profile: profile,
      emailOverride: emailOverride,
      emailVerifiedOverride: emailVerifiedOverride,
      uidOverride: uidOverride,
      forceRefresh: forceRefresh,
    );
    return status.canUploadTests;
  }

  @visibleForTesting
  int get cacheSize => _cache.length;
}

class _CachedAdminResult {
  const _CachedAdminResult({
    required this.status,
    required this.checkedAt,
  });

  final AdminAccessStatus status;
  final DateTime checkedAt;
}
