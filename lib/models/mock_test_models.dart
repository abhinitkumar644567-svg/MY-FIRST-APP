import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';

/// A single MCQ parsed dynamically from Firebase JSON or an imported JSON file.
/// Zero questions or answer keys are hardcoded in the APK.
class MockTestQuestion {
  const MockTestQuestion({
    required this.id,
    required this.prompt,
    required this.options,
    this.correctIndex,
    this.explanation,
    this.section,
    this.marks = 5,
    this.negativeMarks = 1.0,
  });

  final String id;
  final String prompt;
  final List<String> options;
  final int? correctIndex;
  final String? explanation;
  final String? section;
  final int marks;
  final double negativeMarks;

  bool get hasAnswerKey =>
      correctIndex != null && correctIndex! >= 0 && correctIndex! < options.length;

  Map<String, dynamic> toJson() => {
        'id': id,
        'prompt': prompt,
        'options': options,
        if (correctIndex != null) 'correctIndex': correctIndex,
        if (explanation != null && explanation!.isNotEmpty)
          'explanation': explanation,
        if (section != null && section!.isNotEmpty) 'section': section,
        'marks': marks,
        'negativeMarks': negativeMarks,
      };

  factory MockTestQuestion.fromJson(Map<String, dynamic> map, {int index = 0}) {
    final rawPrompt = map['prompt'] ??
        map['question'] ??
        map['q'] ??
        map['text'] ??
        map['statement'];
    final prompt = rawPrompt?.toString().trim() ?? '';
    if (prompt.isEmpty) {
      throw FormatException('Question ${index + 1} is missing question text.');
    }

    final options = _normalizeOptions(map['options'] ?? map['choices'] ?? map['opts']);
    if (options.length < 2) {
      throw FormatException(
        'Question ${index + 1} must include at least 2 options.',
      );
    }

    final rawCorrect = map['correctIndex'] ??
        map['answerIndex'] ??
        map['correct_index'] ??
        map['correctAnswer'] ??
        map['answer'] ??
        map['correct'];
    final correctIndex = _resolveCorrectIndex(rawCorrect, options);

    final rawExplanation = map['explanation'] ?? map['solution'] ?? map['hint'];
    final explanation = rawExplanation?.toString().trim();
    final rawSection = map['section'] ?? map['topic'] ?? map['subject'];
    final section = rawSection?.toString().trim();
    final marks = (map['marks'] is num)
        ? (map['marks'] as num).toInt().clamp(1, 100)
        : 5;
    final negativeMarks = (map['negativeMarks'] is num)
        ? (map['negativeMarks'] as num).toDouble().clamp(0.0, 20.0)
        : (map['negative_marks'] is num)
            ? (map['negative_marks'] as num).toDouble().clamp(0.0, 20.0)
            : 1.0;

    final rawId = (map['id'] ?? map['qid'])?.toString().trim();
    return MockTestQuestion(
      id: (rawId != null && rawId.isNotEmpty) ? rawId : 'q_${index + 1}',
      prompt: prompt,
      options: options,
      correctIndex: correctIndex,
      explanation: (explanation != null && explanation.isNotEmpty)
          ? explanation
          : null,
      section: (section != null && section.isNotEmpty) ? section : null,
      marks: marks,
      negativeMarks: negativeMarks,
    );
  }

  static List<String> _normalizeOptions(Object? raw) {
    if (raw is List) {
      return raw
          .map((e) => e?.toString().trim() ?? '')
          .where((s) => s.isNotEmpty)
          .take(6)
          .toList();
    }
    if (raw is Map) {
      final entries = raw.entries.toList()
        ..sort((a, b) => a.key.toString().compareTo(b.key.toString()));
      return entries
          .map((e) => e.value?.toString().trim() ?? '')
          .where((s) => s.isNotEmpty)
          .take(6)
          .toList();
    }
    return const [];
  }

  static int? _resolveCorrectIndex(Object? raw, List<String> options) {
    if (raw == null) return null;
    if (raw is int) {
      if (raw >= 0 && raw < options.length) return raw;
      return null;
    }
    if (raw is num) {
      final idx = raw.toInt();
      if (idx >= 0 && idx < options.length) return idx;
      return null;
    }
    final text = raw.toString().trim();
    if (text.isEmpty) return null;

    // Exact letter match: "A" -> 0, "B" -> 1, ...
    if (text.length == 1) {
      final code = text.toUpperCase().codeUnitAt(0) - 65;
      if (code >= 0 && code < options.length) return code;
      final numIdx = int.tryParse(text);
      if (numIdx != null && numIdx >= 0 && numIdx < options.length) {
        return numIdx;
      }
    }

    final parsedInt = int.tryParse(text);
    if (parsedInt != null && parsedInt >= 0 && parsedInt < options.length) {
      return parsedInt;
    }

    // Exact option text match (case-insensitive)
    final lower = text.toLowerCase();
    final matchIdx = options.indexWhere((o) => o.toLowerCase() == lower);
    if (matchIdx >= 0) return matchIdx;

    return null;
  }
}

/// How imported CUET JSON questions are stored in Firestore.
enum CuetImportMode {
  /// Always creates a new unique `cuetTests/{testId}` set (never overwrites).
  newTest,

  /// Merges questions into an existing `cuetTests/{testId}` subcollection.
  appendToExisting,
}

/// Conflict policy when a question `id` already exists in the target test.
enum CuetDuplicateStrategy {
  /// Leave existing question doc untouched and only add brand-new IDs.
  skip,

  /// Update matching question doc via `SetOptions(merge: true)`.
  overwrite,
}

/// Validation report shown in the CUET Admin Importer before uploading.
class CuetImportValidation {
  const CuetImportValidation({
    required this.questionCount,
    required this.fourOptionCount,
    required this.missingAnswerCount,
    required this.missingIdCount,
    required this.duplicateIdsInPayload,
    required this.warnings,
    this.existingDuplicateIds = const [],
    this.detectedSubject,
    this.detectedExam = 'CUET UG',
  });

  final int questionCount;
  final int fourOptionCount;
  final int missingAnswerCount;
  final int missingIdCount;
  final List<String> duplicateIdsInPayload;
  final List<String> existingDuplicateIds;
  final List<String> warnings;
  final String? detectedSubject;
  final String detectedExam;

  bool get hasDuplicatesInPayload => duplicateIdsInPayload.isNotEmpty;
  bool get hasExistingDuplicates => existingDuplicateIds.isNotEmpty;
  bool get allFourOptions => fourOptionCount == questionCount;

  String summaryLine({required CuetImportMode mode, String? targetTitle}) {
    final target = mode == CuetImportMode.appendToExisting
        ? 'Append to "${targetTitle ?? 'existing test'}"'
        : 'Save as new set';
    return '$questionCount question${questionCount == 1 ? '' : 's'} detected — $target';
  }
}

/// Combined parsed test payload + pre-upload validation report.
class CuetParsedImport {
  const CuetParsedImport({
    required this.definition,
    required this.validation,
  });

  final MockTestDefinition definition;
  final CuetImportValidation validation;
}

/// Live progress snapshot emitted while committing chunked Firestore WriteBatches.
class CuetImportProgress {
  const CuetImportProgress({
    required this.completedQuestions,
    required this.totalQuestions,
    required this.completedBatches,
    required this.totalBatches,
    required this.phaseLabel,
  });

  final int completedQuestions;
  final int totalQuestions;
  final int completedBatches;
  final int totalBatches;
  final String phaseLabel;

  double get fraction => totalQuestions <= 0
      ? 0.0
      : (completedQuestions / totalQuestions).clamp(0.0, 1.0);
}

/// Outcome returned after an additive or merge CUET JSON import.
class CuetImportResult {
  const CuetImportResult({
    required this.testId,
    required this.title,
    required this.subjectId,
    required this.mode,
    required this.addedCount,
    required this.updatedCount,
    required this.skippedCount,
    required this.totalQuestionsInTest,
    required this.batchesCommitted,
  });

  final String testId;
  final String title;
  final String subjectId;
  final CuetImportMode mode;
  final int addedCount;
  final int updatedCount;
  final int skippedCount;
  final int totalQuestionsInTest;
  final int batchesCommitted;
}

/// Lightweight metadata entry for a published CUET test/set listed in real time.
/// Questions live inside `cuetTests/{id}/questions/{questionId}` (no 1 MiB cap).
class CuetTestSummary {
  const CuetTestSummary({
    required this.id,
    required this.title,
    required this.subjectId,
    this.chapter = '',
    this.folderName = '',
    this.description = '',
    this.exam = 'CUET_UG',
    this.durationMinutes = MockTestDefinition.fixedDurationMinutes,
    this.durationSeconds = MockTestDefinition.fixedDurationSeconds,
    this.totalQuestions = 0,
    this.totalMarks = 0,
    this.order = 0,
    this.slotNumber,
    this.batchCount = 1,
    this.isPublished = true,
    this.isActive = true,
    this.sourceCollection = 'cuetTests',
    this.jsonUrl,
    this.inlineQuestions = const [],
    this.createdAt,
    this.updatedAt,
    this.bestScore,
    this.bestTotal,
    this.completed = false,
  });

  final String id;
  final String title;
  final String subjectId;
  final String chapter;
  final String folderName;
  final String description;
  final String exam;
  final int durationMinutes;
  final int durationSeconds;
  final int totalQuestions;
  final int totalMarks;
  final int order;
  final int? slotNumber;
  final int batchCount;
  final bool isPublished;
  final bool isActive;
  final String sourceCollection; // 'cuetTests' | 'cuetSubjects' | 'local'
  final String? jsonUrl;
  final List<MockTestQuestion> inlineQuestions;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final int? bestScore;
  final int? bestTotal;
  final bool completed;

  bool get hasInlineQuestions => inlineQuestions.isNotEmpty;
  bool get hasQuestions =>
      totalQuestions > 0 ||
      inlineQuestions.isNotEmpty ||
      (jsonUrl != null && jsonUrl!.trim().isNotEmpty);

  CuetTestSummary copyWith({
    int? bestScore,
    int? bestTotal,
    bool? completed,
  }) {
    return CuetTestSummary(
      id: id,
      title: title,
      subjectId: subjectId,
      chapter: chapter,
      folderName: folderName,
      description: description,
      exam: exam,
      durationMinutes: durationMinutes,
      durationSeconds: durationSeconds,
      totalQuestions: totalQuestions,
      totalMarks: totalMarks,
      order: order,
      slotNumber: slotNumber,
      batchCount: batchCount,
      isPublished: isPublished,
      isActive: isActive,
      sourceCollection: sourceCollection,
      jsonUrl: jsonUrl,
      inlineQuestions: inlineQuestions,
      createdAt: createdAt,
      updatedAt: updatedAt,
      bestScore: bestScore ?? this.bestScore,
      bestTotal: bestTotal ?? this.bestTotal,
      completed: completed ?? this.completed,
    );
  }
}

/// Complete playable Mock Test converted dynamically from JSON.
/// Default timer is strictly fixed to 60 minutes (3600 seconds).
class MockTestDefinition {
  const MockTestDefinition({
    required this.id,
    required this.title,
    required this.subjectId,
    this.description = '',
    this.chapter = '',
    this.folderName = '',
    this.exam = 'CUET_UG',
    this.order = 0,
    this.durationSeconds = fixedDurationSeconds,
    this.slotNumber,
    this.source = 'json_import',
    required this.questions,
    this.updatedAt,
  });

  static const int fixedDurationSeconds = 3600; // 1 hour (60 minutes)
  static const int fixedDurationMinutes = 60;

  final String id;
  final String title;
  final String subjectId;
  final String description;
  final String chapter;
  final String folderName;
  final String exam;
  final int order;
  final int durationSeconds;
  final int? slotNumber;
  final String source; // 'firebase' | 'storage' | 'json_import'
  final List<MockTestQuestion> questions;
  final DateTime? updatedAt;

  int get totalMarks => questions.fold(0, (acc, q) => acc + q.marks);

  MockTestDefinition copyWith({
    String? id,
    String? title,
    String? subjectId,
    String? description,
    String? chapter,
    String? folderName,
    String? exam,
    int? order,
    int? durationSeconds,
    int? slotNumber,
    String? source,
    List<MockTestQuestion>? questions,
    DateTime? updatedAt,
  }) {
    return MockTestDefinition(
      id: id ?? this.id,
      title: title ?? this.title,
      subjectId: subjectId ?? this.subjectId,
      description: description ?? this.description,
      chapter: chapter ?? this.chapter,
      folderName: folderName ?? this.folderName,
      exam: exam ?? this.exam,
      order: order ?? this.order,
      durationSeconds: durationSeconds ?? this.durationSeconds,
      slotNumber: slotNumber ?? this.slotNumber,
      source: source ?? this.source,
      questions: questions ?? this.questions,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'subjectId': subjectId,
        'description': description,
        if (chapter.isNotEmpty) 'chapter': chapter,
        if (folderName.isNotEmpty) 'folderName': folderName,
        'exam': exam,
        'order': order,
        'durationSeconds': durationSeconds,
        if (slotNumber != null) 'slotNumber': slotNumber,
        'source': source,
        'questions': questions.map((q) => q.toJson()).toList(),
        if (updatedAt != null) 'updatedAt': updatedAt!.toIso8601String(),
      };

  factory MockTestDefinition.fromJson(Map<String, dynamic> map) {
    final rawQuestions = map['questions'];
    final questions = rawQuestions is List
        ? List<MockTestQuestion>.generate(
            rawQuestions.length,
            (i) {
              final item = rawQuestions[i];
              if (item is! Map) {
                throw FormatException('Question ${i + 1} is not a valid object.');
              }
              return MockTestQuestion.fromJson(
                Map<String, dynamic>.from(item),
                index: i,
              );
            },
          )
        : const <MockTestQuestion>[];

    final rawDate = map['updatedAt'];
    DateTime? updatedAt;
    if (rawDate is Timestamp) {
      updatedAt = rawDate.toDate();
    } else if (rawDate is String) {
      updatedAt = DateTime.tryParse(rawDate);
    }

    return MockTestDefinition(
      id: (map['id'] as String?)?.trim().isNotEmpty == true
          ? (map['id'] as String).trim()
          : 'mock_${DateTime.now().millisecondsSinceEpoch}',
      title: (map['title'] as String?)?.trim().isNotEmpty == true
          ? (map['title'] as String).trim()
          : 'Mock Test',
      subjectId: (map['subjectId'] as String?)?.trim() ?? 'general_test',
      description: (map['description'] as String?)?.trim() ?? '',
      chapter: (map['chapter'] as String?)?.trim() ?? '',
      folderName: (map['folderName'] as String?)?.trim() ?? '',
      exam: (map['exam'] as String?)?.trim().isNotEmpty == true
          ? (map['exam'] as String).trim()
          : 'CUET_UG',
      order: (map['order'] as num?)?.toInt() ?? 0,
      durationSeconds: fixedDurationSeconds,
      slotNumber: (map['slotNumber'] as num?)?.toInt(),
      source: (map['source'] as String?) ?? 'json_import',
      questions: questions,
      updatedAt: updatedAt,
    );
  }
}

/// Converts raw JSON strings or decoded JSON objects into playable
/// [MockTestDefinition] objects with strict validation and clear errors.
abstract final class MockTestParser {
  static const int maxQuestionsPerBatch = 2000;

  /// Parses raw JSON and returns both normalized definition and validation report.
  static CuetParsedImport parseAndValidate(
    String rawJson, {
    required String fallbackSubjectId,
    String? fallbackTitle,
    String? fallbackId,
    int? slotNumber,
    String source = 'json_import',
  }) {
    final trimmed = rawJson.trim();
    if (trimmed.isEmpty) {
      throw const FormatException('Please paste or provide a JSON test file.');
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(trimmed);
    } on FormatException {
      throw const FormatException(
        'Invalid JSON format. Check brackets, quotes, and commas.',
      );
    }

    return parseDecodedAndValidate(
      decoded,
      fallbackSubjectId: fallbackSubjectId,
      fallbackTitle: fallbackTitle,
      fallbackId: fallbackId,
      slotNumber: slotNumber,
      source: source,
    );
  }

  static CuetParsedImport parseDecodedAndValidate(
    Object? decoded, {
    required String fallbackSubjectId,
    String? fallbackTitle,
    String? fallbackId,
    int? slotNumber,
    String source = 'json_import',
  }) {
    Map<String, dynamic> root = const {};
    List<dynamic>? rawQuestions;

    if (decoded is List) {
      rawQuestions = decoded;
    } else if (decoded is Map) {
      final map = Map<String, dynamic>.from(decoded);
      if (map['test'] is Map) {
        root = Map<String, dynamic>.from(map['test'] as Map);
      } else if (map['mockTest'] is Map) {
        root = Map<String, dynamic>.from(map['mockTest'] as Map);
      } else {
        root = map;
      }

      for (final key in ['questions', 'items', 'notes', 'mcqs', 'data']) {
        final candidate = root[key];
        if (candidate is List) {
          rawQuestions = candidate;
          break;
        }
      }
    } else {
      throw const FormatException('JSON must be an object or array of questions.');
    }

    if (rawQuestions == null || rawQuestions.isEmpty) {
      throw const FormatException(
        'No questions found. Include a "questions" array in the JSON.',
      );
    }

    if (rawQuestions.length > maxQuestionsPerBatch) {
      throw const FormatException(
        'A single JSON import can contain at most $maxQuestionsPerBatch questions. Split it into smaller batches.',
      );
    }

    final questions = <MockTestQuestion>[];
    final seenIds = <String>{};
    final duplicateIds = <String>[];
    var fourOptionCount = 0;
    var missingAnswerCount = 0;
    var missingIdCount = 0;
    final warnings = <String>[];

    for (var i = 0; i < rawQuestions.length; i++) {
      final entry = rawQuestions[i];
      if (entry is! Map) {
        throw FormatException('Question ${i + 1} must be a JSON object.');
      }
      final entryMap = Map<String, dynamic>.from(entry);
      final rawExplicitId = (entryMap['id'] ?? entryMap['qid'])?.toString().trim();
      if (rawExplicitId == null || rawExplicitId.isEmpty) {
        missingIdCount++;
      }

      final q = MockTestQuestion.fromJson(entryMap, index: i);
      if (q.options.length == 4) {
        fourOptionCount++;
      }
      if (!q.hasAnswerKey) {
        missingAnswerCount++;
      }
      if (rawExplicitId != null && rawExplicitId.isNotEmpty) {
        if (!seenIds.add(rawExplicitId)) {
          duplicateIds.add(rawExplicitId);
        }
      }
      questions.add(q);
    }

    final nonFourCount = questions.length - fourOptionCount;
    if (nonFourCount > 0) {
      warnings.add(
        '$nonFourCount question${nonFourCount == 1 ? '' : 's'} do not have exactly 4 options.',
      );
    }
    if (missingAnswerCount > 0) {
      warnings.add(
        '$missingAnswerCount question${missingAnswerCount == 1 ? '' : 's'} are missing a valid answerIndex/answer.',
      );
    }
    if (duplicateIds.isNotEmpty) {
      warnings.add(
        '${duplicateIds.length} duplicate ID${duplicateIds.length == 1 ? '' : 's'} found inside this JSON.',
      );
    }
    if (missingIdCount > 0) {
      warnings.add(
        '$missingIdCount question${missingIdCount == 1 ? '' : 's'} have no ID (auto-IDs will be assigned).',
      );
    }

    final rawId = (root['id'] ?? root['testId'])?.toString().trim();
    final safeId = (rawId != null && rawId.isNotEmpty)
        ? rawId
        : (fallbackId != null && fallbackId.trim().isNotEmpty)
            ? fallbackId.trim()
            : '${fallbackSubjectId}_set_${DateTime.now().millisecondsSinceEpoch}';

    final rawTitle = (root['title'] ?? root['name'])?.toString().trim();
    final title = (rawTitle != null && rawTitle.isNotEmpty)
        ? rawTitle
        : (fallbackTitle != null && fallbackTitle.trim().isNotEmpty)
            ? fallbackTitle.trim()
            : (slotNumber != null ? 'Test $slotNumber' : 'CUET Mock Test');

    final rawDesc =
        (root['description'] ?? root['subtitle'] ?? root['instructions'])
            ?.toString()
            .trim() ??
        '';
    final rawChapter = (root['chapter'] ?? root['topic'])?.toString().trim() ?? '';
    final rawExam = (root['exam'] ?? root['examName'])?.toString().trim();
    final resolvedExam =
        (rawExam != null && rawExam.isNotEmpty) ? rawExam : 'CUET UG';
    final resolvedOrder = (root['order'] is num)
        ? (root['order'] as num).toInt()
        : (slotNumber ?? 0);
    final resolvedSlot = slotNumber ??
        ((root['slotNumber'] is num) ? (root['slotNumber'] as num).toInt() : null);

    final definition = MockTestDefinition(
      id: safeId,
      title: title,
      subjectId: fallbackSubjectId,
      description: rawDesc,
      chapter: rawChapter,
      exam: resolvedExam,
      order: resolvedOrder,
      // Always enforce the fixed 1-hour (3600s) mock test countdown timer.
      durationSeconds: MockTestDefinition.fixedDurationSeconds,
      slotNumber: resolvedSlot,
      source: source,
      questions: questions,
      updatedAt: DateTime.now(),
    );

    final rawDetectedSubject =
        (root['subject'] ?? root['subjectId'])?.toString().trim();
    final validation = CuetImportValidation(
      questionCount: questions.length,
      fourOptionCount: fourOptionCount,
      missingAnswerCount: missingAnswerCount,
      missingIdCount: missingIdCount,
      duplicateIdsInPayload: duplicateIds,
      warnings: warnings,
      detectedSubject: (rawDetectedSubject != null && rawDetectedSubject.isNotEmpty)
          ? rawDetectedSubject
          : null,
      detectedExam: resolvedExam,
    );

    return CuetParsedImport(definition: definition, validation: validation);
  }

  static MockTestDefinition parseJsonString(
    String rawJson, {
    required String fallbackSubjectId,
    String? fallbackTitle,
    String? fallbackId,
    int? slotNumber,
    String source = 'json_import',
  }) {
    return parseAndValidate(
      rawJson,
      fallbackSubjectId: fallbackSubjectId,
      fallbackTitle: fallbackTitle,
      fallbackId: fallbackId,
      slotNumber: slotNumber,
      source: source,
    ).definition;
  }

  static MockTestDefinition parseDecoded(
    Object? decoded, {
    required String fallbackSubjectId,
    String? fallbackTitle,
    String? fallbackId,
    int? slotNumber,
    String source = 'json_import',
  }) {
    return parseDecodedAndValidate(
      decoded,
      fallbackSubjectId: fallbackSubjectId,
      fallbackTitle: fallbackTitle,
      fallbackId: fallbackId,
      slotNumber: slotNumber,
      source: source,
    ).definition;
  }
}

/// Editable subject card metadata inside Study -> CUET टेस्ट.
/// Contains zero questions or answer keys.
class CuetSubjectConfig {
  const CuetSubjectConfig({
    required this.id,
    required this.name,
    required this.shortLabel,
    this.description = '',
    this.iconKey = 'book',
    this.colorHex = '#2563EB',
    this.order = 0,
    this.slotCount = defaultSlotCount,
  });

  static const int minSlots = 10;
  static const int maxSlots = 15;
  static const int defaultSlotCount = 12;

  final String id;
  final String name;
  final String shortLabel;
  final String description;
  final String iconKey;
  final String colorHex;
  final int order;
  final int slotCount;

  int get clampedSlotCount => slotCount.clamp(minSlots, maxSlots);

  CuetSubjectConfig copyWith({
    String? name,
    String? shortLabel,
    String? description,
    String? iconKey,
    String? colorHex,
    int? order,
    int? slotCount,
  }) {
    return CuetSubjectConfig(
      id: id,
      name: name ?? this.name,
      shortLabel: shortLabel ?? this.shortLabel,
      description: description ?? this.description,
      iconKey: iconKey ?? this.iconKey,
      colorHex: colorHex ?? this.colorHex,
      order: order ?? this.order,
      slotCount: (slotCount ?? this.slotCount).clamp(minSlots, maxSlots),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'shortLabel': shortLabel,
        'description': description,
        'iconKey': iconKey,
        'colorHex': colorHex,
        'order': order,
        'slotCount': clampedSlotCount,
      };

  factory CuetSubjectConfig.fromJson(
    Map<String, dynamic> data, {
    String? fallbackId,
    int fallbackOrder = 0,
  }) {
    final id = (data['id'] as String?)?.trim().isNotEmpty == true
        ? (data['id'] as String).trim()
        : (fallbackId ?? 'subject_$fallbackOrder');
    final name = (data['name'] as String?)?.trim().isNotEmpty == true
        ? (data['name'] as String).trim()
        : 'Subject ${fallbackOrder + 1}';
    final shortLabel = (data['shortLabel'] as String?)?.trim().isNotEmpty == true
        ? (data['shortLabel'] as String).trim()
        : (name.length > 4 ? name.substring(0, 4).toUpperCase() : name.toUpperCase());
    final rawSlots = (data['slotCount'] as num?)?.toInt() ?? defaultSlotCount;
    return CuetSubjectConfig(
      id: id,
      name: name,
      shortLabel: shortLabel,
      description: (data['description'] as String?)?.trim() ?? '',
      iconKey: (data['iconKey'] as String?)?.trim() ?? 'book',
      colorHex: (data['colorHex'] as String?)?.trim() ?? '#2563EB',
      order: (data['order'] as num?)?.toInt() ?? fallbackOrder,
      slotCount: rawSlots.clamp(minSlots, maxSlots),
    );
  }

  /// Editable default 6 subject containers (names only — no questions/answers).
  static const List<CuetSubjectConfig> defaults = [
    CuetSubjectConfig(
      id: 'english',
      name: 'English',
      shortLabel: 'ENG',
      description: 'Reading comprehension & grammar',
      iconKey: 'text',
      colorHex: '#2563EB',
      order: 0,
      slotCount: 12,
    ),
    CuetSubjectConfig(
      id: 'general_test',
      name: 'General Test',
      shortLabel: 'GT',
      description: 'Reasoning, aptitude & GK',
      iconKey: 'compass',
      colorHex: '#7C3AED',
      order: 1,
      slotCount: 12,
    ),
    CuetSubjectConfig(
      id: 'physics',
      name: 'Physics',
      shortLabel: 'PHY',
      description: 'Core concepts & numericals',
      iconKey: 'bolt',
      colorHex: '#0284C7',
      order: 2,
      slotCount: 12,
    ),
    CuetSubjectConfig(
      id: 'chemistry',
      name: 'Chemistry',
      shortLabel: 'CHM',
      description: 'Physical, organic & inorganic',
      iconKey: 'flask',
      colorHex: '#059669',
      order: 3,
      slotCount: 12,
    ),
    CuetSubjectConfig(
      id: 'mathematics',
      name: 'Mathematics',
      shortLabel: 'MAT',
      description: 'Algebra, calculus & vectors',
      iconKey: 'function',
      colorHex: '#EA580C',
      order: 4,
      slotCount: 12,
    ),
    CuetSubjectConfig(
      id: 'biology',
      name: 'Biology',
      shortLabel: 'BIO',
      description: 'Genetics, ecology & physiology',
      iconKey: 'leaf',
      colorHex: '#DC2626',
      order: 5,
      slotCount: 12,
    ),
    CuetSubjectConfig(
      id: 'gat',
      name: 'GAT',
      shortLabel: 'GAT',
      description: 'General Aptitude Test',
      iconKey: 'sparkles',
      colorHex: '#4F46E5',
      order: 6,
      slotCount: 12,
    ),
  ];

  /// Exact 6 subjects for the Study -> Class 12th Tests hub.
  static const List<CuetSubjectConfig> class12Defaults = [
    CuetSubjectConfig(
      id: 'physics',
      name: 'Physics',
      shortLabel: 'PHY',
      description: 'भौतिकी · Class 12th Board',
      iconKey: 'bolt',
      colorHex: '#0284C7',
      order: 0,
      slotCount: 12,
    ),
    CuetSubjectConfig(
      id: 'chemistry',
      name: 'Chemistry',
      shortLabel: 'CHM',
      description: 'रसायन विज्ञान · Class 12th Board',
      iconKey: 'flask',
      colorHex: '#059669',
      order: 1,
      slotCount: 12,
    ),
    CuetSubjectConfig(
      id: 'mathematics',
      name: 'Mathematics',
      shortLabel: 'MAT',
      description: 'गणित · Class 12th Board',
      iconKey: 'function',
      colorHex: '#EA580C',
      order: 2,
      slotCount: 12,
    ),
    CuetSubjectConfig(
      id: 'biology',
      name: 'Biology',
      shortLabel: 'BIO',
      description: 'जीव विज्ञान · Class 12th Board',
      iconKey: 'leaf',
      colorHex: '#DC2626',
      order: 3,
      slotCount: 12,
    ),
    CuetSubjectConfig(
      id: 'hindi',
      name: 'Hindi',
      shortLabel: 'HIN',
      description: 'हिन्दी · Class 12th Board',
      iconKey: 'text',
      colorHex: '#D97706',
      order: 4,
      slotCount: 12,
    ),
    CuetSubjectConfig(
      id: 'english',
      name: 'English',
      shortLabel: 'ENG',
      description: 'अंग्रेजी · Class 12th Board',
      iconKey: 'book',
      colorHex: '#2563EB',
      order: 5,
      slotCount: 12,
    ),
  ];

  /// Default subjects for Class 9th / Class 10th Study Hub.
  static List<CuetSubjectConfig> class9To10Defaults(String classLabel) => [
        CuetSubjectConfig(
          id: 'mathematics',
          name: 'Mathematics',
          shortLabel: 'MAT',
          description: 'गणित · $classLabel',
          iconKey: 'function',
          colorHex: '#EA580C',
          order: 0,
          slotCount: 12,
        ),
        CuetSubjectConfig(
          id: 'science',
          name: 'Science',
          shortLabel: 'SCI',
          description: 'विज्ञान · $classLabel',
          iconKey: 'flask',
          colorHex: '#059669',
          order: 1,
          slotCount: 12,
        ),
        CuetSubjectConfig(
          id: 'social_science',
          name: 'Social Science',
          shortLabel: 'SST',
          description: 'सामाजिक विज्ञान · $classLabel',
          iconKey: 'compass',
          colorHex: '#7C3AED',
          order: 2,
          slotCount: 12,
        ),
        CuetSubjectConfig(
          id: 'english',
          name: 'English',
          shortLabel: 'ENG',
          description: 'अंग्रेजी · $classLabel',
          iconKey: 'book',
          colorHex: '#2563EB',
          order: 3,
          slotCount: 12,
        ),
        CuetSubjectConfig(
          id: 'hindi',
          name: 'Hindi',
          shortLabel: 'HIN',
          description: 'हिन्दी · $classLabel',
          iconKey: 'text',
          colorHex: '#D97706',
          order: 4,
          slotCount: 12,
        ),
      ];

  /// Default subjects for Class 11th Study Hub.
  static const List<CuetSubjectConfig> class11Defaults = [
    CuetSubjectConfig(
      id: 'physics',
      name: 'Physics',
      shortLabel: 'PHY',
      description: 'भौतिकी · Class 11th',
      iconKey: 'bolt',
      colorHex: '#0284C7',
      order: 0,
      slotCount: 12,
    ),
    CuetSubjectConfig(
      id: 'chemistry',
      name: 'Chemistry',
      shortLabel: 'CHM',
      description: 'रसायन विज्ञान · Class 11th',
      iconKey: 'flask',
      colorHex: '#059669',
      order: 1,
      slotCount: 12,
    ),
    CuetSubjectConfig(
      id: 'mathematics',
      name: 'Mathematics',
      shortLabel: 'MAT',
      description: 'गणित · Class 11th',
      iconKey: 'function',
      colorHex: '#EA580C',
      order: 2,
      slotCount: 12,
    ),
    CuetSubjectConfig(
      id: 'biology',
      name: 'Biology',
      shortLabel: 'BIO',
      description: 'जीव विज्ञान · Class 11th',
      iconKey: 'leaf',
      colorHex: '#DC2626',
      order: 3,
      slotCount: 12,
    ),
    CuetSubjectConfig(
      id: 'hindi',
      name: 'Hindi',
      shortLabel: 'HIN',
      description: 'हिन्दी · Class 11th',
      iconKey: 'text',
      colorHex: '#D97706',
      order: 4,
      slotCount: 12,
    ),
    CuetSubjectConfig(
      id: 'english',
      name: 'English',
      shortLabel: 'ENG',
      description: 'अंग्रेजी · Class 11th',
      iconKey: 'book',
      colorHex: '#2563EB',
      order: 5,
      slotCount: 12,
    ),
  ];

  /// Default subjects for Competitive Exams Hub (JEE / NEET / General Prep).
  static const List<CuetSubjectConfig> competitiveDefaults = [
    CuetSubjectConfig(
      id: 'physics',
      name: 'Physics (JEE / NEET)',
      shortLabel: 'PHY',
      description: 'Mechanics, EM, Modern Physics & PYQs',
      iconKey: 'bolt',
      colorHex: '#0284C7',
      order: 0,
      slotCount: 12,
    ),
    CuetSubjectConfig(
      id: 'chemistry',
      name: 'Chemistry (JEE / NEET)',
      shortLabel: 'CHM',
      description: 'Physical, Organic, Inorganic & PYQs',
      iconKey: 'flask',
      colorHex: '#059669',
      order: 1,
      slotCount: 12,
    ),
    CuetSubjectConfig(
      id: 'mathematics',
      name: 'Mathematics (JEE)',
      shortLabel: 'MAT',
      description: 'Calculus, Algebra, Coordinate & PYQs',
      iconKey: 'function',
      colorHex: '#EA580C',
      order: 2,
      slotCount: 12,
    ),
    CuetSubjectConfig(
      id: 'biology',
      name: 'Biology (NEET)',
      shortLabel: 'BIO',
      description: 'Botany, Zoology, NCERT & PYQs',
      iconKey: 'leaf',
      colorHex: '#DC2626',
      order: 3,
      slotCount: 12,
    ),
    CuetSubjectConfig(
      id: 'general_test',
      name: 'Reasoning & Quant',
      shortLabel: 'APT',
      description: 'Aptitude, Data Interpretation & Practice',
      iconKey: 'compass',
      colorHex: '#7C3AED',
      order: 4,
      slotCount: 12,
    ),
    CuetSubjectConfig(
      id: 'general_awareness',
      name: 'GK & Current Affairs',
      shortLabel: 'GK',
      description: 'Static GK, Polity, Economy & PYQs',
      iconKey: 'sparkles',
      colorHex: '#4F46E5',
      order: 5,
      slotCount: 12,
    ),
  ];

  static List<CuetSubjectConfig> defaultsForExam(TestExamType exam) =>
      switch (exam) {
        TestExamType.class9 => class9To10Defaults('Class 9th'),
        TestExamType.class10 => class9To10Defaults('Class 10th'),
        TestExamType.class11 => class11Defaults,
        TestExamType.class12 => class12Defaults,
        TestExamType.cuetUg => defaults,
        TestExamType.competitive => competitiveDefaults,
      };

  /// Returns localized Hindi or English display name matching app language toggle.
  String displayName({required bool isHindi}) {
    if (!isHindi) return name;
    return switch (id) {
      'physics' => 'भौतिकी',
      'chemistry' => 'रसायन विज्ञान',
      'mathematics' || 'math' => 'गणित',
      'biology' => 'जीव विज्ञान',
      'science' => 'विज्ञान',
      'social_science' => 'सामाजिक विज्ञान',
      'hindi' => 'हिन्दी',
      'english' => 'अंग्रेजी',
      'gat' => 'GAT',
      'general_test' => 'General Test',
      'general_awareness' => 'सामान्य ज्ञान',
      _ => name,
    };
  }
}

/// Canonical exam / track identifiers written to Firestore `exam` and `track` fields.
enum TestExamType {
  class9('CLASS_9', 'class9', 'Class 9'),
  class10('CLASS_10', 'class10', 'Class 10'),
  class11('CLASS_11', 'class11', 'Class 11'),
  class12('CLASS_12', 'class12', 'Class 12th'),
  cuetUg('CUET_UG', 'cuet', 'CUET UG'),
  competitive('COMPETITIVE', 'competitive', 'Competitive Exams');

  const TestExamType(this.firestoreValue, this.legacyExamType, this.label);

  final String firestoreValue;
  final String legacyExamType;
  final String label;

  /// Canonical `track` value (`CLASS_9`, `CLASS_10`, `CLASS_11`, `CLASS_12`, `CUET`, `COMPETITIVE`).
  String get trackKey => switch (this) {
        TestExamType.class9 => 'CLASS_9',
        TestExamType.class10 => 'CLASS_10',
        TestExamType.class11 => 'CLASS_11',
        TestExamType.class12 => 'CLASS_12',
        TestExamType.cuetUg => 'CUET',
        TestExamType.competitive => 'COMPETITIVE',
      };

  String localizedLabel({required bool isHindi}) => switch (this) {
        TestExamType.class9 => isHindi ? 'कक्षा 9' : 'Class 9',
        TestExamType.class10 => isHindi ? 'कक्षा 10' : 'Class 10',
        TestExamType.class11 => isHindi ? 'कक्षा 11' : 'Class 11',
        TestExamType.class12 => isHindi ? 'कक्षा 12' : 'Class 12th',
        TestExamType.cuetUg => isHindi ? 'CUET (UG)' : 'CUET UG',
        TestExamType.competitive =>
          isHindi ? 'प्रतियोगी परीक्षाएँ' : 'Competitive Exams',
      };

  /// Normalizes legacy or user-entered exam/track strings safely.
  static TestExamType normalize(String? raw) {
    final clean =
        (raw ?? '').trim().toUpperCase().replaceAll(RegExp(r'[\s\-/]+'), '_');
    if (clean.contains('CLASS_9') ||
        clean.contains('CLASS9') ||
        clean == '9TH' ||
        clean == '9') {
      return TestExamType.class9;
    }
    if (clean.contains('CLASS_10') ||
        clean.contains('CLASS10') ||
        clean == '10TH' ||
        clean == '10') {
      return TestExamType.class10;
    }
    if (clean.contains('CLASS_11') ||
        clean.contains('CLASS11') ||
        clean == '11TH' ||
        clean == '11') {
      return TestExamType.class11;
    }
    if (clean.contains('CLASS_12') ||
        clean.contains('CLASS12') ||
        clean.contains('12TH') ||
        clean == 'BOARD') {
      return TestExamType.class12;
    }
    if (clean.contains('COMPET') ||
        clean.contains('JEE') ||
        clean.contains('NEET') ||
        clean.contains('PYQ') ||
        clean.contains('NDA') ||
        clean.contains('SSC')) {
      return TestExamType.competitive;
    }
    return TestExamType.cuetUg;
  }

  /// Checks whether a Firestore doc's `track` / `exam` / `examType` matches this hub.
  bool matchesDoc(Map<String, dynamic> data) {
    final explicitTrack = (data['track'] ?? data['trackKey'])?.toString();
    if (explicitTrack != null && explicitTrack.trim().isNotEmpty) {
      return normalize(explicitTrack) == this;
    }
    final rawExam = (data['exam'] ?? data['examType'])?.toString();
    if (rawExam == null || rawExam.trim().isEmpty) {
      // Legacy docs without an `exam` or `track` field belong to CUET_UG (zero data loss).
      return this == TestExamType.cuetUg;
    }
    return normalize(rawExam) == this;
  }
}

/// Pre-validated file item inside the Admin Folder / Multi-JSON Batch Uploader.
class FolderUploadBatchItem {
  const FolderUploadBatchItem({
    required this.fileName,
    required this.relativePath,
    required this.folderName,
    required this.byteLength,
    required this.detectedExam,
    required this.detectedSubjectId,
    this.parsed,
    this.errorMessage,
    this.duplicateCount = 0,
  });

  final String fileName;
  final String relativePath;
  final String folderName;
  final int byteLength;
  final TestExamType detectedExam;
  final String detectedSubjectId;
  final CuetParsedImport? parsed;
  final String? errorMessage;
  final int duplicateCount;

  bool get isValid => parsed != null && errorMessage == null;
  int get questionCount => parsed?.definition.questions.length ?? 0;
}

/// Live per-file + overall progress emitted during folder/batch uploads.
class FolderUploadProgress {
  const FolderUploadProgress({
    required this.currentFileIndex,
    required this.totalFiles,
    required this.currentFileName,
    required this.currentFileFraction,
    required this.overallFraction,
    required this.phaseLabel,
  });

  final int currentFileIndex;
  final int totalFiles;
  final String currentFileName;
  final double currentFileFraction;
  final double overallFraction;
  final String phaseLabel;
}

/// Final summary after uploading a folder or multi-select JSON batch.
class FolderUploadResult {
  const FolderUploadResult({
    required this.uploadedFiles,
    required this.skippedFiles,
    required this.failedFiles,
    required this.totalQuestionsUploaded,
    required this.errors,
  });

  final int uploadedFiles;
  final int skippedFiles;
  final int failedFiles;
  final int totalQuestionsUploaded;
  final List<String> errors;
}

/// Ordered test slot (`Test 1` .. `Test 15`) inside a CUET subject.
class CuetTestSlot {
  const CuetTestSlot({
    required this.subjectId,
    required this.slotNumber,
    required this.label,
    this.testId,
    this.mockTest,
    this.jsonUrl,
    this.remoteTitle,
    this.remoteQuestionCount = 0,
    this.hasSubcollectionQuestions = false,
    this.bestScore,
    this.bestTotal,
    this.completed = false,
  });

  final String subjectId;
  final int slotNumber;
  final String label;
  final String? testId;
  final MockTestDefinition? mockTest;
  final String? jsonUrl;
  final String? remoteTitle;
  final int remoteQuestionCount;
  final bool hasSubcollectionQuestions;
  final int? bestScore;
  final int? bestTotal;
  final bool completed;

  bool get hasTest =>
      (mockTest != null && mockTest!.questions.isNotEmpty) ||
      (jsonUrl != null && jsonUrl!.trim().isNotEmpty) ||
      hasSubcollectionQuestions;

  String get displayTitle =>
      mockTest?.title ?? (remoteTitle?.isNotEmpty == true ? remoteTitle! : label);

  int get questionCount =>
      mockTest != null ? mockTest!.questions.length : remoteQuestionCount;
}

/// Per-day time & mock test completion log (`dailyTrack/{YYYY-MM-DD}`).
class DailyActivityLog {
  const DailyActivityLog({
    required this.dateKey,
    this.timeSpentSeconds = 0,
    this.mockTestsCompleted = 0,
    this.lastScore = 0,
    this.lastTotalQuestions = 0,
    this.lastPointsEarned = 0,
    required this.updatedAt,
  });

  final String dateKey;
  final int timeSpentSeconds;
  final int mockTestsCompleted;
  final int lastScore;
  final int lastTotalQuestions;
  final int lastPointsEarned;
  final DateTime updatedAt;

  static String todayKey([DateTime? now]) {
    final dt = now ?? DateTime.now();
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static String formatDuration(int totalSeconds) {
    final s = totalSeconds.clamp(0, 86400);
    if (s < 60) return '${s}s';
    final hours = s ~/ 3600;
    final mins = (s % 3600) ~/ 60;
    if (hours > 0) {
      return mins > 0 ? '${hours}h ${mins}m' : '${hours}h';
    }
    final rem = s % 60;
    return rem > 0 && mins < 10 ? '${mins}m ${rem}s' : '${mins}m';
  }

  Map<String, dynamic> toJson() => {
        'dateKey': dateKey,
        'timeSpentSeconds': timeSpentSeconds,
        'mockTestsCompleted': mockTestsCompleted,
        'lastScore': lastScore,
        'lastTotalQuestions': lastTotalQuestions,
        'lastPointsEarned': lastPointsEarned,
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory DailyActivityLog.fromJson(Map<String, dynamic> data) =>
      DailyActivityLog(
        dateKey: (data['dateKey'] as String?) ?? todayKey(),
        timeSpentSeconds: (data['timeSpentSeconds'] as num?)?.toInt() ?? 0,
        mockTestsCompleted: (data['mockTestsCompleted'] as num?)?.toInt() ?? 0,
        lastScore: (data['lastScore'] as num?)?.toInt() ?? 0,
        lastTotalQuestions: (data['lastTotalQuestions'] as num?)?.toInt() ?? 0,
        lastPointsEarned: (data['lastPointsEarned'] as num?)?.toInt() ?? 0,
        updatedAt:
            DateTime.tryParse((data['updatedAt'] as String?) ?? '') ??
                DateTime.now(),
      );

  factory DailyActivityLog.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data() ?? const <String, dynamic>{};
    final rawDate = data['updatedAt'];
    return DailyActivityLog(
      dateKey: (data['dateKey'] as String?) ?? doc.id,
      timeSpentSeconds: (data['timeSpentSeconds'] as num?)?.toInt() ?? 0,
      mockTestsCompleted: (data['mockTestsCompleted'] as num?)?.toInt() ?? 0,
      lastScore: (data['lastScore'] as num?)?.toInt() ?? 0,
      lastTotalQuestions: (data['lastTotalQuestions'] as num?)?.toInt() ?? 0,
      lastPointsEarned: (data['lastPointsEarned'] as num?)?.toInt() ?? 0,
      updatedAt: rawDate is Timestamp ? rawDate.toDate() : DateTime.now(),
    );
  }
}

/// Completed mock test result summary shown on the post-submit review screen.
class MockTestResultSummary {
  const MockTestResultSummary({
    required this.attemptId,
    required this.testId,
    required this.title,
    required this.subjectId,
    required this.correctCount,
    required this.wrongCount,
    required this.unansweredCount,
    required this.totalQuestions,
    required this.score,
    required this.maxScore,
    required this.accuracyPercent,
    required this.timeSpentSeconds,
    required this.pointsAwarded,
    required this.alreadyClaimed,
    required this.autoSubmitted,
    required this.completedAt,
    required this.answers,
  });

  final String attemptId;
  final String testId;
  final String title;
  final String subjectId;
  final int correctCount;
  final int wrongCount;
  final int unansweredCount;
  final int totalQuestions;
  final double score;
  final int maxScore;
  final double accuracyPercent;
  final int timeSpentSeconds;
  final int pointsAwarded;
  final bool alreadyClaimed;
  final bool autoSubmitted;
  final DateTime completedAt;
  final Map<String, int> answers;

  Map<String, dynamic> toJson() => {
        'attemptId': attemptId,
        'testId': testId,
        'title': title,
        'subjectId': subjectId,
        'correctCount': correctCount,
        'wrongCount': wrongCount,
        'unansweredCount': unansweredCount,
        'totalQuestions': totalQuestions,
        'score': score,
        'maxScore': maxScore,
        'accuracyPercent': accuracyPercent,
        'timeSpentSeconds': timeSpentSeconds,
        'pointsAwarded': pointsAwarded,
        'alreadyClaimed': alreadyClaimed,
        'autoSubmitted': autoSubmitted,
        'completedAt': completedAt.toIso8601String(),
      };

  factory MockTestResultSummary.fromJson(Map<String, dynamic> data) =>
      MockTestResultSummary(
        attemptId: (data['attemptId'] as String?) ?? '',
        testId: (data['testId'] as String?) ?? '',
        title: (data['title'] as String?) ?? 'Mock Test',
        subjectId: (data['subjectId'] as String?) ?? 'general_test',
        correctCount: (data['correctCount'] as num?)?.toInt() ?? 0,
        wrongCount: (data['wrongCount'] as num?)?.toInt() ?? 0,
        unansweredCount: (data['unansweredCount'] as num?)?.toInt() ?? 0,
        totalQuestions: (data['totalQuestions'] as num?)?.toInt() ?? 0,
        score: (data['score'] as num?)?.toDouble() ?? 0.0,
        maxScore: (data['maxScore'] as num?)?.toInt() ?? 0,
        accuracyPercent: (data['accuracyPercent'] as num?)?.toDouble() ?? 0.0,
        timeSpentSeconds: (data['timeSpentSeconds'] as num?)?.toInt() ?? 0,
        pointsAwarded: (data['pointsAwarded'] as num?)?.toInt() ?? 0,
        alreadyClaimed: (data['alreadyClaimed'] as bool?) ?? false,
        autoSubmitted: (data['autoSubmitted'] as bool?) ?? false,
        completedAt:
            DateTime.tryParse((data['completedAt'] as String?) ?? '') ??
                DateTime.now(),
        answers: const {},
      );
}
