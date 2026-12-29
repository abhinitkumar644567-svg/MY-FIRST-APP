import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../core/constants/app_constants.dart';
import '../models/user_profile.dart';

/// Resolved capability flags for the currently signed-in account.
class AdminAccessStatus {
  const AdminAccessStatus({
    required this.normalizedEmail,
    required this.emailVerified,
    required this.isAllowlisted,
    required this.hasAdminRole,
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

  bool get isAdmin => emailVerified && (isAllowlisted || hasAdminRole);

  /// Only verified allowlisted/admin Gmail accounts may post in AARTAV Community.
  bool get canPostInCommunity => isAdmin;

  /// Only verified allowlisted/admin Gmail accounts may upload, edit, or delete
  /// Tests and CUET JSON mock tests.
  bool get canUploadTests => isAdmin;
}

/// Admin Gmail allowlist guard backed by Firestore `admins/{normalizedEmail}`
/// with a cached read and fallback check on `users/{uid}.role == 'admin'`.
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
    Duration cacheTtl = const Duration(minutes: 5),
  })  : _authOverride = auth,
        _firestoreOverride = firestore,
        _allowlistChecker = allowlistChecker,
        _roleAdminChecker = roleAdminChecker,
        _emailProvider = emailProvider,
        _emailVerifiedProvider = emailVerifiedProvider,
        _cacheTtl = cacheTtl;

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
  final Duration _cacheTtl;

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

  /// Clears cached lookups (useful on logout or unit tests).
  void clearCache() => _cache.clear();

  /// Resolves `canPostInCommunity` and `canUploadTests` for the signed-in user.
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

    if (normalizedEmail.isEmpty || !emailVerified) {
      return AdminAccessStatus(
        normalizedEmail: normalizedEmail,
        emailVerified: emailVerified,
        isAllowlisted: false,
        hasAdminRole: false,
      );
    }

    final cacheKey = '$uid|$normalizedEmail';
    final cached = _cache[cacheKey];
    if (!forceRefresh &&
        cached != null &&
        DateTime.now().difference(cached.checkedAt) < _cacheTtl) {
      return cached.status;
    }

    var isAllowlisted = false;
    var hasAdminRole = false;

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
              .timeout(const Duration(seconds: 4));
          isAllowlisted = snap.exists;
        }
      }
    } catch (_) {
      // Fail closed on network/permission errors (fallback check runs next).
      isAllowlisted = false;
    }

    // 2. Fallback check: `users/{uid}.role == 'admin'`.
    if (!isAllowlisted) {
      if (profile != null && profile.role.trim().toLowerCase() == 'admin') {
        hasAdminRole = true;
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
                  .timeout(const Duration(seconds: 4));
              final role = (snap.data()?['role'] as String?)?.trim().toLowerCase();
              hasAdminRole = role == 'admin';
            }
          }
        } catch (_) {
          hasAdminRole = false;
        }
      }
    }

    final status = AdminAccessStatus(
      normalizedEmail: normalizedEmail,
      emailVerified: emailVerified,
      isAllowlisted: isAllowlisted,
      hasAdminRole: hasAdminRole,
    );
    _cache[cacheKey] = _CachedAdminResult(status: status, checkedAt: DateTime.now());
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
