import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ntps_study_hub/app.dart';
import 'package:ntps_study_hub/core/theme/app_theme.dart';
import 'package:ntps_study_hub/core/theme/theme_provider.dart';
import 'package:ntps_study_hub/core/widgets/ios_bottom_nav.dart';
import 'package:ntps_study_hub/features/home/screens/home_screen.dart';
import 'package:ntps_study_hub/features/home/widgets/empty_hub_animation.dart';
import 'package:ntps_study_hub/features/home/widgets/learning_sections.dart';
import 'package:ntps_study_hub/features/home/widgets/welcome_banner.dart';
import 'package:ntps_study_hub/models/study_models.dart';
import 'package:ntps_study_hub/models/user_profile.dart';
import 'package:ntps_study_hub/services/firestore_service.dart';
import 'package:ntps_study_hub/services/local_preview_services.dart';
import 'package:ntps_study_hub/services/offline_ai_engine.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final sampleProfile = UserProfile(
    uid: 'u1',
    fullName: 'Aarav Sharma',
    email: 'aarav@aartav.app',
    phone: '+919876543210',
    createdAt: DateTime(2026, 1, 1),
    lastLogin: DateTime(2026, 12, 22),
    grade: 'Class 12',
    board: 'CBSE',
    section: 'Science (PCM)',
    goal: 'Score 95% with calm focus',
    profileCompleted: true,
  );

  test('ThemeProvider persists Light, Dark, and System selections', () async {
    SharedPreferences.setMockInitialValues({});
    final provider = await ThemeProvider.load();
    expect(provider.themeMode, ThemeMode.system);

    await provider.setThemeMode(ThemeMode.dark);
    expect(provider.themeMode, ThemeMode.dark);

    final reloaded = await ThemeProvider.load();
    expect(reloaded.themeMode, ThemeMode.dark);

    await reloaded.setThemeMode(ThemeMode.light);
    final reloadedLight = await ThemeProvider.load();
    expect(reloadedLight.themeMode, ThemeMode.light);
  });

  test('OfflineAiEngine handles greetings, personal data, and math offline', () {
    const engine = OfflineAiEngine();
    final ctx = AssistantStudentContext(
      profile: sampleProfile,
      progressMap: {
        'physics': SubjectProgress(
          subjectId: 'physics',
          completedChapters: 5,
          totalChapters: 14,
          lastTopic: 'Optics',
          updatedAt: DateTime(2026, 12, 22),
        ),
      },
      notes: [
        StudyNote(
          id: 'n1',
          subjectId: 'physics',
          title: 'Lens Formula',
          content: '1/f = 1/v - 1/u',
          createdAt: DateTime(2026, 12, 22),
          updatedAt: DateTime(2026, 12, 22),
        ),
      ],
      selectedSubjectName: 'Physics',
    );

    final greet = engine.respond(prompt: 'Hi', ctx: ctx);
    expect(greet.handledLocally, isTrue);
    expect(greet.reply, contains('AARTAV AI'));
    expect(greet.reply, contains('Aarav'));

    final hindiGreet = engine.respond(prompt: 'नमस्ते', ctx: ctx);
    expect(hindiGreet.handledLocally, isTrue);

    final math = engine.respond(prompt: '(25 * 4) + 20', ctx: ctx);
    expect(math.handledLocally, isTrue);
    expect(math.reply, contains('120'));

    final progress = engine.respond(prompt: 'physics progress', ctx: ctx);
    expect(progress.handledLocally, isTrue);
    expect(progress.reply, contains('5 / 14'));

    final notes = engine.respond(prompt: 'my notes', ctx: ctx);
    expect(notes.handledLocally, isTrue);
    expect(notes.reply, contains('Lens Formula'));

    final external = engine.respond(
      prompt: 'Explain quantum chromodynamics quark confinement in detail',
      ctx: ctx,
    );
    expect(external.handledLocally, isFalse);
  });

  testWidgets('Unconfigured Firebase renders FirebaseSetupScreen gracefully',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final themeProvider = await ThemeProvider.load();

    await tester.pumpWidget(
      NtpsStudyHubApp(
        themeProvider: themeProvider,
        firebaseReady: false,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Connect Firebase'), findsOneWidget);
    expect(find.text('Retry Connection'), findsOneWidget);
  });

  testWidgets('FloatingGlassBottomNav renders all 5 tabs and switches index',
      (tester) async {
    var selected = 0;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: StatefulBuilder(
          builder: (context, setState) {
            return Scaffold(
              body: Stack(
                children: [
                  FloatingGlassBottomNav(
                    items: FloatingGlassBottomNav.defaultItems,
                    currentIndex: selected,
                    onTap: (i) => setState(() => selected = i),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );

    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Chats'), findsOneWidget);
    expect(find.text('Study'), findsOneWidget);
    expect(find.text('AARTAV AI'), findsOneWidget);
    expect(find.text('Profile'), findsOneWidget);

    await tester.tap(find.text('Study'));
    await tester.pumpAndSettle();
    expect(selected, 2);

    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    expect(selected, 4);
  });

  testWidgets('Empty HomeScreen shows non-scrollable animated hub state',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final previewFirestore = LocalPreviewFirestoreService();
    await tester.pumpWidget(
      Provider<FirestoreService>.value(
        value: previewFirestore,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: HomeScreen(
              profile: sampleProfile,
              onNavigateTab: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.byType(EmptyHubAnimation), findsOneWidget);
    expect(find.text('Your space is ready'), findsOneWidget);
    expect(find.byType(ListView), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('WelcomeBanner and SubjectsGrid render in dark mode',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                WelcomeBanner(
                  profile: sampleProfile,
                  overallProgress: 0.42,
                  completedChapters: 33,
                  totalChapters: 79,
                ),
                const SizedBox(height: 16),
                SubjectsGrid(
                  progressMap: const {},
                  onSubjectTap: (_) {},
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Aarav Sharma'), findsOneWidget);
    expect(find.text('42%'), findsOneWidget);
    expect(find.text('Physics'), findsOneWidget);
    expect(find.text('Chemistry'), findsOneWidget);
    expect(find.text('Mathematics'), findsOneWidget);
    expect(find.text('Biology'), findsOneWidget);
    expect(find.text('Hindi'), findsOneWidget);
    expect(find.text('English'), findsOneWidget);
  });
}
