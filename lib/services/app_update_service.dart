import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/constants/app_constants.dart';
import '../models/app_update_info.dart';

enum UpdateInstallStage {
  idle,
  downloading,
  verifying,
  permissionNeeded,
  launchingInstaller,
  failed,
}

enum UpdateCheckStatus {
  updateAvailable,
  upToDate,
  skipped,
  failed,
}

class UpdateCheckResult {
  const UpdateCheckResult({
    required this.status,
    this.info,
    this.installedVersion = '',
    this.installedCode = 0,
    this.errorMessage,
  });

  final UpdateCheckStatus status;
  final AppUpdateInfo? info;
  final String installedVersion;
  final int installedCode;
  final String? errorMessage;

  bool get hasUpdate => status == UpdateCheckStatus.updateAvailable && info != null;
}

class UpdateProgress {
  const UpdateProgress({
    required this.stage,
    this.progress = 0.0,
    this.downloadedBytes = 0,
    this.totalBytes = 0,
    this.message,
  });

  final UpdateInstallStage stage;
  final double progress;
  final int downloadedBytes;
  final int totalBytes;
  final String? message;

  String get sizeLabel {
    final dl = (downloadedBytes / (1024 * 1024)).toStringAsFixed(1);
    if (totalBytes <= 0) return '$dl MB';
    final tot = (totalBytes / (1024 * 1024)).toStringAsFixed(1);
    return '$dl / $tot MB';
  }
}

typedef InstalledVersionLoader = Future<({String versionName, int versionCode})>
    Function();

// DO NOT REMOVE OR BYPASS: Auth Signing & In-App Update Critical Path
// Checks remote release manifests with cache-busting (?t=<ms>&cb=<seq> +
// no-store headers), strictly compares integer versionCode > installed
// buildNumber (with semver tie-breaker), verifies SHA-256, and hands the APK
// to Android's package installer via FileProvider.
class AppUpdateService {
  AppUpdateService({
    http.Client? client,
    InstalledVersionLoader? installedVersionLoader,
    List<String>? manifestUrls,
    String? releaseApiUrl,
    bool? isAndroidOverride,
  })  : _client = client ?? http.Client(),
        _installedVersionLoader = installedVersionLoader,
        _manifestUrls = manifestUrls ??
            const [
              AppConstants.updateManifestUrl,
              AppConstants.updateRawManifestUrl,
            ],
        _releaseApiUrl = releaseApiUrl ?? AppConstants.updateGitHubReleaseApiUrl,
        _isAndroidOverride = isAndroidOverride;

  static const _channel = MethodChannel('com.ntps.studyhub/app_installer');
  static const _lastCheckKey = 'aartav_update_last_check_ms';
  static const _dismissedCodeKey = 'aartav_update_dismissed_code';
  // Short cooldown only guards rapid background->foreground resume spam;
  // cold launch/Home entry and manual checks always pass `force: true`.
  static const Duration checkCooldown = Duration(minutes: 2);
  static int _requestCounter = 0;

  final http.Client _client;
  final InstalledVersionLoader? _installedVersionLoader;
  final List<String> _manifestUrls;
  final String _releaseApiUrl;
  final bool? _isAndroidOverride;
  String? _cachedVerifiedApkPath;
  int? _cachedVerifiedCode;

  bool get _isAndroid => _isAndroidOverride ?? (!kIsWeb && Platform.isAndroid);

  void dispose() {
    _client.close();
  }

  /// Convenience wrapper returning the newer [AppUpdateInfo] or `null`.
  Future<AppUpdateInfo?> checkForUpdate({
    bool force = false,
    bool includeDismissed = false,
  }) async {
    final result = await checkForUpdateDetailed(
      force: force,
      includeDismissed: includeDismissed,
    );
    return result.hasUpdate ? result.info : null;
  }

  /// Checks all configured release sources with strict cache-busting headers
  /// and query parameters, returning the highest valid newer build and explicit
  /// status/error details (never swallows failures silently).
  Future<UpdateCheckResult> checkForUpdateDetailed({
    bool force = false,
    bool includeDismissed = false,
  }) async {
    if (!_isAndroid) {
      return const UpdateCheckResult(status: UpdateCheckStatus.skipped);
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final lastCheckMs = prefs.getInt(_lastCheckKey) ?? 0;

      if (!force && (nowMs - lastCheckMs) < checkCooldown.inMilliseconds) {
        return const UpdateCheckResult(status: UpdateCheckStatus.skipped);
      }

      final installed = await _loadInstalledVersion();
      final candidates = <AppUpdateInfo>[];
      var anyReachable = false;
      String? lastError;

      // 1. Check JSON manifest endpoints (release asset first, then raw main)
      for (final baseUrl in _manifestUrls) {
        if (baseUrl.trim().isEmpty) continue;
        try {
          final uri = _cacheBustedUri(baseUrl, nowMs);
          final response = await _client
              .get(uri, headers: _noCacheHeaders())
              .timeout(const Duration(seconds: 10));
          if (response.statusCode >= 200 && response.statusCode < 300) {
            anyReachable = true;
            final decoded = jsonDecode(response.body);
            if (decoded is Map<String, dynamic>) {
              final info = AppUpdateInfo.fromJson(decoded);
              if (info.apkUrl.startsWith('https://')) {
                candidates.add(info);
              }
            }
          } else {
            lastError = 'Manifest HTTP ${response.statusCode}';
          }
        } catch (e) {
          lastError = e.toString();
        }
      }

      // 2. Fallback/comparison against GitHub Releases latest tag API so new
      //    releases are still detected even if `version.json` was not committed.
      if (_releaseApiUrl.trim().isNotEmpty) {
        try {
          final apiUri = _cacheBustedUri(_releaseApiUrl, nowMs);
          final response = await _client
              .get(
                apiUri,
                headers: {
                  ..._noCacheHeaders(),
                  'Accept': 'application/vnd.github+json',
                },
              )
              .timeout(const Duration(seconds: 10));
          if (response.statusCode >= 200 && response.statusCode < 300) {
            anyReachable = true;
            final decoded = jsonDecode(response.body);
            if (decoded is Map<String, dynamic>) {
              final releaseInfo = AppUpdateInfo.fromGitHubRelease(decoded);
              if (releaseInfo != null) {
                candidates.add(releaseInfo);
              }
            }
          } else {
            lastError ??= 'Release API HTTP ${response.statusCode}';
          }
        } catch (e) {
          lastError ??= e.toString();
        }
      }

      if (!anyReachable) {
        debugPrint('Update check failed: $lastError');
        return UpdateCheckResult(
          status: UpdateCheckStatus.failed,
          installedVersion: installed.versionName,
          installedCode: installed.versionCode,
          errorMessage: lastError ?? 'Could not reach release server.',
        );
      }

      // Record successful reachability timestamp only when server responded.
      await prefs.setInt(_lastCheckKey, nowMs);

      if (candidates.isEmpty) {
        return UpdateCheckResult(
          status: UpdateCheckStatus.upToDate,
          installedVersion: installed.versionName,
          installedCode: installed.versionCode,
        );
      }

      // Pick the highest candidate build across all reachable sources.
      final best = candidates.reduce((a, b) {
        if (b.versionCode != a.versionCode) {
          return b.versionCode > a.versionCode ? b : a;
        }
        return AppUpdateInfo.compareSemver(b.versionName, a.versionName) > 0
            ? b
            : a;
      });

      if (!best.isNewerThan(
        installedCode: installed.versionCode,
        installedVersion: installed.versionName,
      )) {
        // Installed version caught up — clear any old dismissed build marker.
        final dismissed = prefs.getInt(_dismissedCodeKey) ?? 0;
        if (dismissed > 0 && installed.versionCode >= dismissed) {
          await prefs.remove(_dismissedCodeKey);
        }
        return UpdateCheckResult(
          status: UpdateCheckStatus.upToDate,
          installedVersion: installed.versionName,
          installedCode: installed.versionCode,
        );
      }

      if (!includeDismissed && !best.forceUpdate) {
        final dismissedCode = prefs.getInt(_dismissedCodeKey) ?? 0;
        if (best.versionCode > 0 && dismissedCode >= best.versionCode) {
          return UpdateCheckResult(
            status: UpdateCheckStatus.skipped,
            info: best,
            installedVersion: installed.versionName,
            installedCode: installed.versionCode,
          );
        }
      }

      return UpdateCheckResult(
        status: UpdateCheckStatus.updateAvailable,
        info: best,
        installedVersion: installed.versionName,
        installedCode: installed.versionCode,
      );
    } catch (e) {
      debugPrint('Update check failed: $e');
      return UpdateCheckResult(
        status: UpdateCheckStatus.failed,
        errorMessage: e.toString(),
      );
    }
  }

  Future<({String versionName, int versionCode})> _loadInstalledVersion() async {
    final loader = _installedVersionLoader;
    if (loader != null) return loader();
    final info = await PackageInfo.fromPlatform();
    return (
      versionName: info.version.trim(),
      versionCode: int.tryParse(info.buildNumber.trim()) ?? 0,
    );
  }

  Uri _cacheBustedUri(String rawUrl, int nowMs) {
    _requestCounter++;
    final parsed = Uri.parse(rawUrl);
    final params = Map<String, String>.from(parsed.queryParameters);
    params['t'] = '$nowMs';
    params['cb'] = '$_requestCounter';
    return parsed.replace(queryParameters: params);
  }

  Map<String, String> _noCacheHeaders() => const {
        'Cache-Control': 'no-cache, no-store, max-age=0',
        'Pragma': 'no-cache',
      };

  /// Records dismissal of a non-forced update build.
  Future<void> dismissVersion(int versionCode) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_dismissedCodeKey, versionCode);
  }

  /// Clears saved update dismissal & cooldown so the next check is fresh.
  Future<void> clearCache() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_lastCheckKey);
    await prefs.remove(_dismissedCodeKey);
  }

  Future<bool> canInstallPackages() async {
    if (!_isAndroid) return false;
    final ok = await _channel.invokeMethod<bool>('canInstallPackages');
    return ok ?? false;
  }

  Future<void> openInstallPermissionSettings() async {
    if (!_isAndroid) return;
    await _channel.invokeMethod<void>('openInstallPermissionSettings');
  }

  /// Downloads APK atomically to `<cacheDir>/updates/`, verifies SHA-256 if
  /// provided, checks `REQUEST_INSTALL_PACKAGES`, and launches Android's
  /// package installer via `FileProvider`.
  Future<UpdateProgress> downloadVerifyAndInstall({
    required AppUpdateInfo info,
    required ValueChanged<UpdateProgress> onProgress,
  }) async {
    try {
      // Reuse already-verified APK if user returned from permission Settings!
      String? apkPath = (_cachedVerifiedCode == info.versionCode &&
              _cachedVerifiedApkPath != null &&
              File(_cachedVerifiedApkPath!).existsSync())
          ? _cachedVerifiedApkPath
          : null;

      if (apkPath == null) {
        onProgress(
          const UpdateProgress(
            stage: UpdateInstallStage.downloading,
            message: 'Connecting to release server...',
          ),
        );

        final cacheDir = await getTemporaryDirectory();
        final updatesDir = Directory('${cacheDir.path}/updates');
        if (!updatesDir.existsSync()) {
          updatesDir.createSync(recursive: true);
        }

        // Clean stale APKs to keep device storage lean
        for (final entry in updatesDir.listSync()) {
          if (entry is File) {
            try {
              entry.deleteSync();
            } catch (_) {}
          }
        }

        final targetPath =
            '${updatesDir.path}/aartav-update-${info.versionCode}.apk';
        final partFile = File('$targetPath.part');
        final sink = partFile.openWrite();

        try {
          final req = http.Request('GET', Uri.parse(info.apkUrl))
            ..followRedirects = true
            ..headers['Accept'] = 'application/octet-stream';
          final streamed = await _client
              .send(req)
              .timeout(const Duration(seconds: 30));

          if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
            throw HttpException(
              'HTTP ${streamed.statusCode}',
              uri: Uri.parse(info.apkUrl),
            );
          }

          final total = streamed.contentLength ?? 0;
          var received = 0;

          await for (final chunk in streamed.stream) {
            sink.add(chunk);
            received += chunk.length;
            final ratio = total > 0 ? (received / total).clamp(0.0, 1.0) : 0.0;
            onProgress(
              UpdateProgress(
                stage: UpdateInstallStage.downloading,
                progress: ratio,
                downloadedBytes: received,
                totalBytes: total,
              ),
            );
          }
          await sink.flush();
          await sink.close();
        } catch (_) {
          await sink.close();
          if (partFile.existsSync()) partFile.deleteSync();
          rethrow;
        }

        final finalFile = partFile.renameSync(targetPath);

        // Verify SHA-256 checksum whenever provided in version.json
        if (info.sha256.isNotEmpty) {
          onProgress(
            const UpdateProgress(
              stage: UpdateInstallStage.verifying,
              progress: 1.0,
              message: 'Verifying SHA-256 checksum...',
            ),
          );
          final digest = await sha256.bind(finalFile.openRead()).first;
          final actual = digest.toString().toLowerCase();
          if (actual != info.sha256.toLowerCase()) {
            finalFile.deleteSync();
            return const UpdateProgress(
              stage: UpdateInstallStage.failed,
              message: 'checksum_mismatch',
            );
          }
        }

        apkPath = finalFile.path;
        _cachedVerifiedApkPath = apkPath;
        _cachedVerifiedCode = info.versionCode;
      }

      final allowed = await canInstallPackages();
      if (!allowed) {
        final permState = const UpdateProgress(
          stage: UpdateInstallStage.permissionNeeded,
          progress: 1.0,
          message: 'permission_needed',
        );
        onProgress(permState);
        return permState;
      }

      onProgress(
        const UpdateProgress(
          stage: UpdateInstallStage.launchingInstaller,
          progress: 1.0,
          message: 'launching_installer',
        ),
      );
      await _channel.invokeMethod<void>('installApk', {'path': apkPath});
      return const UpdateProgress(
        stage: UpdateInstallStage.launchingInstaller,
        progress: 1.0,
        message: 'confirm_installer',
      );
    } on TimeoutException {
      const fail = UpdateProgress(
        stage: UpdateInstallStage.failed,
        message: 'timeout',
      );
      onProgress(fail);
      return fail;
    } on SocketException {
      const fail = UpdateProgress(
        stage: UpdateInstallStage.failed,
        message: 'offline',
      );
      onProgress(fail);
      return fail;
    } catch (e) {
      debugPrint('Update install error: $e');
      const fail = UpdateProgress(
        stage: UpdateInstallStage.failed,
        message: 'download_failed',
      );
      onProgress(fail);
      return fail;
    }
  }
}
