import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ntps_study_hub/models/mock_test_models.dart';
import 'package:ntps_study_hub/services/cuet_mock_test_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

String _buildMcqJson({
  required String title,
  String? id,
  required int count,
  int startIndex = 1,
  String idPrefix = 'CUET-PHY',
  String chapter = 'Electrostatics',
  int optionCount = 4,
}) {
  final questions = List.generate(count, (i) {
    final num = startIndex + i;
    final options = List.generate(optionCount, (o) => 'Option ${o + 1} for Q$num');
    return {
      'id': '$idPrefix-${num.toString().padLeft(2, '0')}',
      'prompt': 'Sample Physics Question $num?',
      'options': options,
      'answerIndex': num % optionCount,
      'explanation': 'Explanation for Q$num',
    };
  });
  return jsonEncode({
    if (id != null) 'id': id,
    'title': title,
    'chapter': chapter,
    'exam': 'CUET UG',
    'questions': questions,
  });
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('MockTestParser.parseAndValidate validates 50 and 500-MCQ batches accurately', () {
    final json50 = _buildMcqJson(title: 'Physics Batch 1', count: 50);
    final res50 = MockTestParser.parseAndValidate(
      json50,
      fallbackSubjectId: 'physics',
    );
    expect(res50.definition.questions, hasLength(50));
    expect(res50.validation.fourOptionCount, equals(50));
    expect(res50.validation.missingAnswerCount, equals(0));
    expect(res50.validation.hasDuplicatesInPayload, isFalse);
    expect(
      res50.validation.summaryLine(mode: CuetImportMode.newTest),
      equals('50 questions detected — Save as new set'),
    );

    final json500 = _buildMcqJson(title: 'Mega Bank', count: 500);
    final res500 = MockTestParser.parseAndValidate(
      json500,
      fallbackSubjectId: 'physics',
    );
    expect(res500.definition.questions, hasLength(500));
  });

  test('MockTestParser.parseAndValidate detects duplicate IDs and non-4-option warnings', () {
    const raw = '''
    {
      "title": "Mixed",
      "questions": [
        {"id": "Q-1", "prompt": "A?", "options": ["1", "2", "3", "4"], "answerIndex": 0},
        {"id": "Q-1", "prompt": "B?", "options": ["1", "2"], "answerIndex": 1},
        {"prompt": "C?", "options": ["1", "2", "3", "4"]}
      ]
    }
    ''';
    final res = MockTestParser.parseAndValidate(raw, fallbackSubjectId: 'physics');
    expect(res.validation.duplicateIdsInPayload, equals(['Q-1']));
    expect(res.validation.fourOptionCount, equals(2));
    expect(res.validation.missingAnswerCount, equals(1));
    expect(res.validation.missingIdCount, equals(1));
    expect(res.validation.warnings, hasLength(4));
  });

  test('Mode A adds two 50-MCQ batches without overwriting; Mode B appends with skip/overwrite', () async {
    final repo = CuetMockTestRepository();
    final progressEvents = <CuetImportProgress>[];

    // Import File 1 (50 MCQs) with explicit ID
    final parsed1 = MockTestParser.parseAndValidate(
      _buildMcqJson(id: 'phy_set', title: 'Physics Set 1', count: 50, startIndex: 1),
      fallbackSubjectId: 'physics',
    ).definition;
    final res1 = await repo.importJsonBatch(
      uid: 'admin_1',
      subjectId: 'physics',
      parsed: parsed1,
      mode: CuetImportMode.newTest,
      onProgress: progressEvents.add,
    );
    expect(res1.addedCount, equals(50));
    expect(res1.totalQuestionsInTest, equals(50));
    expect(progressEvents, isNotEmpty);

    // Import File 2 (50 MCQs) with SAME explicit ID in Mode A -> must NOT overwrite!
    final parsed2 = MockTestParser.parseAndValidate(
      _buildMcqJson(id: 'phy_set', title: 'Physics Set 2', count: 50, startIndex: 51),
      fallbackSubjectId: 'physics',
    ).definition;
    final res2 = await repo.importJsonBatch(
      uid: 'admin_1',
      subjectId: 'physics',
      parsed: parsed2,
      mode: CuetImportMode.newTest,
    );
    expect(res2.testId, isNot(equals(res1.testId)));
    expect(res2.addedCount, equals(50));

    // Verify BOTH sets remain intact (100 total MCQs across 2 sets).
    final allSets = await repo
        .streamAllPublishedTests(uid: 'admin_1', subjectId: 'physics')
        .first;
    expect(allSets, hasLength(2));
    final totalAcrossSets =
        allSets.fold<int>(0, (acc, s) => acc + s.totalQuestions);
    expect(totalAcrossSets, equals(100));

    // Append 50 MCQs into Set 1 where 10 overlap IDs (41..50) and 40 are new (51..90).
    final parsedAppend = MockTestParser.parseAndValidate(
      _buildMcqJson(title: 'Append Batch', count: 50, startIndex: 41),
      fallbackSubjectId: 'physics',
    ).definition;
    final appendSkip = await repo.importJsonBatch(
      uid: 'admin_1',
      subjectId: 'physics',
      parsed: parsedAppend,
      mode: CuetImportMode.appendToExisting,
      targetTestId: res1.testId,
      duplicateStrategy: CuetDuplicateStrategy.skip,
    );
    expect(appendSkip.addedCount, equals(40));
    expect(appendSkip.skippedCount, equals(10));
    expect(appendSkip.updatedCount, equals(0));
    expect(appendSkip.totalQuestionsInTest, equals(90));

    // Re-import overlapping 10 IDs with overwrite strategy.
    final parsedOverwrite = MockTestParser.parseAndValidate(
      _buildMcqJson(title: 'Update Batch', count: 10, startIndex: 41),
      fallbackSubjectId: 'physics',
    ).definition;
    final appendOverwrite = await repo.importJsonBatch(
      uid: 'admin_1',
      subjectId: 'physics',
      parsed: parsedOverwrite,
      mode: CuetImportMode.appendToExisting,
      targetTestId: res1.testId,
      duplicateStrategy: CuetDuplicateStrategy.overwrite,
    );
    expect(appendOverwrite.addedCount, equals(0));
    expect(appendOverwrite.updatedCount, equals(10));
    expect(appendOverwrite.totalQuestionsInTest, equals(90));

    // Ensure Set 1 loads all 90 questions cleanly & Set 2 still has 50 questions.
    final refreshed = await repo
        .streamAllPublishedTests(uid: 'admin_1', subjectId: 'physics')
        .first;
    final set1Summary = refreshed.firstWhere((s) => s.id == res1.testId);
    final set2Summary = refreshed.firstWhere((s) => s.id == res2.testId);
    final set1Def = await repo.loadQuestionsForTest(uid: 'admin_1', summary: set1Summary);
    final set2Def = await repo.loadQuestionsForTest(uid: 'admin_1', summary: set2Summary);
    expect(set1Def.questions, hasLength(90));
    expect(set2Def.questions, hasLength(50));
  });
}
