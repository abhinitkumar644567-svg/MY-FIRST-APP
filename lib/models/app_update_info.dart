/// Parsed manifest from remote `version.json` updated by GitHub Actions.
class AppUpdateInfo {
  const AppUpdateInfo({
    required this.versionName,
    required this.versionCode,
    required this.apkUrl,
    this.sha256 = '',
    this.changelog = '',
    this.forceUpdate = false,
    this.publishedAt,
  });

  final String versionName;
  final int versionCode;
  final String apkUrl;
  final String sha256;
  final String changelog;
  final bool forceUpdate;
  final DateTime? publishedAt;

  String get displayVersion => 'v$versionName (build $versionCode)';

  factory AppUpdateInfo.fromJson(Map<String, dynamic> data) {
    final rawCode = data['versionCode'] ?? data['buildNumber'];
    final code = rawCode is num
        ? rawCode.toInt()
        : int.tryParse(rawCode?.toString() ?? '') ?? 0;

    return AppUpdateInfo(
      versionName: (data['versionName'] as String?)?.trim() ?? '1.0.0',
      versionCode: code,
      apkUrl: (data['apkUrl'] as String?)?.trim() ?? '',
      sha256: (data['sha256'] as String?)?.trim().toLowerCase() ?? '',
      changelog: (data['changelog'] as String?)?.trim() ?? '',
      forceUpdate: (data['forceUpdate'] as bool?) ?? false,
      publishedAt: DateTime.tryParse((data['publishedAt'] as String?) ?? ''),
    );
  }
}
