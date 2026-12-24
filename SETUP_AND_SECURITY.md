# AARTAV — Configuration, Security & Daily Quota Setup

## 1. Native C/C++ Audit Note
A full scan of `lib/`, `android/`, and `ios/` confirmed there is **no custom C/C++ or `dart:ffi` integration** in this repository (only standard Flutter desktop runner scaffolding under `linux/runner/` and `windows/runner/`).
All local AI indexing, math/algebra evaluation, and unit conversion run in **pure AOT-compiled Dart** — delivering native ARM performance on Android 10+ devices with zero native memory-leak risk and keeping the universal release APK around **33 MB** (`arm64-v8a`, `armeabi-v7a`, `x86_64`).

## 2. Gemini API Configuration (Never Commit Secrets!)
Do **not** hardcode API keys in source control. Choose one of the two supported modes:

### Option A — Recommended for Production: HTTPS Backend Proxy (`NTPS_AI_ENDPOINT`)
Keep the shared Gemini API key strictly on your backend using the included Cloud Functions v2 template [functions/aartav-ai-proxy.js](functions/aartav-ai-proxy.js):
```bash
firebase functions:secrets:set GEMINI_API_KEY
firebase deploy --only functions:aartavAi --project=planning-with-ai-a815d
flutter build apk --release \
  --dart-define=NTPS_AI_ENDPOINT=https://asia-south1-planning-with-ai-a815d.cloudfunctions.net/aartavAi \
  --dart-define=AI_DAILY_LIMIT=10
```
Your proxy verifies the Firebase Auth `Authorization: Bearer <idToken>` header, enforces server-side UTC rate limiting, caps input/output tokens (`500` chars / `450` output tokens), and calls `https://generativelanguage.googleapis.com/v1/interactions`.

### Option B — Build-Time Environment Variable (CI Secrets)
For direct client calls (useful for prototyping / private distribution; note that determined reverse-engineers can inspect values embedded via `--dart-define` in an APK):
- Add `GEMINI_API_KEY` in GitHub → **Settings → Secrets and variables → Actions**.
- `.github/workflows/android-release.yml` automatically passes `--dart-define=GEMINI_API_KEY=...` when present.
- Locally:
```bash
flutter run --dart-define=GEMINI_API_KEY=your_key_here --dart-define=AI_DAILY_LIMIT=10
```

### Option C — Bring-Your-Own-Key (BYOK)
Inside the app (**AARTAV AI → Sliders icon**), any student can enter their own personal Gemini API key:
- Stored **only locally** on their device (`SharedPreferences`).
- Strictly isolated from the shared app key (`getUserByokApiKey()` never displays or leaks `--dart-define=GEMINI_API_KEY`).
- **Bypasses the shared daily limit** and shared prompt/token caps immediately.

## 3. Per-User Daily Quota (~100 Students / Day)
- **Firestore Path:** `users/{uid}/aiQuota/{YYYY-MM-DD}` (UTC date key).
- **Default Limit:** `10` shared Gemini requests per student per UTC day (`10 × 100 = 1,000` max calls/day — safe inside standard free-tier margins).
- **Shared-Mode Token Guardrails (Non-BYOK only):**
  - Input prompt capped at `500` chars.
  - Rolling history capped at last `2` turns (`<= 500` chars).
  - `generation_config.max_output_tokens = 450`.
- **Zero-Cost Exclusions:**
  - All local `OfflineAiEngine` answers (greetings, profile, progress, notes, scores, math, quadratic, factorial, SI, unit conversions, 60+ bilingual study topics) consume **0 quota**.
  - Normalized LRU cache hits (last 40 queries, 30-minute TTL) consume **0 quota**.
  - BYOK users consume **0 shared quota**.
- **Security Rules:** Enforced atomically via Firestore `runTransaction` + `firestore.rules`:
  - Only the authenticated owner can read/increment their own day doc.
  - `count` must increment by exactly `+1` (`<= limit`).
  - `limit` is immutable and hard-capped (`1..15`) so clients cannot grant themselves unlimited quota.
  - `delete` is denied (`if false`) so users cannot reset today's counter by deleting the doc.
- **Note on Existing Data:** No breaking migrations are required — `users/{uid}/aiQuota` is a brand-new subcollection.

## 4. Post-Commit Login & SHA-1 / SHA-256 Alignment
- **Package Name:** `com.ntps.studyhub.ntps_study_hub` (verified identical in `android/app/build.gradle.kts` and `android/app/google-services.json`).
- **Registered Firebase SHA-1:** `5e:30:7d:f1:bc:b3:22:d1:b9:be:39:67:89:0f:80:a4:cf:29:7f:23` (matches local debug keystore).
- **Root Cause of Post-Commit Sign-In Failures:** GitHub Actions currently lacks `ANDROID_KEYSTORE_*` repository secrets, so each CI build signs with a brand-new ephemeral debug keystore. That causes both:
  1. Unregistered SHA-1/SHA-256 → Google Sign-In fails on CI APKs.
  2. Signature conflict → Android forces uninstall/reinstall, wiping cached local auth sessions.
- **Permanent Fix (Required Once in GitHub + Firebase Console):**
  1. Generate (or reuse) a single persistent release keystore (`.jks`) and record its **SHA-1** and **SHA-256** using `keytool -list -v -keystore release.jks`.
  2. Add both fingerprints to **Firebase Console → Project Settings → Android App (`com.ntps.studyhub.ntps_study_hub`)**.
  3. Add GitHub Actions secrets: `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`.
  4. Download the updated `google-services.json` if OAuth clients change.

## 5. Manual Firebase Console Checklist
1. **Email Link (Passwordless OTP):** Firebase Console → **Authentication → Sign-in method → Email/Password → enable "Email link (passwordless sign-in)"**.
2. **Firebase Storage (Avatar Upload):** Firebase Console → **Storage → Get Started** (one-time activation before deploying `storage.rules`).
3. **Authorized Domains:** Ensure `planning-with-ai-a815d.firebaseapp.com` is listed under **Authentication → Settings → Authorized domains**.
4. **Deploy Security Rules:**
```bash
npx -y firebase-tools@latest deploy --only firestore:rules --project=planning-with-ai-a815d --non-interactive
```

## 6. Manual End-to-End Test Checklist
1. **Persistent Cold Launch:** Sign in once, kill app completely, reopen → verify Home renders immediately from cached Auth + `UserProfile` without flashing login or retry loops.
2. **Account Linking (Same UID):** Sign in with Google → **Profile → Linked Sign-In Methods → Link Email & Password**. Sign out and sign back in with Email & Password → verify exact same `users/{uid}` profile, notes, and points.
3. **Optional Device Unlock:** Enable **Profile → Device Unlock (Optional)** → verify biometric prompt confirms setup → background app and resume → verify Liquid Glass unlock screen appears and unlocks cleanly (with Sign Out fallback).
4. **Forgot-Password Email Link:** Open **Forgot Password → Email Link** → enter Gmail → tap **Send Sign-In Link** → verify 60s countdown & hourly counter (`4 / 5`) → paste the received email link → tap **Verify & Sign In**.
5. **Hybrid AI + Daily Quota + BYOK:**
   - Ask `quad 1 -5 6`, `5!`, `36 km/h to m/s`, `न्यूटन के नियम बताओ`, then `example` → verify instant **Offline AI** badge & **0 quota consumed**.
   - Ask a complex question with shared Gemini key/proxy → verify concise response (`max_output_tokens: 450`) and header counter decrement (`9/10`).
   - Hit `0/10` → verify graceful reset/BYOK message.
   - Add a personal BYOK key in Settings → verify daily limit & token caps are bypassed completely.
