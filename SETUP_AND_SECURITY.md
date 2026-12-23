# AARTAV — Configuration, Security & Daily Quota Setup

## 1. Native C/C++ Audit Note
A full scan of `lib/`, `android/`, and `ios/` confirmed there is **no custom C/C++ or `dart:ffi` integration** in this repository (only standard Flutter desktop runner scaffolding under `linux/runner/` and `windows/runner/`).
All local AI indexing, math/algebra evaluation, and unit conversion run in **pure AOT-compiled Dart** — delivering native ARM performance on Android 10+ devices with zero native memory-leak risk and keeping the universal release APK around **33 MB** (`arm64-v8a`, `armeabi-v7a`, `x86_64`).

## 2. Gemini API Configuration (Never Commit Secrets!)
Do **not** hardcode API keys in source control. Choose one of the two supported modes:

### Option A — Recommended for Production: HTTPS Backend Proxy (`NTPS_AI_ENDPOINT`)
Keep the shared Gemini API key strictly on your backend (e.g., Cloud Functions for Firebase / Cloud Run) and pass the proxy URL at build time:
```bash
flutter build apk --release \
  --dart-define=NTPS_AI_ENDPOINT=https://your-region-your-project.cloudfunctions.net/aartavAi \
  --dart-define=AI_DAILY_LIMIT=10
```
Your proxy verifies the Firebase Auth `Authorization: Bearer <idToken>` header, enforces server-side UTC rate limiting, and calls `https://generativelanguage.googleapis.com/v1/interactions`.

### Option B — Build-Time Environment Variable (CI Secrets)
For direct client calls (useful for prototyping / private distribution; note that determined reverse-engineers can inspect values embedded via `--dart-define` in an APK):
- Add `GEMINI_API_KEY` in GitHub → **Settings → Secrets and variables → Actions**.
- `.github/workflows/build-apk.yml` automatically passes `--dart-define=GEMINI_API_KEY=...` when present.
- Locally:
```bash
flutter run --dart-define=GEMINI_API_KEY=your_key_here --dart-define=AI_DAILY_LIMIT=10
```

### Option C — Bring-Your-Own-Key (BYOK)
Inside the app (**AARTAV AI → Sliders icon**), any student can enter their own personal Gemini API key:
- Stored **only locally** on their device (`SharedPreferences`).
- Strictly isolated from the shared app key (`getUserByokApiKey()` never displays or leaks `--dart-define=GEMINI_API_KEY`).
- **Bypasses the shared daily limit** immediately.

## 3. Per-User Daily Quota (~100 Students / Day)
- **Firestore Path:** `users/{uid}/aiQuota/{YYYY-MM-DD}` (UTC date key).
- **Default Limit:** `10` shared Gemini requests per student per UTC day (`10 × 100 = 1,000` max calls/day — safe inside standard free-tier margins).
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

## 4. Deploy Updated Firestore Security Rules
```bash
npx -y firebase-tools@latest deploy --only firestore:rules --project=planning-with-ai-a815d --non-interactive
```

## 5. Manual End-to-End Test Checklist
1. **Cold Launch Speed:** Sign in once, kill app completely, reopen → verify Home renders immediately from cached Auth + `UserProfile` without flashing an empty locked state.
2. **Google Sign-In (Brand-New Account):** Sign in with a fresh Google account → verify instant entry into Home using Google display name, background creation of `users/{uid}` and `userDirectory/{uid}`, and profile popup appearing at most **2 times**.
3. **Phone-Gated Chat:** Open **Chats** before saving phone number → verify locked screen. Save a 10+ digit phone number in Profile → reopen Chats → verify instant unlock and peer directory listing (phone/email hidden).
4. **WhatsApp-Style Chat Room:** Send messages in Group & 1-to-1 chat → verify instant optimistic bubble (clock icon) → double-check once confirmed, grouped bubbles, date dividers, emoji picker, Study Note sharing, scroll up → verify **Jump to latest** button.
5. **Hybrid AI + Daily Quota:**
   - Ask `quad 1 -5 6`, `5!`, `36 km/h to m/s`, `न्यूटन के नियम बताओ`, then `example` → verify instant **Offline AI** badge & **0 quota consumed**.
   - Ask a complex external question with shared Gemini key → verify streaming response token-by-token and header counter decrement (`9/10 Gemini left today`).
   - Hit `0/10` → verify graceful exhaustion banner + **Add Key** button.
   - Enter a personal BYOK key in Settings → verify badge switches to **BYOK · Unlimited Gemini**, daily limit bypassed, and clearing the key restores shared mode without ever exposing the app's env key.
