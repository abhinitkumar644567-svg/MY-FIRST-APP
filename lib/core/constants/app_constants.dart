/// Application-wide constants for NTPS Study & Test Hub.
abstract final class AppConstants {
  static const String appName = 'NTPS Study & Test Hub';
  static const String appShortName = 'NTPS';
  static const String appTagline = 'Precision learning, calm focus.';
  static const String appVersion = '1.0.0';

  // Firestore collections
  static const String usersCollection = 'users';
  static const String progressSubcollection = 'progress';
  static const String notesSubcollection = 'notes';
  static const String activitySubcollection = 'activity';
  static const String testAttemptsSubcollection = 'testAttempts';
  static const String aiChatsSubcollection = 'aiChats';
  static const String testsCollection = 'tests';
  static const String announcementsCollection = 'announcements';
  static const String resourcesCollection = 'resources';
  static const String subjectsCollection = 'subjects';

  // Default user metadata
  static const String defaultRole = 'student';
  static const String defaultAccountStatus = 'active';

  // Local preference keys
  static const String themeModeKey = 'ntps_theme_mode';
  static const String rememberLoginKey = 'ntps_remember_login';
  static const String rememberedEmailKey = 'ntps_remembered_email';
  static const String notificationsSeenKey = 'ntps_notifications_seen_at';

  // Optional external AI endpoint passed via --dart-define=NTPS_AI_ENDPOINT=...
  static const String aiEndpoint = String.fromEnvironment('NTPS_AI_ENDPOINT');

  // When built with --dart-define=DEFER_AUTH=true, bypasses Firebase Auth gate
  // so the UI can be previewed in an APK before Firebase is configured.
  static const bool deferAuth = bool.fromEnvironment('DEFER_AUTH');

  // Layout constraints
  static const double maxContentWidth = 960;
  static const double bottomNavHeight = 68;
  static const double bottomNavBottomMargin = 14;
  static const double bottomNavContentClearance = 104;
  static const double cardRadius = 24;
  static const double smallCardRadius = 18;
  static const double inputRadius = 16;

  // Grade/class options for profile setup
  static const List<String> gradeOptions = [
    'Class 9',
    'Class 10',
    'Class 11',
    'Class 12',
    'JEE / NEET Prep',
    'Foundation',
  ];

  // Academic board options
  static const List<String> boardOptions = [
    'CBSE',
    'ICSE',
    'State Board',
    'Other',
  ];

  // Email validation regex
  static final RegExp emailRegex = RegExp(
    r'^[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}$',
  );
}
