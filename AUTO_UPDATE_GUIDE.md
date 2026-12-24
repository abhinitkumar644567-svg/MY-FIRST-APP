# AARTAV — In-App Auto Update Setup & Test Guide

## 1. How It Works
- On **Home Screen entry** and **app resume** (debounced to 15 minutes), `AppUpdateService` fetches remote `version.json` and compares `versionCode` against the installed app's `buildNumber` (`package_info_plus`).
- If `remote.versionCode > installed.versionCode`, `UpdateBannerCard` appears cleanly on the Home Screen (no bottom navigation bar changes).
- Tapping **Update Now**:
  1. Streams the signed APK into `<cacheDir>/updates/` with a live MB progress bar.
  2. Verifies **SHA-256** checksum using `package:crypto` (aborts & deletes if mismatched).
  3. Checks `REQUEST_INSTALL_PACKAGES` (`canRequestPackageInstalls`). If disabled on Android 10+, guides the user to **Install unknown apps** settings while keeping the verified APK cached.
  4. Hands the APK to Android's package installer via `FileProvider` (`${applicationId}.fileprovider`, scoped strictly to `cache/updates/`).
- **Important Android Note:** Standard non-MDM Android apps cannot install APKs silently — Android always requires **one user confirmation tap** on the installer dialog. All existing app data, login session, notes, and offline queues stay intact.

## 2. Signing-Key Consistency (Critical for In-Place Updates!)
For in-place upgrades without uninstalling, every release APK **must** be signed with the exact same keystore. Add these 4 secrets in GitHub → **Settings → Secrets and variables → Actions**:
- `ANDROID_KEYSTORE_BASE64` — `base64 -w 0 upload-keystore.jks`
- `ANDROID_KEYSTORE_PASSWORD`
- `ANDROID_KEY_ALIAS`
- `ANDROID_KEY_PASSWORD`

`.github/workflows/android-release.yml` automatically uses these secrets and warns if missing.

## 3. Public vs Private Repository Caveat
`MY-FIRST-APP` is currently **PUBLIC**, so:
- Manifest URL: `https://raw.githubusercontent.com/abhinitkumar644567-svg/MY-FIRST-APP/main/version.json`
- APK URL: `https://github.com/abhinitkumar644567-svg/MY-FIRST-APP/releases/download/<tag>/AARTAV-release.apk`

If you ever switch the repository to **PRIVATE**, unauthenticated HTTP downloads from GitHub Raw/Releases will return `404`. In that case, host `version.json` and `AARTAV-release.apk` on a public HTTPS endpoint such as **Firebase Hosting** or **Cloudflare R2**, and pass:
```bash
flutter build apk --release --dart-define=UPDATE_MANIFEST_URL=https://your-host.example/version.json
```

## 4. End-to-End Manual Test Steps
1. Ensure all 4 `ANDROID_KEYSTORE_*` secrets are set in GitHub Actions.
2. Push a commit to `main` (or trigger **Android In-App Auto Release** manually). Wait for it to publish the release & update `version.json` (`versionCode` = `100 + run_number`).
3. Install the older signed APK (lower `buildNumber`) on an Android 10+ phone and log in / save a note.
4. Push a small commit to `main` to produce a newer release with a higher `versionCode`.
5. Reopen/resume the installed app → verify the **New Update Available** card appears on Home with version & commit notes.
6. Tap **Update Now** → verify live progress bar → **Verifying SHA-256 checksum...** → if prompted, enable **Install unknown apps** once and tap **Install**.
7. Tap **Update** on Android's installer dialog → verify app relaunches on the new version with **all previous data & login preserved**.
