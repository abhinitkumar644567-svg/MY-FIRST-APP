/// Application-wide constants for AARTAV.
abstract final class AppConstants {
  static const String appName = 'AARTAV';
  static const String appShortName = 'AARTAV';
  static const String appTagline = 'Focused study, smart companion.';
  static const String appVersion = '1.1.0';

  // Firestore collections
  static const String usersCollection = 'users';
  static const String userDirectoryCollection = 'userDirectory';
  static const String chatsCollection = 'chats';
  static const String contactsSubcollection = 'contacts';
  static const String groupChatsCollection = 'groupChats';
  static const String messagesSubcollection = 'messages';
  static const String globalGroupRoomId = 'main';
  static const String progressSubcollection = 'progress';
  static const String notesSubcollection = 'notes';
  static const String activitySubcollection = 'activity';
  static const String testAttemptsSubcollection = 'testAttempts';
  static const String aiChatsSubcollection = 'aiChats';
  static const String aiQuotaSubcollection = 'aiQuota';
  static const String pointEventsSubcollection = 'pointEvents';
  static const String dailyTrackSubcollection = 'dailyTrack';
  static const String leaderboardCollection = 'leaderboard';
  static const String testsCollection = 'tests';
  static const String questionsSubcollection = 'questions';
  static const String announcementsCollection = 'announcements';
  static const String resourcesCollection = 'resources';
  static const String subjectsCollection = 'subjects';

  // Default user metadata
  static const String defaultRole = 'student';
  static const String defaultAccountStatus = 'active';

  // Local preference keys (existing keys preserved for seamless upgrades)
  static const String themeModeKey = 'ntps_theme_mode';
  static const String languageCodeKey = 'aartav_language_code';
  static const String rememberLoginKey = 'ntps_remember_login';
  static const String rememberedEmailKey = 'ntps_remembered_email';
  static const String notificationsSeenKey = 'ntps_notifications_seen_at';
  static const String geminiApiKeyPref = 'mebai_gemini_api_key';
  static const String geminiModelPref = 'mebai_gemini_model';
  static const String cachedProfilePrefix = 'aartav_cached_profile_';
  static const String localAiQuotaPrefix = 'aartav_ai_quota_';
  static const String notifPermissionPromptedKey =
      'aartav_notif_permission_prompted_at';
  static const String notifiedUpdateCodeKey = 'aartav_notified_update_code';
  static const String defaultGeminiModel = 'gemini-4-hydrogen';

  // Push & system notification channel constants (channel ID & topic preserved)
  static const String notificationChannelId = 'lerno_alerts';
  static const String notificationChannelName = 'AARTAV Alerts';
  static const String notificationChannelDescription =
      'Chat messages, leaderboard updates, and app update alerts.';
  static const String fcmUpdatesTopic = 'lerno_updates';
  static const String fcmTokensField = 'fcmTokens';

  // Per-user daily limit on the SHARED app Gemini API (~100 students/day
  // within free-tier budget). Users who enter their own BYOK key bypass this.
  static const int defaultDailyAiQuota = 10;
  static const int dailySharedAiLimit = int.fromEnvironment(
    'AI_DAILY_LIMIT',
    defaultValue: defaultDailyAiQuota,
  );

  // Optional external AI endpoint / Gemini key & backend test evaluator base URL
  // passed via --dart-define (never commit secrets or answer keys to APK!).
  static const String aiEndpoint = String.fromEnvironment('NTPS_AI_ENDPOINT');
  static const String testBackendEndpoint =
      String.fromEnvironment('NTPS_TEST_ENDPOINT');
  static const String geminiApiKeyEnv = String.fromEnvironment('GEMINI_API_KEY');

  // Remote version.json manifest URLs (checked in order: latest GitHub Release
  // asset first so manual releases work without committing to main, then main
  // branch raw manifest, then GitHub Releases REST API tag fallback).
  static const String githubRepo = 'abhinitkumar644567-svg/MY-FIRST-APP';
  static const String updateManifestUrl = String.fromEnvironment(
    'UPDATE_MANIFEST_URL',
    defaultValue:
        'https://github.com/abhinitkumar644567-svg/MY-FIRST-APP/releases/latest/download/version.json',
  );
  static const String updateRawManifestUrl =
      'https://raw.githubusercontent.com/abhinitkumar644567-svg/MY-FIRST-APP/main/version.json';
  static const String updateGitHubReleaseApiUrl =
      'https://api.github.com/repos/abhinitkumar644567-svg/MY-FIRST-APP/releases/latest';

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

  // Stream / section options
  static const List<String> sectionOptions = [
    'General',
    'Science (PCM)',
    'Science (PCB)',
    'Commerce',
    'Arts / Humanities',
  ];

  // Email validation regex
  static final RegExp emailRegex = RegExp(
    r'^[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}$',
  );

  // Phone validation regex (accepts optional +, spaces, hyphens, 10-15 digits)
  static final RegExp phoneDigitsRegex = RegExp(r'^\+?\d{10,15}$');
}
