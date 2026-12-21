# NTPS Study & Test Hub

A production-oriented Flutter application inspired by modern iOS Liquid Glass design principles, featuring translucent glass navigation, a persistent Light / Dark / System theme engine, clean architecture, and real **Firebase Authentication** + **Cloud Firestore** integration.

---

## Key Features

- **iOS-Inspired Liquid Glass UI**
  - Subtle translucent glass cards and ambient canvas backdrop.
  - Floating pill-shaped glass bottom navigation bar (`BackdropFilter` blur, sliding active pill indicator, safe-area aware, preserved tab state with `IndexedStack`).
  - Material 3 Light, Dark, and System Default themes persisted locally via `shared_preferences`.
  - Tactile press animations, skeleton loaders, and responsive layouts for small phones, large phones, tablets, and web.
- **Complete Firebase Authentication**
  - Email/Password registration & login with strong form validation and password strength meter.
  - Google Sign-In (`google_sign_in` v7.x API on mobile, `signInWithPopup` on web).
  - Password reset emails.
  - Remember login state (`Persistence.LOCAL` vs `Persistence.SESSION` on web + remembered email).
  - Reactive `AuthGate` powered by `FirebaseAuth.authStateChanges()` and Firestore `users/{uid}`:
    - Unauthenticated → Login Screen
    - Authenticated + incomplete profile → Profile Setup Screen
    - Authenticated + complete profile → Main Shell (`Home`, `Tests`, `Study`, `AI Chat`, `Profile`)
- **Real Cloud Firestore Features**
  - User profiles (`users/{uid}`) with default `role: "student"` and `accountStatus: "active"` (never stores passwords).
  - Subject progress tracking (`users/{uid}/progress/{subjectId}`) across Physics, Chemistry, Mathematics, Biology, Hindi, and English.
  - Full personal Notes CRUD (`users/{uid}/notes/{noteId}`).
  - Online Tests catalog (`tests/{testId}`) with interactive timed MCQ test runner and saved score history (`users/{uid}/testAttempts/{attemptId}`).
  - Activity feed (`users/{uid}/activity/{activityId}`).
  - Announcements (`announcements/{id}`) with notification read tracking.
  - Recommended study resources (`resources/{id}`).
  - AI Study Assistant history (`users/{uid}/aiChats/{id}`) with optional HTTPS backend integration via `--dart-define=NTPS_AI_ENDPOINT=...`.
- **Hardened Firestore Security Rules (`firestore.rules`)**
  - Strict owner-only access for student data.
  - Students cannot escalate their own `role` or modify `accountStatus`, `uid`, `email`, or `createdAt`.
  - Admin writes/reads require verified Firebase Auth custom claim (`admin == true`).

---

## Folder Structure

```text
lib/
  main.dart
  app.dart
  firebase_options.dart
  core/
    constants/
      app_colors.dart
      app_constants.dart
      app_subjects.dart
    theme/
      app_theme.dart
      theme_provider.dart
    widgets/
      auth_text_field.dart
      glass_surface.dart
      ios_bottom_nav.dart
      ntps_logo.dart
      press_scale.dart
      primary_button.dart
      shimmer_skeleton.dart
  models/
    study_models.dart
    user_profile.dart
  services/
    ai_assistant_service.dart
    auth_service.dart
    firebase_service.dart
    firestore_service.dart
    local_prefs_service.dart
  features/
    auth/
      screens/ (auth_gate, login, register, forgot_password, profile_setup, firebase_setup)
      services/ (auth_controller)
      widgets/ (auth_widgets)
    home/
      screens/ (main_shell_screen, home_screen)
      widgets/ (home_header, welcome_banner, quick_access_grid, learning_sections, feed_sections)
    tests/
      screens/ (tests_screen, test_detail_screen)
    study/
      screens/ (study_screen, subject_detail_screen, notes_screen)
    ai_chat/
      screens/ (ai_chat_screen)
    profile/
      screens/ (profile_screen, edit_profile_screen)
```

---

## Firebase Configuration Steps

1. **Create or select a Firebase project**
   ```bash
   npx -y firebase-tools@latest login
   npx -y firebase-tools@latest projects:list
   ```

2. **Generate `lib/firebase_options.dart` and native config files**
   ```bash
   dart pub global activate flutterfire_cli
   flutterfire configure --project=<YOUR_FIREBASE_PROJECT_ID>
   ```
   *(Update `supportEmail` in `firebase.json` before deploying auth config.)*

3. **Enable Authentication Providers & Deploy Firestore Rules**
   ```bash
   npx -y firebase-tools@latest deploy --only auth,firestore:rules --project=<YOUR_FIREBASE_PROJECT_ID>
   ```
   - For **Android Google Sign-In**, add your debug/release SHA-1 & SHA-256 fingerprints in Firebase Console → Project Settings → Android App, then re-run `flutterfire configure`.
   - For **Web Google Sign-In**, ensure `localhost` is listed under Authentication → Settings → Authorized domains (no port or protocol).

4. **Optional: Configure Live AI Study Assistant Endpoint**
   Deploy a Cloud Function or HTTPS endpoint accepting:
   ```json
   POST { "prompt": "...", "subject": "Physics" }
   Authorization: Bearer <Firebase ID Token>
   ```
   returning `{ "reply": "..." }`, then pass:
   ```bash
   --dart-define=NTPS_AI_ENDPOINT=https://<your-endpoint>
   ```

---

## Running the App

```bash
cd ntps_study_hub
flutter pub get

# Android / iOS device or emulator
flutter run

# Web (recommended hostname for Firebase Auth)
flutter run -d chrome --web-hostname=localhost --web-port=5000

# With optional AI backend endpoint
flutter run --dart-define=NTPS_AI_ENDPOINT=https://<your-endpoint>
```

---

## Firestore Catalog Collections (Admin-managed)

Populate these optional collections via Firebase Console or Admin SDK:

- **`tests/{testId}`**: `title`, `subjectId` (`physics`|`chemistry`|`mathematics`|`biology`|`hindi`|`english`), `description`, `durationMinutes`, `totalMarks`, `scheduledAt` (Timestamp), `difficulty`, `questions` (`[{ prompt, options[], correctIndex, explanation }]`).
- **`announcements/{id}`**: `title`, `body`, `category`, `publishedAt` (Timestamp), `isPinned` (bool).
- **`resources/{id}`**: `title`, `subtitle`, `subjectId`, `type`, `durationLabel`, `level`, `url`, `summary`.

---

## Admin Custom Claim Setup (Server-side only)

To grant admin write access for publishing tests, announcements, or resources, set a custom claim via the Firebase Admin SDK:

```js
await admin.auth().setCustomUserClaims(uid, { admin: true });
```

Never store admin flags in client-writable Firestore fields.
