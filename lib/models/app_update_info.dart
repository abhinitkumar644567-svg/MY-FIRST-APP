/// Parsed update manifest from `version.json` or GitHub Releases API.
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

  String get displayVersion =>
      versionCode > 0 ? 'v$versionName (build $versionCode)' : 'v$versionName';

  /// Parses release tags such as `v1.0.0-b107`, `v1.2.3+110`, or `1.2.3`.
  static ({String versionName, int versionCode}) parseTag(String rawTag) {
    final tag = rawTag.trim();
    final buildMatch =
        RegExp(r'^v?(\d+(?:\.\d+){0,2})(?:[-+](?:b|build\.?)?(\d+))?$')
            .firstMatch(tag);
    if (buildMatch != null) {
      final name = buildMatch.group(1) ?? '1.0.0';
      final code = int.tryParse(buildMatch.group(2) ?? '') ?? 0;
      return (versionName: name, versionCode: code);
    }
    final fallbackNum = RegExp(r'(\d+(?:\.\d+){0,2})').firstMatch(tag);
    final trailingBuild = RegExp(r'(?:[-+]b?(\d+))$').firstMatch(tag);
    return (
      versionName: fallbackNum?.group(1) ?? '1.0.0',
      versionCode: int.tryParse(trailingBuild?.group(1) ?? '') ?? 0,
    );
  }

  /// Compares two semantic version strings (e.g., `1.1.0` vs `1.0.9`).
  /// Returns > 0 if [a] > [b], < 0 if [a] < [b], or 0 if equal.
  static int compareSemver(String a, String b) {
    List<int> parts(String v) {
      final cleaned = v.trim().replaceFirst(RegExp(r'^v'), '').split(RegExp(r'[-+]')).first;
      return cleaned
          .split('.')
          .map((seg) => int.tryParse(seg.trim()) ?? 0)
          .toList();
    }

    final pa = parts(a);
    final pb = parts(b);
    final maxLen = pa.length > pb.length ? pa.length : pb.length;
    for (var i = 0; i < maxLen; i++) {
      final va = i < pa.length ? pa[i] : 0;
      final vb = i < pb.length ? pb[i] : 0;
      if (va != vb) return va.compareTo(vb);
    }
    return 0;
  }

  /// Returns true when this manifest represents a newer build than the
  /// currently installed app. Prefers numeric `versionCode` comparison when
  /// both codes are positive and distinct; falls back to semver otherwise.
  bool isNewerThan({
    required int installedCode,
    String installedVersion = '',
  }) {
    if (apkUrl.trim().isEmpty || !apkUrl.trim().startsWith('https://')) {
      return false;
    }
    if (versionCode > 0 && installedCode > 0) {
      if (versionCode != installedCode) {
        return versionCode > installedCode;
      }
      return installedVersion.isNotEmpty &&
          compareSemver(versionName, installedVersion) > 0;
    }
    if (versionCode > 0 && installedCode <= 0) {
      return true;
    }
    return installedVersion.isNotEmpty &&
        compareSemver(versionName, installedVersion) > 0;
  }

  factory AppUpdateInfo.fromJson(Map<String, dynamic> data) {
    final rawCode = data['versionCode'] ?? data['buildNumber'];
    var code = rawCode is num
        ? rawCode.toInt()
        : int.tryParse(rawCode?.toString() ?? '') ?? 0;

    var name = (data['versionName'] as String?)?.trim() ?? '';
    final rawTag = (data['tagName'] ?? data['tag_name'] ?? '').toString().trim();
    if (rawTag.isNotEmpty) {
      final parsed = parseTag(rawTag);
      if (name.isEmpty) name = parsed.versionName;
      if (code <= 0) code = parsed.versionCode;
    }
    if (name.isEmpty) name = '1.0.0';

    final rawSha = (data['sha256'] as String?)?.trim().toLowerCase() ?? '';
    final cleanSha =
        RegExp(r'^[0-9a-f]{64}$').hasMatch(rawSha) || rawSha.isNotEmpty
            ? rawSha
            : '';

    return AppUpdateInfo(
      versionName: name,
      versionCode: code,
      apkUrl: (data['apkUrl'] as String?)?.trim() ?? '',
      sha256: cleanSha,
      changelog: (data['changelog'] as String?)?.trim() ?? '',
      forceUpdate: data['forceUpdate'] == true,
      publishedAt: DateTime.tryParse((data['publishedAt'] as String?) ?? ''),
    );
  }

  /// Parses a GitHub Releases REST API `/releases/latest` response so updates
  /// are still detected even if `version.json` was not committed to `main`.
  static AppUpdateInfo? fromGitHubRelease(Map<String, dynamic> release) {
    final tag = (release['tag_name'] as String?)?.trim() ?? '';
    if (tag.isEmpty) return null;
    final parsed = parseTag(tag);

    final rawAssets = release['assets'];
    if (rawAssets is! List) return null;
    String apkUrl = '';
    for (final entry in rawAssets) {
      if (entry is! Map<String, dynamic>) continue;
      final name = (entry['name'] as String?)?.toLowerCase() ?? '';
      final url = (entry['browser_download_url'] as String?)?.trim() ?? '';
      if (name.endsWith('.apk') && url.startsWith('https://')) {
        apkUrl = url;
        break;
      }
    }
    if (apkUrl.isEmpty) return null;

    final body = (release['body'] as String?)?.trim() ?? '';
    final shaMatch = RegExp(r'sha256[:\s]+([0-9a-fA-F]{64})').firstMatch(body);
    return AppUpdateInfo(
      versionName: parsed.versionName,
      versionCode: parsed.versionCode,
      apkUrl: apkUrl,
      sha256: shaMatch?.group(1)?.toLowerCase() ?? '',
      changelog: body,
      forceUpdate: false,
      publishedAt: DateTime.tryParse((release['published_at'] as String?) ?? ''),
    );
  }
}
