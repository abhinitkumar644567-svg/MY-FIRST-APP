import 'dart:async';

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
    this.canPostFlag = true,
    this.canUploadFlag = true,
    this.matchedDocPath,
    this.errorCode,
    this.diagnosticMessage,
  });

  static const AdminAccessStatus denied = AdminAccessStatus(
    normalizedEmail: '',
    emailVerified: false,
    isAllowlisted: false,
    hasAdminRole: false,
    canPostFlag: false,
    canUploadFlag: false,
  );

  final String normalizedEmail;
  final bool emailVerified;
  final bool isAllowlisted;
  final bool hasAdminRole;
  final bool canPostFlag;
  final bool canUploadFlag;
  final String? matchedDocPath;
  final String? errorCode;
  final String? diagnosticMessage;

  bool get isAdmin => emailVerified && (isAllowlisted || hasAdminRole);
  bool get hasError => errorCode != null;

  /// Only authorized admin Gmail accounts may post in AARTAV Community.
  bool get canPostInCommunity => isAdmin && canPostFlag;

  /// Only authorized admin Gmail accounts may upload, edit, or delete
  /// Tests and CUET JSON mock tests.
  bool get canUploadTests => isAdmin && canUploadFlag;
}

/// Real-time reactive admin permission provider bound to:
/// - `FirebaseAuth.instance.authStateChanges()`
/// - Live `admins/{normalizedEmail}` document `snapshots()`
/// - Fallback live query `admins` where `email == normalizedEmail` and `active == true`
/// - Live `users/{uid}` document `snapshots()` (`role == 'admin'`)
/// - Auth custom claim `admin == true`
///
/// Automatically clears stale role state and re-subscribes on every
/// sign-in, sign-out, or account switch — zero force-restart required.
class AdminRoleProvider extends ChangeNotifier {
  AdminRoleProvider({
    FirebaseAuth? auth,
    FirebaseFirestore? firestore,
    bool autoBind = true,
  })  : _authOverride = auth,
        _firestoreOverride = firestore {
    if (autoBind && !AppConstants.deferAuth) {
      bind();
    }
  }

  final FirebaseAuth? _authOverride;
  final FirebaseFirestore? _firestoreOverride;

  StreamSubscription<User?>? _authSub;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _adminDocSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _adminQuerySub;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _userDocSub;

  String? _activeUid;
  String _normalizedEmail = '';
  bool _emailVerified = false;
  bool _hasCustomClaimAdmin = false;
  bool _adminDocMatched = false;
  bool _adminDocCanPost = true;
  bool _adminDocCanUpload = true;
  String? _adminDocPath;
  bool _adminQueryMatched = false;
  bool _adminQueryCanPost = true;
  bool _adminQueryCanUpload = true;
  String? _adminQueryDocPath;
  bool _userRoleAdmin = false;
  bool _isChecking = false;
  bool _bound = false;
  bool _disposed = false;

  bool get isChecking => _isChecking;
  String get activeUid => _activeUid ?? '';
  String get normalizedEmail => _normalizedEmail;
  String? get matchedDocPath => _adminDocPath ?? _adminQueryDocPath;

  bool get isAdmin =>
      _activeUid != null &&
      (_hasCustomClaimAdmin ||
          _adminDocMatched ||
          _adminQueryMatched ||
          _userRoleAdmin);

  bool get canPostInCommunity {
    if (!isAdmin) return false;
    if (_adminDocMatched) return _adminDocCanPost;
    if (_adminQueryMatched) return _adminQueryCanPost;
    return true;
  }

  bool get canUploadTests {
    if (!isAdmin) return false;
    if (_adminDocMatched) return _adminDocCanUpload;
    if (_adminQueryMatched) return _adminQueryCanUpload;
    return true;
  }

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

  /// Starts listening to `authStateChanges()` and syncs `admins` in real time.
  void bind() {
    if (_bound || _disposed) return;
    final auth = _auth;
    if (auth == null) return;
    _bound = true;

    _handleAuthUser(auth.currentUser);
    _authSub = auth.authStateChanges().listen(_handleAuthUser);
  }

  /// Forces an immediate reset & re-subscription (e.g., after token refresh).
  void refresh() {
    if (_disposed) return;
    final user = _auth?.currentUser;
    _activeUid = null;
    _handleAuthUser(user);
  }

  /// Clears all cached admin flags and cancels live Firestore listeners.
  void reset() {
    _cancelFirestoreSubs();
    AdminAccessService.instance.clearCache();
    _activeUid = null;
    _normalizedEmail = '';
    _emailVerified = false;
    _hasCustomClaimAdmin = false;
    _adminDocMatched = false;
    _adminDocCanPost = false;
    _adminDocCanUpload = false;
    _adminDocPath = null;
    _adminQueryMatched = false;
    _adminQueryCanPost = false;
    _adminQueryCanUpload = false;
    _adminQueryDocPath = null;
    _userRoleAdmin = false;
    _isChecking = false;
    _emitDebugLog('reset');
    _safeNotify();
  }

  void _handleAuthUser(User? user) {
    if (_disposed) return;
    if (user == null) {
      reset();
      return;
    }

    final normalized = AdminAccessService.normalizeEmail(user.email);
    if (_activeUid == user.uid &&
        _normalizedEmail == normalized &&
        _adminDocSub != null) {
      return;
    }

    _cancelFirestoreSubs();
    AdminAccessService.instance.clearCache();
    _activeUid = user.uid;
    _normalizedEmail = normalized;
    _emailVerified = user.emailVerified;
    _hasCustomClaimAdmin = false;
    _adminDocMatched = false;
    _adminDocCanPost = true;
    _adminDocCanUpload = true;
    _adminDocPath = null;
    _adminQueryMatched = false;
    _adminQueryCanPost = true;
    _adminQueryCanUpload = true;
    _adminQueryDocPath = null;
    _userRoleAdmin = false;
    _isChecking = true;
    _safeNotify();

    // 1. Check custom claim `admin == true` without blocking UI.
    unawaited(_checkCustomClaim(user));

    final db = _firestore;
    if (db == null || normalized.isEmpty) {
      _isChecking = false;
      _emitDebugLog('no_db_or_email');
      _safeNotify();
      return;
    }

    // 2. Real-time direct doc listener: `admins/{normalizedEmail}`
    _adminDocSub = db
        .collection(AdminAccessService.adminsCollection)
        .doc(normalized)
        .snapshots(includeMetadataChanges: true)
        .listen(
      (snap) {
        if (_disposed || _activeUid != user.uid) return;
        if (snap.exists) {
          final data = snap.data() ?? const <String, dynamic>{};
          final isActive = data['active'] != false;
          _adminDocMatched = isActive;
          _adminDocCanPost = isActive && data['canPostInCommunity'] != false;
          _adminDocCanUpload = isActive && data['canUploadTests'] != false;
          _adminDocPath = isActive ? snap.reference.path : null;
        } else {
          _adminDocMatched = false;
          _adminDocCanPost = false;
          _adminDocCanUpload = false;
          _adminDocPath = null;
        }
        _isChecking = false;
        _emitDebugLog('admins_doc_snapshot(fromCache=${snap.metadata.isFromCache})');
        _safeNotify();
      },
      onError: (Object e) {
        if (_disposed || _activeUid != user.uid) return;
        _adminDocMatched = false;
        _adminDocPath = null;
        _isChecking = false;
        _emitDebugLog('admins_doc_error($e)');
        _safeNotify();
      },
    );

    // 3. Fallback real-time query: `admins` where `email == normalized && active == true`
    _adminQuerySub = db
        .collection(AdminAccessService.adminsCollection)
        .where('email', isEqualTo: normalized)
        .where('active', isEqualTo: true)
        .snapshots(includeMetadataChanges: true)
        .listen(
      (snap) {
        if (_disposed || _activeUid != user.uid) return;
        if (snap.docs.isNotEmpty) {
          final doc = snap.docs.first;
          final data = doc.data();
          _adminQueryMatched = true;
          _adminQueryCanPost = data['canPostInCommunity'] != false;
          _adminQueryCanUpload = data['canUploadTests'] != false;
          _adminQueryDocPath = doc.reference.path;
        } else {
          _adminQueryMatched = false;
          _adminQueryCanPost = false;
          _adminQueryCanUpload = false;
          _adminQueryDocPath = null;
        }
        _isChecking = false;
        _emitDebugLog('admins_query_snapshot(count=${snap.docs.length})');
        _safeNotify();
      },
      onError: (Object e) {
        if (_disposed || _activeUid != user.uid) return;
        _adminQueryMatched = false;
        _adminQueryDocPath = null;
        _emitDebugLog('admins_query_error($e)');
        _safeNotify();
      },
    );

    // 4. Fallback real-time listener on `users/{uid}` (`role == 'admin'`)
    _userDocSub = db
        .collection(AppConstants.usersCollection)
        .doc(user.uid)
        .snapshots()
        .listen(
      (snap) {
        if (_disposed || _activeUid != user.uid) return;
        final role =
            (snap.data()?['role'] as String?)?.trim().toLowerCase() ?? '';
        final nextRoleAdmin = role == 'admin';
        if (nextRoleAdmin != _userRoleAdmin) {
          _userRoleAdmin = nextRoleAdmin;
          _emitDebugLog('user_doc_role($role)');
          _safeNotify();
        }
      },
      onError: (_) {},
    );
  }

  Future<void> _checkCustomClaim(User user) async {
    try {
      final token = await user
          .getIdTokenResult(false)
          .timeout(const Duration(seconds: 4));
      if (_disposed || _activeUid != user.uid) return;
      final claimedAdmin = token.claims?['admin'] == true;
      if (claimedAdmin != _hasCustomClaimAdmin) {
        _hasCustomClaimAdmin = claimedAdmin;
        _emitDebugLog('custom_claim($claimedAdmin)');
        _safeNotify();
      }
    } catch (_) {}
  }

  void _emitDebugLog(String source) {
    if (kDebugMode) {
      debugPrint(
        '[ADMIN_SYNC][$source] uid=${_activeUid ?? "none"} '
        'email=$_normalizedEmail verified=$_emailVerified '
        'matchedDoc=${matchedDocPath ?? "none"} isAdmin=$isAdmin '
        'canPost=$canPostInCommunity canUpload=$canUploadTests',
      );
    }
  }

  void _cancelFirestoreSubs() {
    _adminDocSub?.cancel();
    _adminDocSub = null;
    _adminQuerySub?.cancel();
    _adminQuerySub = null;
    _userDocSub?.cancel();
    _userDocSub = null;
  }

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _authSub?.cancel();
    _cancelFirestoreSubs();
    super.dispose();
  }
}

/// Admin Gmail allowlist guard backed by Firestore `admins/{normalizedEmail}`
/// with a smart cache (positive 5m, negative 15s, never caches errors),
/// stale `emailVerified` reload recovery, and fallback check on
/// `users/{uid}.role == 'admin'`.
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
      );
    }

    if (!emailVerified) {
      return AdminAccessStatus(
        normalizedEmail: normalizedEmail,
        emailVerified: false,
        isAllowlisted: false,
        hasAdminRole: false,
        errorCode: 'email-unverified',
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
    var canPostFlag = true;
    var canUploadFlag = true;
    String? matchedDocPath;
    String? errorCode;

    // 0. Instant check: Firebase Auth custom claim `admin == true`.
    if (currentUser != null && _allowlistChecker == null) {
      try {
        final token = await currentUser
            .getIdTokenResult(forceRefresh)
            .timeout(const Duration(seconds: 4));
        if (token.claims?['admin'] == true) {
          hasAdminRole = true;
          matchedDocPath = 'custom_claim:admin';
        }
      } catch (_) {}
    }

    // 1. Primary check: Firestore `admins/{normalizedEmail}` + query fallback.
    if (!hasAdminRole) {
      try {
        if (_allowlistChecker != null) {
          isAllowlisted = await _allowlistChecker(normalizedEmail);
          if (isAllowlisted) {
            matchedDocPath = '$adminsCollection/$normalizedEmail';
          }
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
              isAllowlisted = data == null || data['active'] != false;
              if (isAllowlisted) {
                matchedDocPath = snap.reference.path;
                canPostFlag = data == null || data['canPostInCommunity'] != false;
                canUploadFlag = data == null || data['canUploadTests'] != false;
              }
            }
            if (!isAllowlisted) {
              final qSnap = await db
                  .collection(adminsCollection)
                  .where('email', isEqualTo: normalizedEmail)
                  .where('active', isEqualTo: true)
                  .limit(1)
                  .get()
                  .timeout(const Duration(seconds: 5));
              if (qSnap.docs.isNotEmpty) {
                final data = qSnap.docs.first.data();
                isAllowlisted = true;
                matchedDocPath = qSnap.docs.first.reference.path;
                canPostFlag = data['canPostInCommunity'] != false;
                canUploadFlag = data['canUploadTests'] != false;
              }
            }
          }
        }
      } on FirebaseException catch (e) {
        errorCode = e.code;
        isAllowlisted = false;
      } catch (_) {
        errorCode = 'unavailable';
        isAllowlisted = false;
      }
    }

    // 2. Fallback check: `users/{uid}.role == 'admin'`.
    if (!isAllowlisted && !hasAdminRole) {
      if (profile != null && profile.role.trim().toLowerCase() == 'admin') {
        hasAdminRole = true;
        matchedDocPath = 'users/$uid (role=admin)';
        errorCode = null;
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
            matchedDocPath = 'users/$uid (role=admin)';
            errorCode = null;
          }
        } on FirebaseException catch (e) {
          errorCode ??= e.code;
          hasAdminRole = false;
        } catch (_) {
          errorCode ??= 'unavailable';
          hasAdminRole = false;
        }
      }
    }

    final status = AdminAccessStatus(
      normalizedEmail: normalizedEmail,
      emailVerified: emailVerified,
      isAllowlisted: isAllowlisted,
      hasAdminRole: hasAdminRole,
      canPostFlag: canPostFlag,
      canUploadFlag: canUploadFlag,
      matchedDocPath: matchedDocPath,
      errorCode: errorCode,
    );

    if (kDebugMode) {
      debugPrint(
        '[ADMIN_SYNC][resolve] uid=$uid email=$normalizedEmail '
        'verified=$emailVerified matchedDoc=${matchedDocPath ?? "none"} '
        'isAdmin=${status.isAdmin}',
      );
    }

    if (!status.hasError) {
      _cache[cacheKey] =
          _CachedAdminResult(status: status, checkedAt: DateTime.now());
    }
    return status;
  }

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
