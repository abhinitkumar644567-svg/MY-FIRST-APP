import 'package:cloud_firestore/cloud_firestore.dart';

import '../core/constants/app_constants.dart';

/// Firestore user profile document stored at `users/{uid}`.
/// Passwords are never stored in Firestore.
class UserProfile {
  const UserProfile({
    required this.uid,
    required this.fullName,
    required this.email,
    this.profileImage,
    required this.createdAt,
    required this.lastLogin,
    this.role = AppConstants.defaultRole,
    this.accountStatus = AppConstants.defaultAccountStatus,
    this.grade,
    this.board,
    this.goal,
    this.profileCompleted = false,
  });

  final String uid;
  final String fullName;
  final String email;
  final String? profileImage;
  final DateTime createdAt;
  final DateTime lastLogin;
  final String role;
  final String accountStatus;
  final String? grade;
  final String? board;
  final String? goal;
  final bool profileCompleted;

  bool get isComplete =>
      profileCompleted &&
      fullName.trim().isNotEmpty &&
      (grade?.trim().isNotEmpty ?? false);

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

  factory UserProfile.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data() ?? const <String, dynamic>{};
    return UserProfile(
      uid: (data['uid'] as String?) ?? doc.id,
      fullName: (data['fullName'] as String?) ?? '',
      email: (data['email'] as String?) ?? '',
      profileImage: data['profileImage'] as String?,
      createdAt: _parseDate(data['createdAt']),
      lastLogin: _parseDate(data['lastLogin']),
      role: (data['role'] as String?) ?? AppConstants.defaultRole,
      accountStatus: (data['accountStatus'] as String?) ??
          AppConstants.defaultAccountStatus,
      grade: data['grade'] as String?,
      board: data['board'] as String?,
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
      'profileImage': profileImage,
      'createdAt': FieldValue.serverTimestamp(),
      'lastLogin': FieldValue.serverTimestamp(),
      'role': AppConstants.defaultRole,
      'accountStatus': AppConstants.defaultAccountStatus,
      if (grade != null && grade!.trim().isNotEmpty) 'grade': grade!.trim(),
      if (board != null && board!.trim().isNotEmpty) 'board': board!.trim(),
      if (goal != null && goal!.trim().isNotEmpty) 'goal': goal!.trim(),
      'profileCompleted': profileCompleted,
    };
  }

  UserProfile copyWith({
    String? fullName,
    String? profileImage,
    DateTime? lastLogin,
    String? grade,
    String? board,
    String? goal,
    bool? profileCompleted,
  }) {
    return UserProfile(
      uid: uid,
      fullName: fullName ?? this.fullName,
      email: email,
      profileImage: profileImage ?? this.profileImage,
      createdAt: createdAt,
      lastLogin: lastLogin ?? this.lastLogin,
      role: role,
      accountStatus: accountStatus,
      grade: grade ?? this.grade,
      board: board ?? this.board,
      goal: goal ?? this.goal,
      profileCompleted: profileCompleted ?? this.profileCompleted,
    );
  }

  static DateTime _parseDate(Object? value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value) ?? DateTime.now();
    return DateTime.now();
  }
}
