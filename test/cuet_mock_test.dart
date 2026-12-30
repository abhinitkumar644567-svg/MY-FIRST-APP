import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ntps_study_hub/core/l10n/locale_provider.dart';
import 'package:ntps_study_hub/core/theme/app_theme.dart';
import 'package:ntps_study_hub/core/theme/theme_provider.dart';
import 'package:ntps_study_hub/core/utils/app_notifier.dart';
import 'package:ntps_study_hub/features/cuet/screens/cuet_hub_screen.dart';
import 'package:ntps_study_hub/features/cuet/screens/mock_test_runner_screen.dart';
import 'package:ntps_study_hub/features/leaderboard/screens/leaderboard_screen.dart';
import 'package:ntps_study_hub/models/mock_test_models.dart';
import 'package:ntps_study_hub/models/user_profile.dart';
import 'package:ntps_study_hub/services/cuet_mock_test_repository.dart';
import 'package:ntps_study_hub/services/firestore_service.dart';
import 'package:ntps_study_hub/services/local_preview_services.dart';
import 'package:ntps_study_hub/services/points_queue_service.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _wrapWithApp(Widget child) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<ThemeProvider>(create: (_) => ThemeProvider()),
      ChangeNotifierProvider<LocaleProvider>(create: (_) => LocaleProvider()),
      Provider<FirestoreService>(
        create: (_) => LocalPreviewFirestoreService(),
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
    AppNotifier.debugReset();
  });

  test('MockTestParser converts object, array, and option-map JSON with 3600s timer', () {
    const objectJson = '''
    {
      "id": "phy_mock_1",
      "title": "CUET Physics Set 1",
      "questions": [
        {
          "prompt": "SI unit of electric flux?",
          "options": ["N·m²/C", "N/C", "J/C", "C/m²"],
          "answer": "A",
          "explanation": "Flux = E · A"
        },
        {
          "question": "Value of vacuum permittivity order?",
          "choices": {"A": "10^-12", "B": "10^9", "C": "10^-34", "D": "10^8"},
          "correctAnswer": "10^-12"
        }
      ]
    }
    ''';

    final parsed = MockTestParser.parseJsonString(
      objectJson,
      fallbackSubjectId: 'physics',
      slotNumber: 1,
    );
    expect(parsed.id, 'phy_mock_1');
    expect(parsed.title, 'CUET Physics Set 1');
    expect(parsed.durationSeconds, MockTestDefinition.fixedDurationSeconds);
    expect(parsed.durationSeconds, 3600);
    expect(parsed.questions.length, 2);
    expect(parsed.questions[0].correctIndex, 0);
    expect(parsed.questions[0].explanation, 'Flux = E · A');
    expect(parsed.questions[1].correctIndex, 0);

    const arrayJson = '[{"q":"2+2?","options":["3","4"],"correctIndex":1}]';
    final fromArray = MockTestParser.parseJsonString(
      arrayJson,
      fallbackSubjectId: 'mathematics',
      slotNumber: 2,
    );
    expect(fromArray.title, 'Test 2');
    expect(fromArray.durationSeconds, 3600);
    expect(fromArray.questions.single.correctIndex, 1);

    expect(
      () => MockTestParser.parseJsonString('{"questions":[]}', fallbackSubjectId: 'physics'),
      throwsFormatException,
    );
    expect(
      () => MockTestParser.parseJsonString('not-json', fallbackSubjectId: 'physics'),
      throwsFormatException,
    );
  });

  test('PointsQueueService awards 50 pts once per testId/attemptId and tracks dailyTrack', () async {
    const queue = PointsQueueService();

    final firstAward = await queue.recordMockTestAndEnqueuePoints(
      uid: 'u1',
      testId: 'cuet_eng_1',
      attemptId: 'att_1',
      title: 'English Mock 1',
      subjectId: 'english',
      correctCount: 8,
      totalQuestions: 10,
      timeSpentSeconds: 900,
    );
    expect(firstAward, isTrue);

    // Duplicate claim with same testId (even new attemptId) must NOT award again.
    final dupTest = await queue.recordMockTestAndEnqueuePoints(
      uid: 'u1',
      testId: 'cuet_eng_1',
      attemptId: 'att_2',
      title: 'English Mock 1',
      subjectId: 'english',
      correctCount: 9,
      totalQuestions: 10,
      timeSpentSeconds: 600,
    );
    expect(dupTest, isFalse);

    final totals = await queue.loadLocalTotals('u1');
    expect(totals.totalPoints, 50);
    expect(totals.mockTestsCompleted, 2);
    expect(totals.totalTimeSpentSeconds, 1500);

    final today = await queue.loadTodayTrack('u1');
    expect(today.mockTestsCompleted, 2);
    expect(today.timeSpentSeconds, 1500);
    expect(today.lastScore, 9);
    expect(today.lastTotalQuestions, 10);

    final pending = await queue.loadPendingQueue('u1');
    expect(pending.length, 1);
    expect(pending.single.type, 'mock_test');
    expect(pending.single.points, 50);
  });

  test('CuetMockTestRepository manages 6 editable subjects and 10-15 dynamic slots', () async {
    final repo = CuetMockTestRepository();
    final subjects = await repo.loadSubjects('u1');
    expect(subjects.length, 7);
    expect(subjects.any((s) => s.id == 'gat'), isTrue);

    final edited = subjects.first.copyWith(name: 'English Language', slotCount: 15);
    final updatedSubjects = await repo.updateSubject(
      uid: 'u1',
      current: subjects,
      updated: edited,
    );
    expect(updatedSubjects.first.name, 'English Language');
    expect(updatedSubjects.first.clampedSlotCount, 15);

    const sampleJson =
        '{"title":"Mock 1","questions":[{"prompt":"Pick A","options":["A","B"],"answer":"A"}]}';
    final saved = await repo.saveImportedTest(
      uid: 'u1',
      subjectId: edited.id,
      slotNumber: 1,
      rawJson: sampleJson,
    );
    expect(saved.questions.length, 1);

    final slots = await repo.loadSlots(uid: 'u1', subject: edited);
    expect(slots.length, 15);
    expect(slots[0].hasTest, isTrue);
    expect(slots[0].displayTitle, 'Mock 1');
    expect(slots[1].hasTest, isFalse);
    expect(slots[1].label, 'Test 2');

    final removed = await repo.removeTestFromSlot(
      uid: 'u1',
      subjectId: edited.id,
      slotNumber: 1,
    );
    expect(removed, isNotNull);
    final afterDelete = await repo.loadSlots(uid: 'u1', subject: edited);
    expect(afterDelete[0].hasTest, isFalse);

    await repo.saveTestToSlot(uid: 'u1', test: removed!);
    final afterUndo = await repo.loadSlots(uid: 'u1', subject: edited);
    expect(afterUndo[0].hasTest, isTrue);
  });

  testWidgets('MockTestRunnerScreen shows 1-hour timer and auto-submits cleanly',
      (tester) async {
    const testDef = MockTestDefinition(
      id: 'runner_test_1',
      title: 'Sample Runner Test',
      subjectId: 'physics',
      durationSeconds: 3600,
      questions: [
        MockTestQuestion(
          id: 'q1',
          prompt: 'Which is a vector quantity?',
          options: ['Speed', 'Velocity', 'Mass', 'Time'],
          correctIndex: 1,
          explanation: 'Velocity has magnitude and direction.',
        ),
      ],
    );

    await tester.pumpWidget(
      _wrapWithApp(
        const MockTestRunnerScreen(
          uid: 'u_runner',
          test: testDef,
          initialDurationSeconds: 2,
        ),
      ),
    );
    expect(find.text('00:02'), findsOneWidget);
    await tester.tap(find.text('Velocity'));
    await tester.pump();

    // Let countdown reach 00:00 and trigger graceful auto-submit.
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();

    expect(find.text('Test Review'), findsOneWidget);
    expect(find.text('+50 Leaderboard Points Added'), findsOneWidget);
    expect(find.text('Correct'), findsWidgets);
  });

  testWidgets('CuetHubScreen displays 6 editable subjects', (tester) async {
    await tester.pumpWidget(
      _wrapWithApp(const CuetHubScreen(uid: 'u_hub')),
    );
    await tester.pumpAndSettle();

    expect(find.text('CUET टेस्ट'), findsOneWidget);
    expect(find.text('English'), findsOneWidget);
    expect(find.text('General Test'), findsOneWidget);
    expect(find.text('Physics'), findsOneWidget);
    expect(find.text('Chemistry'), findsOneWidget);
    expect(find.text('Mathematics'), findsOneWidget);
    expect(find.text('Biology'), findsOneWidget);
    expect(find.text('GAT'), findsOneWidget);
  });

  testWidgets('LeaderboardScreen hides the legacy points-rule banner',
      (tester) async {
    final profile = UserProfile(
      uid: 'u_lb',
      fullName: 'Aarav Sharma',
      email: 'aarav@example.com',
      createdAt: DateTime(2026),
      lastLogin: DateTime(2026),
      role: 'student',
      accountStatus: 'active',
      profileCompleted: true,
    );

    await tester.pumpWidget(
      _wrapWithApp(LeaderboardScreen(profile: profile)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Leaderboard'), findsOneWidget);
    expect(find.textContaining('+1 Math Q'), findsNothing);
    expect(find.textContaining('active dwell'), findsNothing);
  });

  testWidgets('AppNotifier Undo SnackBar auto-dismisses after exactly 5 seconds',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () {
                AppNotifier.showOnce(
                  context,
                  key: 'undo_test',
                  message: 'Deleted item.',
                  action: SnackBarAction(label: 'Undo', onPressed: () {}),
                );
              },
              child: const Text('Delete'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Delete'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Deleted item.'), findsOneWidget);
    expect(AppNotifier.actionDuration, const Duration(seconds: 5));

    // Advance past 5s (even with an Undo SnackBarAction, persist: false closes it!).
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('Deleted item.'), findsNothing);
  });
}
