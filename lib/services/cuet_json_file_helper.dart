import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

/// Decoded UTF-8 JSON file payload loaded via system file picker or drag-and-drop.
class PickedJsonPayload {
  const PickedJsonPayload({
    required this.fileName,
    required this.byteLength,
    required this.content,
  });

  final String fileName;
  final int byteLength;
  final String content;

  /// Human-readable file size (e.g., `820 B`, `42.8 KB`, `1.2 MB`).
  String get formattedSize => CuetJsonFileHelper.formatFileSize(byteLength);
}

/// Safe cross-platform `.json` file selection, drag-and-drop validation, and
/// strict UTF-8 decoding (preserving Hindi text and math symbols like `μ`,
/// `ε0`, `Ω`, `√`, `π`).
abstract final class CuetJsonFileHelper {
  /// Optional hard safety limit (20 MiB) to avoid OOM on accidentally picked binaries.
  static const int maxFileBytes = 20 * 1024 * 1024;

  static bool isSupportedJsonFileName(String name) =>
      name.trim().toLowerCase().endsWith('.json');

  static String formatFileSize(int bytes) {
    if (bytes < 0) return '0 B';
    if (bytes < 1024) return '$bytes B';
    final kb = bytes / 1024;
    if (kb < 1024) return '${kb.toStringAsFixed(kb >= 100 ? 0 : 1)} KB';
    final mb = kb / 1024;
    return '${mb.toStringAsFixed(mb >= 10 ? 1 : 2)} MB';
  }

  /// Decodes raw bytes strictly as UTF-8, stripping any optional UTF-8 BOM
  /// so Windows/Excel-exported JSON files with Hindi or math symbols parse cleanly.
  static PickedJsonPayload decodeJsonBytes(
    Uint8List bytes, {
    required String fileName,
    bool requireJsonExtension = true,
  }) {
    final cleanName = fileName.trim().isEmpty ? 'test.json' : fileName.trim();
    if (requireJsonExtension && !isSupportedJsonFileName(cleanName)) {
      throw const FormatException(
        'Please select a valid .json file.',
      );
    }
    if (bytes.isEmpty) {
      throw const FormatException('The selected JSON file is empty.');
    }
    if (bytes.length > maxFileBytes) {
      throw const FormatException(
        'JSON file is too large (max 20 MB). Split it into smaller batches.',
      );
    }

    // Strip UTF-8 BOM (EF BB BF) if present.
    final startOffset =
        bytes.length >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF
            ? 3
            : 0;
    final view = startOffset == 0
        ? bytes
        : Uint8List.sublistView(bytes, startOffset);

    final String content;
    try {
      content = utf8.decode(view, allowMalformed: false);
    } on FormatException {
      throw const FormatException(
        'File encoding must be UTF-8 (to preserve Hindi and math symbols).',
      );
    }

    if (content.trim().isEmpty) {
      throw const FormatException('The selected JSON file is empty.');
    }

    return PickedJsonPayload(
      fileName: cleanName,
      byteLength: bytes.length,
      content: content,
    );
  }

  /// Opens the native system file manager (Android/iOS/Web/Desktop) to pick a
  /// single `.json` file and returns its UTF-8 decoded payload, or `null` if cancelled.
  static Future<PickedJsonPayload?> pickJsonFile() async {
    final picked = await FilePicker.pickFile(
      dialogTitle: 'Select JSON Test File',
      type: FileType.custom,
      allowedExtensions: const ['json'],
    );
    if (picked == null) return null;

    final bytes = await picked.readAsBytes();
    return decodeJsonBytes(
      bytes,
      fileName: picked.name,
      // Android SAF pickers occasionally omit or rename extensions on cached URIs.
      requireJsonExtension: picked.extension != null,
    );
  }
}
