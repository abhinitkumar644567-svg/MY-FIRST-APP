import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ntps_study_hub/core/l10n/locale_provider.dart';
import 'package:ntps_study_hub/core/theme/app_theme.dart';
import 'package:ntps_study_hub/core/theme/theme_provider.dart';
import 'package:ntps_study_hub/features/cuet/widgets/json_upload_drop_zone.dart';
import 'package:ntps_study_hub/models/mock_test_models.dart';
import 'package:ntps_study_hub/services/cuet_json_file_helper.dart';
import 'package:provider/provider.dart';

Widget _wrap(Widget child, {String lang = 'en'}) {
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
      home: Scaffold(body: child),
    ),
  );
}

void main() {
  test('CuetJsonFileHelper decodes UTF-8 Hindi & math symbols and strips BOM', () {
    const sample =
        '{"subject":"Physics","exam":"CUET UG","questions":[{"prompt":"विद्युतशीलता ε0, μ, Ω, √2, π","options":["A","B","C","D"],"answerIndex":0}]}';
    final rawBytes = utf8.encode(sample);
    final withBom = Uint8List.fromList([0xEF, 0xBB, 0xBF, ...rawBytes]);

    final payload = CuetJsonFileHelper.decodeJsonBytes(
      withBom,
      fileName: 'physics_batch.json',
    );
    expect(payload.fileName, equals('physics_batch.json'));
    expect(payload.content, contains('विद्युतशीलता'));
    expect(payload.content, contains('ε0'));
    expect(payload.content, contains('μ'));
    expect(payload.content, contains('Ω'));
    expect(payload.content, contains('√2'));
    expect(payload.content, contains('π'));

    final parsed = MockTestParser.parseAndValidate(
      payload.content,
      fallbackSubjectId: 'physics',
    );
    expect(parsed.validation.detectedSubject, equals('Physics'));
    expect(parsed.validation.detectedExam, equals('CUET UG'));
    expect(parsed.validation.questionCount, equals(1));
  });

  test('CuetJsonFileHelper rejects invalid extension, empty, and malformed UTF-8', () {
    expect(
      () => CuetJsonFileHelper.decodeJsonBytes(
        Uint8List.fromList(utf8.encode('{}')),
        fileName: 'notes.txt',
      ),
      throwsFormatException,
    );
    expect(
      () => CuetJsonFileHelper.decodeJsonBytes(
        Uint8List(0),
        fileName: 'empty.json',
      ),
      throwsFormatException,
    );
    expect(
      () => CuetJsonFileHelper.decodeJsonBytes(
        Uint8List.fromList([0xFF, 0xFE, 0xFD]),
        fileName: 'corrupt.json',
      ),
      throwsFormatException,
    );
    expect(CuetJsonFileHelper.formatFileSize(512), equals('512 B'));
    expect(CuetJsonFileHelper.formatFileSize(2048), equals('2.0 KB'));
    expect(CuetJsonFileHelper.formatFileSize(1572864), equals('1.50 MB'));
  });

  testWidgets('JsonUploadDropZone & JsonFilePreviewCard respect English and Hindi toggles',
      (tester) async {
    final questions = List.generate(
      50,
      (i) => {
        'id': 'CUET-PHY-${(i + 1).toString().padLeft(2, '0')}',
        'prompt': 'Question ${i + 1} (ε0, π)?',
        'options': ['A', 'B', 'C', 'D'],
        'answerIndex': i % 4,
      },
    );
    final preview = MockTestParser.parseAndValidate(
      jsonEncode({
        'subject': 'Physics',
        'exam': 'CUET UG',
        'questions': questions,
      }),
      fallbackSubjectId: 'physics',
    );

    await tester.pumpWidget(
      _wrap(
        Column(
          children: [
            JsonUploadDropZone(
              onFileLoaded: (_) {},
              onError: (_) {},
            ),
            JsonFilePreviewCard(
              preview: preview,
              mode: CuetImportMode.newTest,
              fileName: 'physics_50.json',
              fileSizeLabel: '12.4 KB',
            ),
          ],
        ),
        lang: 'en',
      ),
    );
    expect(find.text('Select JSON File'), findsOneWidget);
    expect(find.text('physics_50.json'), findsOneWidget);
    expect(find.text('12.4 KB · Physics · CUET UG'), findsOneWidget);
    expect(find.text('50 questions ready'), findsOneWidget);

    await tester.pumpWidget(
      _wrap(
        Column(
          children: [
            JsonUploadDropZone(
              onFileLoaded: (_) {},
              onError: (_) {},
            ),
            JsonFilePreviewCard(
              preview: preview,
              mode: CuetImportMode.newTest,
              fileName: 'physics_50.json',
              fileSizeLabel: '12.4 KB',
            ),
          ],
        ),
        lang: 'hi',
      ),
    );
    expect(find.text('JSON फ़ाइल चुनें'), findsOneWidget);
    expect(find.text('50 प्रश्न तैयार'), findsOneWidget);
  });
}
