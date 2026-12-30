import 'dart:typed_data';

/// Stub folder scanner for Web where arbitrary directory traversal is unavailable.
class ScannedJsonEntry {
  const ScannedJsonEntry({
    required this.fileName,
    required this.relativePath,
    required this.folderName,
    required this.bytes,
  });

  final String fileName;
  final String relativePath;
  final String folderName;
  final Uint8List bytes;
}

Future<List<ScannedJsonEntry>> scanDirectoryForJsonFiles(String dirPath) async {
  throw UnsupportedError(
    'Direct folder scanning is not available on this platform. Use multi-select JSON files instead.',
  );
}
