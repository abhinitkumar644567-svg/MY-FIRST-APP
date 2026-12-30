import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';

import '../models/mock_test_models.dart';
import 'folder_scan_stub.dart'
    if (dart.library.io) 'folder_scan_io.dart';

/// Auto-detected upload destination derived from folder path, filename, or JSON metadata.
class DetectedUploadTarget {
  const DetectedUploadTarget({
    required this.exam,
    required this.subjectId,
    required this.folderName,
  });

  final TestExamType exam;
  final String subjectId;
  final String folderName;
}

/// Decoded UTF-8 JSON file payload loaded via system file picker or drag-and-drop.
class PickedJsonPayload {
  const PickedJsonPayload({
    required this.fileName,
    required this.byteLength,
    required this.content,
    this.relativePath = '',
    this.folderName = '',
  });

  final String fileName;
  final int byteLength;
  final String content;
  final String relativePath;
  final String folderName;

  /// Human-readable file size (e.g., `820 B`, `42.8 KB`, `1.2 MB`).
  String get formattedSize => CuetJsonFileHelper.formatFileSize(byteLength);
}

/// Safe cross-platform `.json` file selection, folder upload, drag-and-drop
/// validation, and strict UTF-8 decoding (preserving Hindi text and math
/// symbols like `μ`, `ε0`, `Ω`, `√`, `π`).
abstract final class CuetJsonFileHelper {
  /// Optional hard safety limit (20 MiB) to avoid OOM on accidentally picked binaries.
  static const int maxFileBytes = 20 * 1024 * 1024;

  static bool get supportsFolderPicker => !kIsWeb;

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

  /// Auto-detects exam (`CUET_UG` vs `CLASS_12`), canonical subject ID
  /// (`physics`, `chemistry`, `mathematics`, `biology`, `hindi`, `english`, `gat`,
  /// `general_test`), and folderName from path/filename/JSON metadata.
  static DetectedUploadTarget detectTargetFromPathAndJson({
    required String fileName,
    String relativePath = '',
    String folderName = '',
    String? rawJson,
    TestExamType fallbackExam = TestExamType.cuetUg,
    String fallbackSubjectId = 'physics',
  }) {
    String? jsonExam;
    String? jsonSubject;
    String? jsonFolder;
    if (rawJson != null && rawJson.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(rawJson);
        if (decoded is Map) {
          jsonExam = (decoded['track'] ??
                  decoded['trackKey'] ??
                  decoded['exam'] ??
                  decoded['examType'])
              ?.toString()
              .trim();
          jsonSubject =
              (decoded['subject'] ?? decoded['subjectId'])?.toString().trim();
          jsonFolder =
              (decoded['folderName'] ?? decoded['folder'] ?? decoded['chapter'])
                  ?.toString()
                  .trim();
        }
      } catch (_) {}
    }

    final combined = '$relativePath $folderName $fileName ${jsonExam ?? ''}'.toLowerCase();
    TestExamType exam = fallbackExam;
    if (jsonExam != null && jsonExam.isNotEmpty) {
      exam = TestExamType.normalize(jsonExam);
    } else if (combined.contains('class9') ||
        combined.contains('class_9') ||
        combined.contains('class 9') ||
        combined.contains('9th')) {
      exam = TestExamType.class9;
    } else if (combined.contains('class10') ||
        combined.contains('class_10') ||
        combined.contains('class 10') ||
        combined.contains('10th')) {
      exam = TestExamType.class10;
    } else if (combined.contains('class11') ||
        combined.contains('class_11') ||
        combined.contains('class 11') ||
        combined.contains('11th')) {
      exam = TestExamType.class11;
    } else if (combined.contains('class12') ||
        combined.contains('class_12') ||
        combined.contains('class 12') ||
        combined.contains('12th') ||
        combined.contains('board')) {
      exam = TestExamType.class12;
    } else if (combined.contains('compet') ||
        combined.contains('jee') ||
        combined.contains('neet') ||
        combined.contains('pyq') ||
        combined.contains('ssc') ||
        combined.contains('nda')) {
      exam = TestExamType.competitive;
    } else if (combined.contains('cuet')) {
      exam = TestExamType.cuetUg;
    }

    final subjectProbe =
        '${jsonSubject ?? ''} $folderName $relativePath $fileName'.toLowerCase();
    final subjectId = _matchSubjectId(subjectProbe) ?? fallbackSubjectId;
    final resolvedFolder = (jsonFolder != null && jsonFolder.isNotEmpty)
        ? jsonFolder
        : folderName.trim();

    return DetectedUploadTarget(
      exam: exam,
      subjectId: subjectId,
      folderName: resolvedFolder,
    );
  }

  static String? _matchSubjectId(String text) {
    if (text.contains('social_science') ||
        text.contains('social science') ||
        RegExp(r'(^|[^a-z])sst([^a-z]|$)').hasMatch(text) ||
        text.contains('सामाजिक')) {
      return 'social_science';
    }
    if (text.contains('physics') ||
        RegExp(r'(^|[^a-z])phy([^a-z]|$)').hasMatch(text) ||
        text.contains('भौतिक')) {
      return 'physics';
    }
    if (text.contains('chemistry') ||
        RegExp(r'(^|[^a-z])(chem|chm)([^a-z]|$)').hasMatch(text) ||
        text.contains('रसायन')) {
      return 'chemistry';
    }
    if (text.contains('mathematics') ||
        text.contains('maths') ||
        RegExp(r'(^|[^a-z])(math|mat)([^a-z]|$)').hasMatch(text) ||
        text.contains('गणित')) {
      return 'mathematics';
    }
    if (text.contains('biology') ||
        RegExp(r'(^|[^a-z])bio([^a-z]|$)').hasMatch(text) ||
        text.contains('जीव')) {
      return 'biology';
    }
    if (text.contains('science') ||
        RegExp(r'(^|[^a-z])sci([^a-z]|$)').hasMatch(text) ||
        text.contains('विज्ञान')) {
      return 'science';
    }
    if (text.contains('hindi') ||
        RegExp(r'(^|[^a-z])hin([^a-z]|$)').hasMatch(text) ||
        text.contains('हिन्द') ||
        text.contains('हिंद')) {
      return 'hindi';
    }
    if (text.contains('english') ||
        RegExp(r'(^|[^a-z])eng([^a-z]|$)').hasMatch(text) ||
        text.contains('अंग्रेज')) {
      return 'english';
    }
    if (RegExp(r'(^|[^a-z])gat([^a-z]|$)').hasMatch(text) ||
        text.contains('aptitude')) {
      return 'gat';
    }
    if (text.contains('general_awareness') ||
        text.contains('general awareness') ||
        text.contains('current affairs') ||
        RegExp(r'(^|[^a-z])gk([^a-z]|$)').hasMatch(text)) {
      return 'general_awareness';
    }
    if (text.contains('general_test') || text.contains('general test')) {
      return 'general_test';
    }
    return null;
  }

  /// Decodes raw bytes strictly as UTF-8, stripping any optional UTF-8 BOM
  /// so Windows/Excel-exported JSON files with Hindi or math symbols parse cleanly.
  static PickedJsonPayload decodeJsonBytes(
    Uint8List bytes, {
    required String fileName,
    String relativePath = '',
    String folderName = '',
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
      relativePath: relativePath,
      folderName: folderName,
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

  /// Multi-selects multiple `.json` files via `file_picker` (`allowMultiple` is
  /// default on `pickFiles`). Works seamlessly on Android, Web, iOS, and Desktop.
  static Future<List<FolderUploadBatchItem>> pickMultipleJsonFiles({
    TestExamType fallbackExam = TestExamType.cuetUg,
    String fallbackSubjectId = 'physics',
  }) async {
    final files = await FilePicker.pickFiles(
      dialogTitle: 'Select Multiple JSON Test Files',
      type: FileType.custom,
      allowedExtensions: const ['json'],
    );
    if (files.isEmpty) return const [];

    final items = <FolderUploadBatchItem>[];
    for (final f in files) {
      final bytes = await f.readAsBytes();
      items.add(
        _validateRawEntry(
          fileName: f.name,
          relativePath: f.name,
          folderName: '',
          bytes: bytes,
          requireJsonExtension: f.extension != null,
          fallbackExam: fallbackExam,
          fallbackSubjectId: fallbackSubjectId,
        ),
      );
    }
    return items;
  }

  /// Picks an entire folder (on supported IO platforms) and recursively validates
  /// all `.json` files inside it without aborting on any single invalid file.
  static Future<List<FolderUploadBatchItem>> pickJsonFolder({
    TestExamType fallbackExam = TestExamType.cuetUg,
    String fallbackSubjectId = 'physics',
  }) async {
    final dirPath = await FilePicker.getDirectoryPath(
      dialogTitle: 'Select Folder Containing JSON Tests',
    );
    if (dirPath == null || dirPath.trim().isEmpty) return const [];

    final scanned = await scanDirectoryForJsonFiles(dirPath);
    if (scanned.isEmpty) {
      throw const FormatException('No .json files found inside that folder.');
    }

    return scanned
        .map(
          (entry) => _validateRawEntry(
            fileName: entry.fileName,
            relativePath: entry.relativePath,
            folderName: entry.folderName,
            bytes: entry.bytes,
            requireJsonExtension: true,
            fallbackExam: fallbackExam,
            fallbackSubjectId: fallbackSubjectId,
          ),
        )
        .toList();
  }

  static FolderUploadBatchItem _validateRawEntry({
    required String fileName,
    required String relativePath,
    required String folderName,
    required Uint8List bytes,
    required bool requireJsonExtension,
    required TestExamType fallbackExam,
    required String fallbackSubjectId,
  }) {
    try {
      final payload = decodeJsonBytes(
        bytes,
        fileName: fileName,
        relativePath: relativePath,
        folderName: folderName,
        requireJsonExtension: requireJsonExtension,
      );
      final target = detectTargetFromPathAndJson(
        fileName: fileName,
        relativePath: relativePath,
        folderName: folderName,
        rawJson: payload.content,
        fallbackExam: fallbackExam,
        fallbackSubjectId: fallbackSubjectId,
      );
      final parsed = MockTestParser.parseAndValidate(
        payload.content,
        fallbackSubjectId: target.subjectId,
        fallbackTitle: fileName.replaceAll(RegExp(r'\.json$', caseSensitive: false), ''),
        source: 'firebase',
      );
      return FolderUploadBatchItem(
        fileName: fileName,
        relativePath: relativePath,
        folderName: target.folderName,
        byteLength: bytes.length,
        detectedExam: target.exam,
        detectedSubjectId: target.subjectId,
        parsed: parsed,
        duplicateCount: parsed.validation.duplicateIdsInPayload.length,
      );
    } on FormatException catch (e) {
      final target = detectTargetFromPathAndJson(
        fileName: fileName,
        relativePath: relativePath,
        folderName: folderName,
        fallbackExam: fallbackExam,
        fallbackSubjectId: fallbackSubjectId,
      );
      return FolderUploadBatchItem(
        fileName: fileName,
        relativePath: relativePath,
        folderName: target.folderName,
        byteLength: bytes.length,
        detectedExam: target.exam,
        detectedSubjectId: target.subjectId,
        errorMessage: e.message,
      );
    } catch (_) {
      return FolderUploadBatchItem(
        fileName: fileName,
        relativePath: relativePath,
        folderName: folderName,
        byteLength: bytes.length,
        detectedExam: fallbackExam,
        detectedSubjectId: fallbackSubjectId,
        errorMessage: 'Unreadable JSON file.',
      );
    }
  }
}
