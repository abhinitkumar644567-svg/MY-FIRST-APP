import 'dart:io';
import 'dart:typed_data';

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

/// Recursively collects all `.json` files inside [dirPath] on IO platforms.
Future<List<ScannedJsonEntry>> scanDirectoryForJsonFiles(String dirPath) async {
  final root = Directory(dirPath);
  if (!await root.exists()) {
    throw const FormatException('Selected folder does not exist.');
  }

  final rootName = root.uri.pathSegments
      .where((s) => s.isNotEmpty)
      .fold<String>('', (_, s) => s);
  final out = <ScannedJsonEntry>[];

  await for (final entity in root.list(recursive: true, followLinks: false)) {
    if (entity is! File) continue;
    final path = entity.path;
    if (!path.toLowerCase().endsWith('.json')) continue;

    final fileName = path.split(Platform.pathSeparator).last;
    final relative = path.startsWith(dirPath)
        ? path.substring(dirPath.length).replaceFirst(RegExp(r'^[/\\]+'), '')
        : fileName;
    final parentParts = entity.parent.path.split(Platform.pathSeparator)
      ..removeWhere((s) => s.isEmpty);
    final folderName =
        parentParts.isNotEmpty ? parentParts.last : (rootName.isNotEmpty ? rootName : '');
    final bytes = await entity.readAsBytes();
    out.add(
      ScannedJsonEntry(
        fileName: fileName,
        relativePath: relative,
        folderName: folderName,
        bytes: bytes,
      ),
    );
  }

  out.sort((a, b) => a.relativePath.compareTo(b.relativePath));
  return out;
}
