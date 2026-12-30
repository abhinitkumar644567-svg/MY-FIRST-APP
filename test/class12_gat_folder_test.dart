import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ntps_study_hub/core/l10n/locale_provider.dart';
import 'package:ntps_study_hub/core/theme/app_theme.dart';
import 'package:ntps_study_hub/core/theme/theme_provider.dart';
import 'package:ntps_study_hub/features/cuet/screens/cuet_hub_screen.dart';
import 'package:ntps_study_hub/models/mock_test_models.dart';
import 'package:ntps_study_hub/services/cuet_json_file_helper.dart';
import 'package:ntps_study_hub/services/cuet_mock_test_repository.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _wrapHub(Widget child, {String lang = 'en'}) {
  return MultiProvider(
    key: ValueKey(lang),
    providers: [
      ChangeNotifierProvider<ThemeProvider>(create: (_) => ThemeProvider()),
      ChangeNotifierProvider<LocaleProvider>(
        create: (_) => LocaleProvider(initialCode: lang),
      ),
    ],
    child: MaterialApp(
      theme: AppTheme.light(),
      home: child,
    ),
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('Class 12th Tests has exact 6 subjects and CUET includes GAT', () {
    final c12 = CuetSubjectConfig.class12Defaults;
    expect(c12, hasLength(6));
    expect(
      c12.map((s) => s.id).toList(),
      equals([
        'physics',
        'chemistry',
        'mathematics',
        'biology',
        'hindi',
        'english',
      ]),
    );
    expect(c12[0].displayName(isHindi: true), equals('भौतिकी'));
    expect(c12[1].displayName(isHindi: true), equals('रसायन विज्ञान'));
    expect(c12[2].displayName(isHindi: true), equals('गणित'));
    expect(c12[3].displayName(isHindi: true), equals('जीव विज्ञान'));
    expect(c12[4].displayName(isHindi: true), equals('हिन्दी'));
    expect(c12[5].displayName(isHindi: true), equals('अंग्रेजी'));

    final cuet = CuetSubjectConfig.defaults;
    expect(cuet, hasLength(7));
    expect(cuet.any((s) => s.id == 'gat' && s.name == 'GAT'), isTrue);
    expect(cuet.any((s) => s.id == 'general_test'), isTrue);
  });

  test('CuetJsonFileHelper auto-detects exam, subject, and folderName', () {
    final t1 = CuetJsonFileHelper.detectTargetFromPathAndJson(
      fileName: 'ch1_mock.json',
      relativePath: 'Class_12/Physics/ch1_mock.json',
      folderName: 'Electrostatics',
    );
    expect(t1.exam, equals(TestExamType.class12));
    expect(t1.subjectId, equals('physics'));
    expect(t1.folderName, equals('Electrostatics'));

    final t2 = CuetJsonFileHelper.detectTargetFromPathAndJson(
      fileName: 'aptitude_set1.json',
      relativePath: 'CUET/GAT/aptitude_set1.json',
      folderName: 'GAT',
    );
    expect(t2.exam, equals(TestExamType.cuetUg));
    expect(t2.subjectId, equals('gat'));
    expect(t2.folderName, equals('GAT'));

    final t3 = CuetJsonFileHelper.detectTargetFromPathAndJson(
      fileName: 'set.json',
      rawJson: jsonEncode({
        'exam': 'CLASS_12',
        'subject': 'Hindi',
        'folderName': 'Gadya Khand',
      }),
    );
    expect(t3.exam, equals(TestExamType.class12));
    expect(t3.subjectId, equals('hindi'));
    expect(t3.folderName, equals('Gadya Khand'));
  });

  test('importFolderBatch skips invalid files without aborting valid uploads and isolates exam feeds', () async {
    final repo = CuetMockTestRepository();
    final progressTicks = <FolderUploadProgress>[];

    final validC12 = MockTestParser.parseAndValidate(
      jsonEncode({
        'title': 'Class 12 Physics Set 1',
        'exam': 'CLASS_12',
        'questions': [
          {
            'id': 'C12-P-1',
            'prompt': 'SI unit of charge?',
            'options': ['Coulomb', 'Volt', 'Ohm', 'Watt'],
            'answerIndex': 0,
          },
        ],
      }),
      fallbackSubjectId: 'physics',
    );
    final validGat = MockTestParser.parseAndValidate(
      jsonEncode({
        'title': 'GAT Mock 1',
        'exam': 'CUET_UG',
        'questions': [
          {
            'id': 'GAT-1',
            'prompt': '2, 4, 8, 16, ?',
            'options': ['24', '30', '32', '64'],
            'answerIndex': 2,
          },
        ],
      }),
      fallbackSubjectId: 'gat',
    );

    final res = await repo.importFolderBatch(
      uid: 'admin_1',
      items: [
        FolderUploadBatchItem(
          fileName: 'c12_phy.json',
          relativePath: 'class12/physics/c12_phy.json',
          folderName: 'Unit 1',
          byteLength: 100,
          detectedExam: TestExamType.class12,
          detectedSubjectId: 'physics',
          parsed: validC12,
        ),
        const FolderUploadBatchItem(
          fileName: 'broken.json',
          relativePath: 'class12/physics/broken.json',
          folderName: 'Unit 1',
          byteLength: 12,
          detectedExam: TestExamType.class12,
          detectedSubjectId: 'physics',
          errorMessage: 'Malformed JSON',
        ),
        FolderUploadBatchItem(
          fileName: 'gat_1.json',
          relativePath: 'cuet/gat/gat_1.json',
          folderName: 'GAT Batch',
          byteLength: 100,
          detectedExam: TestExamType.cuetUg,
          detectedSubjectId: 'gat',
          parsed: validGat,
        ),
      ],
      onProgress: progressTicks.add,
    );

    expect(res.uploadedFiles, equals(2));
    expect(res.skippedFiles, equals(1));
    expect(res.failedFiles, equals(0));
    expect(res.totalQuestionsUploaded, equals(2));
    expect(progressTicks, isNotEmpty);

    // Verify exam isolation: Class 12 Physics shows 1, CUET Physics shows 0, CUET GAT shows 1.
    final c12Phy = await repo
        .streamAllPublishedTests(
          uid: 'student_1',
          subjectId: 'physics',
          examType: TestExamType.class12,
        )
        .first;
    final cuetPhy = await repo
        .streamAllPublishedTests(
          uid: 'student_1',
          subjectId: 'physics',
          examType: TestExamType.cuetUg,
        )
        .first;
    final cuetGat = await repo
        .streamAllPublishedTests(
          uid: 'student_1',
          subjectId: 'gat',
          examType: TestExamType.cuetUg,
        )
        .first;

    expect(c12Phy, isEmpty); // Different uid's offline cache is isolated; verify under admin_1:
    final adminC12Phy = await repo
        .streamAllPublishedTests(
          uid: 'admin_1',
          subjectId: 'physics',
          examType: TestExamType.class12,
        )
        .first;
    final adminCuetPhy = await repo
        .streamAllPublishedTests(
          uid: 'admin_1',
          subjectId: 'physics',
          examType: TestExamType.cuetUg,
        )
        .first;
    final adminGat = await repo
        .streamAllPublishedTests(
          uid: 'admin_1',
          subjectId: 'gat',
          examType: TestExamType.cuetUg,
        )
        .first;
    expect(cuetPhy, isEmpty);
    expect(cuetGat, isEmpty);
    expect(adminC12Phy, hasLength(1));
    expect(adminC12Phy.single.folderName, equals('Unit 1'));
    expect(adminCuetPhy, isEmpty);
    expect(adminGat, hasLength(1));
    expect(adminGat.single.folderName, equals('GAT Batch'));
  });

  testWidgets('CuetHubScreen displays all 6 Class 12th subjects in English and Hindi',
      (tester) async {
    await tester.pumpWidget(
      _wrapHub(
        const CuetHubScreen(
          uid: 'u_c12',
          examType: TestExamType.class12,
        ),
        lang: 'en',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Class 12th Tests'), findsOneWidget);
    expect(find.text('Physics'), findsOneWidget);
    expect(find.text('Chemistry'), findsOneWidget);
    expect(find.text('Mathematics'), findsOneWidget);
    expect(find.text('Biology'), findsOneWidget);
    expect(find.text('Hindi'), findsOneWidget);
    expect(find.text('English'), findsOneWidget);

    await tester.pumpWidget(
      _wrapHub(
        const CuetHubScreen(
          uid: 'u_c12',
          examType: TestExamType.class12,
        ),
        lang: 'hi',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('कक्षा 12 टेस्ट'), findsOneWidget);
    expect(find.text('भौतिकी'), findsOneWidget);
    expect(find.text('रसायन विज्ञान'), findsOneWidget);
    expect(find.text('गणित'), findsOneWidget);
    expect(find.text('जीव विज्ञान'), findsOneWidget);
    expect(find.text('हिन्दी'), findsOneWidget);
    expect(find.text('अंग्रेजी'), findsOneWidget);
  });
}
