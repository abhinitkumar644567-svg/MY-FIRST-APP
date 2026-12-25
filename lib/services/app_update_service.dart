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

/// Checks remote `version.json` (debounced), downloads the signed release APK
/// with live progress, verifies SHA-256, and hands it off to Android's package
/// installer via FileProvider for an in-place upgrade (preserving all app data).
class AppUpdateService {
  AppUpdateService({http.Client? client}) : _client = client ?? http.Client();

  static const _channel = MethodChannel('com.ntps.studyhub/app_installer');
  static const _lastCheckKey = 'aartav_update_last_check_ms';
  static const _dismissedCodeKey = 'aartav_update_dismissed_code';
  static const Duration checkCooldown = Duration(minutes: 15);

  final http.Client _client;
  String? _cachedVerifiedApkPath;
  int? _cachedVerifiedCode;

  void dispose() {
    _client.close();
  }

  /// Checks `version.json` against the installed `versionCode` / `buildNumber`.
  /// Debounced by [checkCooldown] unless [force] is true.
  Future<AppUpdateInfo?> checkForUpdate({bool force = false}) async {
    if (kIsWeb || !Platform.isAndroid) return null;

    try {
      final prefs = await SharedPreferences.getInstance();
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final lastCheckMs = prefs.getInt(_lastCheckKey) ?? 0;

      if (!force && (nowMs - lastCheckMs) < checkCooldown.inMilliseconds) {
        return null;
      }

      final info = await PackageInfo.fromPlatform();
      final installedCode = int.tryParse(info.buildNumber) ?? 0;

      final uri = Uri.parse(AppConstants.updateManifestUrl).replace(
        queryParameters: {'t': '$nowMs'},
      );
      final response = await _client
          .get(uri, headers: {'Cache-Control': 'no-cache'})
          .timeout(const Duration(seconds: 10));

      if (response.statusCode < 200 || response.statusCode >= 300) {
        return null;
      }
      await prefs.setInt(_lastCheckKey, nowMs);

      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) return null;

      final remote = AppUpdateInfo.fromJson(decoded);
      if (remote.versionCode <= installedCode || remote.apkUrl.isEmpty) {
        return null;
      }

      final dismissedCode = prefs.getInt(_dismissedCodeKey) ?? 0;
      if (!remote.forceUpdate && dismissedCode >= remote.versionCode) {
        return null;
      }

      return remote;
    } catch (e) {
      debugPrint('Update check skipped: $e');
      return null;
    }
  }

  /// Records dismissal of a non-forced update build.
  Future<void> dismissVersion(int versionCode) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_dismissedCodeKey, versionCode);
  }

  Future<bool> canInstallPackages() async {
    if (kIsWeb || !Platform.isAndroid) return false;
    final ok = await _channel.invokeMethod<bool>('canInstallPackages');
    return ok ?? false;
  }

  Future<void> openInstallPermissionSettings() async {
    if (kIsWeb || !Platform.isAndroid) return;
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
          final req = http.Request('GET', Uri.parse(info.apkUrl));
          final streamed = await _client
              .send(req)
              .timeout(const Duration(seconds: 30));

          if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
            throw Exception('Download failed (HTTP ${streamed.statusCode}).');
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
              message:
                  'Security checksum mismatch — download aborted. Please retry.',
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
          message:
              'Allow "Install unknown apps" for AARTAV, then tap Install Now.',
        );
        onProgress(permState);
        return permState;
      }

      onProgress(
        const UpdateProgress(
          stage: UpdateInstallStage.launchingInstaller,
          progress: 1.0,
          message:
              'Opening Android installer — tap Update once to keep all data.',
        ),
      );
      await _channel.invokeMethod<void>('installApk', {'path': apkPath});
      return const UpdateProgress(
        stage: UpdateInstallStage.launchingInstaller,
        progress: 1.0,
        message: 'Confirm once in Android installer to finish updating.',
      );
    } catch (e) {
      final fail = UpdateProgress(
        stage: UpdateInstallStage.failed,
        message: 'Update failed: $e',
      );
      onProgress(fail);
      return fail;
    }
  }
}
