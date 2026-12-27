import 'package:cloud_firestore/cloud_firestore.dart';

import '../core/constants/app_constants.dart';

/// Private Firestore user profile stored at `users/{uid}` (owner + admin only).
/// Passwords are never stored in Firestore.
class UserProfile {
  const UserProfile({
    required this.uid,
    required this.fullName,
    required this.email,
    this.phone,
    this.profileImage,
    this.avatarId,
    required this.createdAt,
    required this.lastLogin,
    this.role = AppConstants.defaultRole,
    this.accountStatus = AppConstants.defaultAccountStatus,
    this.grade,
    this.board,
    this.section,
    this.school,
    this.city,
    this.goal,
    this.profileCompleted = false,
  });

  final String uid;
  final String fullName;
  final String email;
  final String? phone;
  final String? profileImage;
  final String? avatarId;
  final DateTime createdAt;
  final DateTime lastLogin;
  final String role;
  final String accountStatus;
  final String? grade;
  final String? board;
  final String? section;
  final String? school;
  final String? city;
  final String? goal;
  final bool profileCompleted;

  bool get hasValidPhone =>
      (phone?.replaceAll(RegExp(r'[\s\-()]'), '').length ?? 0) >= 10;

  bool get isComplete =>
      profileCompleted &&
      fullName.trim().length >= 2 &&
      hasValidPhone &&
      (grade?.trim().isNotEmpty ?? false) &&
      (board?.trim().isNotEmpty ?? false);

  bool get isActive => accountStatus == 'active';

  static String deriveNameFromEmail(String email) {
    final local = email.split('@').first.trim();
    if (local.isEmpty) return 'Student';
    final words = local
        .replaceAll(RegExp(r'[._\-+]+'), ' ')
        .replaceAll(RegExp(r'\d+'), '')
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .map((w) => w[0].toUpperCase() + w.substring(1).toLowerCase())
        .toList();
    return words.isEmpty ? 'Student' : words.join(' ');
  }

  String get firstName {
    final trimmed = fullName.trim();
    if (trimmed.isEmpty) return 'Student';
    return trimmed.split(RegExp(r'\s+')).first;
  }

  String get initials {
    final parts = fullName
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return 'S';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  String get shortAcademicInfo {
    final parts = [
      if (grade?.trim().isNotEmpty ?? false) grade!.trim(),
      if (board?.trim().isNotEmpty ?? false) board!.trim(),
    ];
    return parts.isEmpty ? 'Student' : parts.join(' · ');
  }

  factory UserProfile.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data() ?? const <String, dynamic>{};
    return UserProfile(
      uid: (data['uid'] as String?) ?? doc.id,
      fullName: (data['fullName'] as String?) ?? '',
      email: (data['email'] as String?) ?? '',
      phone: data['phone'] as String?,
      profileImage: data['profileImage'] as String?,
      avatarId: data['avatarId'] as String?,
      createdAt: _parseDate(data['createdAt']),
      lastLogin: _parseDate(data['lastLogin']),
      role: (data['role'] as String?) ?? AppConstants.defaultRole,
      accountStatus: (data['accountStatus'] as String?) ??
          AppConstants.defaultAccountStatus,
      grade: data['grade'] as String?,
      board: data['board'] as String?,
      section: data['section'] as String?,
      school: data['school'] as String?,
      city: data['city'] as String?,
      goal: data['goal'] as String?,
      profileCompleted: (data['profileCompleted'] as bool?) ?? false,
    );
  }

  /// Payload used when initially creating the student document.
  Map<String, dynamic> toCreateMap() {
    return {
      'uid': uid,
      'fullName': fullName.trim(),
      'email': email.trim(),
      if (phone != null && phone!.trim().isNotEmpty) 'phone': phone!.trim(),
      'profileImage': profileImage,
      if (avatarId != null && avatarId!.trim().isNotEmpty)
        'avatarId': avatarId!.trim(),
      'createdAt': FieldValue.serverTimestamp(),
      'lastLogin': FieldValue.serverTimestamp(),
      'role': AppConstants.defaultRole,
      'accountStatus': AppConstants.defaultAccountStatus,
      if (grade != null && grade!.trim().isNotEmpty) 'grade': grade!.trim(),
      if (board != null && board!.trim().isNotEmpty) 'board': board!.trim(),
      if (section != null && section!.trim().isNotEmpty)
        'section': section!.trim(),
      if (school != null && school!.trim().isNotEmpty) 'school': school!.trim(),
      if (city != null && city!.trim().isNotEmpty) 'city': city!.trim(),
      if (goal != null && goal!.trim().isNotEmpty) 'goal': goal!.trim(),
      'profileCompleted': profileCompleted,
    };
  }

  /// Public chat-safe representation stored at `userDirectory/{uid}`
  /// (never exposes private phone, email, school, city, or goal).
  Map<String, dynamic> toDirectoryMap() {
    return {
      'uid': uid,
      'fullName': fullName.trim().isEmpty ? 'Student' : fullName.trim(),
      'profileImage': profileImage,
      if (avatarId != null && avatarId!.trim().isNotEmpty)
        'avatarId': avatarId!.trim(),
      'grade': (grade?.trim().isNotEmpty ?? false) ? grade!.trim() : 'Student',
      'board': (board?.trim().isNotEmpty ?? false) ? board!.trim() : '',
      'section': (section?.trim().isNotEmpty ?? false) ? section!.trim() : '',
      'accountStatus': AppConstants.defaultAccountStatus,
      'lastSeen': FieldValue.serverTimestamp(),
    };
  }

  UserProfile copyWith({
    String? fullName,
    String? phone,
    String? profileImage,
    String? avatarId,
    bool clearAvatarId = false,
    bool clearProfileImage = false,
    DateTime? lastLogin,
    String? grade,
    String? board,
    String? section,
    String? school,
    String? city,
    String? goal,
    bool? profileCompleted,
  }) {
    return UserProfile(
      uid: uid,
      fullName: fullName ?? this.fullName,
      email: email,
      phone: phone ?? this.phone,
      profileImage:
          clearProfileImage ? null : (profileImage ?? this.profileImage),
      avatarId: clearAvatarId ? null : (avatarId ?? this.avatarId),
      createdAt: createdAt,
      lastLogin: lastLogin ?? this.lastLogin,
      role: role,
      accountStatus: accountStatus,
      grade: grade ?? this.grade,
      board: board ?? this.board,
      section: section ?? this.section,
      school: school ?? this.school,
      city: city ?? this.city,
      goal: goal ?? this.goal,
      profileCompleted: profileCompleted ?? this.profileCompleted,
    );
  }

  /// Lightweight JSON map for local cold-start cache (never stores passwords).
  Map<String, dynamic> toCacheJson() {
    return {
      'uid': uid,
      'fullName': fullName,
      'email': email,
      'phone': phone,
      'profileImage': profileImage,
      'avatarId': avatarId,
      'createdAt': createdAt.toIso8601String(),
      'lastLogin': lastLogin.toIso8601String(),
      'role': role,
      'accountStatus': accountStatus,
      'grade': grade,
      'board': board,
      'section': section,
      'school': school,
      'city': city,
      'goal': goal,
      'profileCompleted': profileCompleted,
    };
  }

  factory UserProfile.fromCacheJson(Map<String, dynamic> data) {
    return UserProfile(
      uid: (data['uid'] as String?) ?? '',
      fullName: (data['fullName'] as String?) ?? '',
      email: (data['email'] as String?) ?? '',
      phone: data['phone'] as String?,
      profileImage: data['profileImage'] as String?,
      avatarId: data['avatarId'] as String?,
      createdAt: _parseDate(data['createdAt']),
      lastLogin: _parseDate(data['lastLogin']),
      role: (data['role'] as String?) ?? AppConstants.defaultRole,
      accountStatus: (data['accountStatus'] as String?) ??
          AppConstants.defaultAccountStatus,
      grade: data['grade'] as String?,
      board: data['board'] as String?,
      section: data['section'] as String?,
      school: data['school'] as String?,
      city: data['city'] as String?,
      goal: data['goal'] as String?,
      profileCompleted: (data['profileCompleted'] as bool?) ?? false,
    );
  }

  static DateTime _parseDate(Object? value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value) ?? DateTime.now();
    return DateTime.now();
  }
}

/// Public non-PII user identity stored at `userDirectory/{uid}` for
/// WhatsApp-style personal chat discovery & group chat sender display.
class DirectoryUser {
  const DirectoryUser({
    required this.uid,
    required this.fullName,
    this.profileImage,
    this.avatarId,
    this.grade = 'Student',
    this.board = '',
    this.section = '',
    this.accountStatus = AppConstants.defaultAccountStatus,
    required this.lastSeen,
  });

  final String uid;
  final String fullName;
  final String? profileImage;
  final String? avatarId;
  final String grade;
  final String board;
  final String section;
  final String accountStatus;
  final DateTime lastSeen;

  String get initials {
    final parts = fullName
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return 'S';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  String get subtitle {
    final items = [
      if (grade.trim().isNotEmpty) grade.trim(),
      if (board.trim().isNotEmpty) board.trim(),
      if (section.trim().isNotEmpty && section.trim() != 'General')
        section.trim(),
    ];
    return items.isEmpty ? 'AARTAV Student' : items.join(' · ');
  }

  bool get isRecentlyActive =>
      DateTime.now().difference(lastSeen).inMinutes < 15;

  factory DirectoryUser.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data() ?? const <String, dynamic>{};
    return DirectoryUser(
      uid: (data['uid'] as String?) ?? doc.id,
      fullName: (data['fullName'] as String?) ?? 'Student',
      profileImage: data['profileImage'] as String?,
      avatarId: data['avatarId'] as String?,
      grade: (data['grade'] as String?) ?? 'Student',
      board: (data['board'] as String?) ?? '',
      section: (data['section'] as String?) ?? '',
      accountStatus: (data['accountStatus'] as String?) ??
          AppConstants.defaultAccountStatus,
      lastSeen: UserProfile._parseDate(data['lastSeen']),
    );
  }

  Map<String, dynamic> toCacheJson() => {
        'uid': uid,
        'fullName': fullName,
        'profileImage': profileImage,
        'avatarId': avatarId,
        'grade': grade,
        'board': board,
        'section': section,
        'accountStatus': accountStatus,
        'lastSeen': lastSeen.millisecondsSinceEpoch,
      };

  factory DirectoryUser.fromCacheJson(Map<String, dynamic> data) {
    final ms = (data['lastSeen'] as num?)?.toInt();
    return DirectoryUser(
      uid: (data['uid'] as String?) ?? '',
      fullName: (data['fullName'] as String?) ?? 'Student',
      profileImage: data['profileImage'] as String?,
      avatarId: data['avatarId'] as String?,
      grade: (data['grade'] as String?) ?? 'Student',
      board: (data['board'] as String?) ?? '',
      section: (data['section'] as String?) ?? '',
      accountStatus: (data['accountStatus'] as String?) ??
          AppConstants.defaultAccountStatus,
      lastSeen:
          ms != null ? DateTime.fromMillisecondsSinceEpoch(ms) : DateTime.now(),
    );
  }
}
