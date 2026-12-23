import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ntps_study_hub/app.dart';
import 'package:ntps_study_hub/core/theme/app_theme.dart';
import 'package:ntps_study_hub/core/theme/theme_provider.dart';
import 'package:ntps_study_hub/core/widgets/ios_bottom_nav.dart';
import 'package:ntps_study_hub/features/chat/screens/chats_screen.dart';
import 'package:ntps_study_hub/features/home/screens/home_screen.dart';
import 'package:ntps_study_hub/features/home/widgets/empty_hub_animation.dart';
import 'package:ntps_study_hub/features/home/widgets/learning_sections.dart';
import 'package:ntps_study_hub/features/home/widgets/welcome_banner.dart';
import 'package:ntps_study_hub/models/ai_quota.dart';
import 'package:ntps_study_hub/models/study_models.dart';
import 'package:ntps_study_hub/models/user_profile.dart';
import 'package:ntps_study_hub/services/firestore_service.dart';
import 'package:ntps_study_hub/services/local_prefs_service.dart';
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

  test('LocalPrefsService caps profile completion popup counter accurately',
      () async {
    SharedPreferences.setMockInitialValues({});
    const prefs = LocalPrefsService();

    expect(await prefs.getProfilePromptCount('u1'), 0);
    expect(await prefs.incrementProfilePromptCount('u1'), 1);
    expect(await prefs.incrementProfilePromptCount('u1'), 2);
    expect(await prefs.getProfilePromptCount('u1'), 2);
    expect(await prefs.getProfilePromptCount('u2'), 0);
  });

  test('UserProfile.deriveNameFromEmail handles empty displayName cleanly', () {
    expect(
      UserProfile.deriveNameFromEmail('priya.verma99@gmail.com'),
      'Priya Verma',
    );
    expect(UserProfile.deriveNameFromEmail(''), 'Student');
  });

  test('OfflineAiEngine handles bilingual greetings, math, units & GK', () {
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
      attempts: const [],
      selectedSubjectName: 'Physics',
    );

    final greet = engine.respond(prompt: 'Hi', ctx: ctx);
    expect(greet.handledLocally, isTrue);
    expect(greet.reply, contains('AARTAV AI'));

    final hindiGreet = engine.respond(prompt: 'नमस्ते', ctx: ctx);
    expect(hindiGreet.handledLocally, isTrue);
    expect(hindiGreet.reply, contains('AARTAV AI'));

    expect(engine.respond(prompt: '15% of 200', ctx: ctx).reply, contains('30'));
    expect(engine.respond(prompt: 'sqrt(144)', ctx: ctx).reply, contains('12'));
    expect(engine.respond(prompt: '2^8', ctx: ctx).reply, contains('256'));
    expect(
      engine.respond(prompt: 'avg 10, 20, 30', ctx: ctx).reply,
      contains('20'),
    );
    expect(
      engine.respond(prompt: '5 km to m', ctx: ctx).reply,
      contains('5000'),
    );

    final newton = engine.respond(prompt: 'न्यूटन के नियम बताओ', ctx: ctx);
    expect(newton.handledLocally, isTrue);
    expect(newton.reply, contains('F = ma'));

    final india = engine.respond(prompt: 'capital of india', ctx: ctx);
    expect(india.handledLocally, isTrue);
    expect(india.reply, contains('New Delhi'));

    final external = engine.respond(
      prompt: 'Explain quantum chromodynamics quark confinement in detail',
      ctx: ctx,
    );
    expect(external.handledLocally, isFalse);
  });

  testWidgets('ChatsScreen blocks access until phone number is saved',
      (tester) async {
    final noPhone = UserProfile(
      uid: 'u_new',
      fullName: 'Google User',
      email: 'new@gmail.com',
      createdAt: DateTime(2026, 12, 23),
      lastLogin: DateTime(2026, 12, 23),
      profileCompleted: false,
    );
    final previewFirestore = LocalPreviewFirestoreService();

    await tester.pumpWidget(
      Provider<FirestoreService>.value(
        value: previewFirestore,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(body: ChatsScreen(profile: noPhone)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Add Phone Number to Unlock Chat'), findsOneWidget);
    expect(find.text('Add Phone Number'), findsOneWidget);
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

  test('OfflineAiEngine supports quadratic, factorial, SI, speed units & follow-ups', () {
    const engine = OfflineAiEngine();
    final ctx = AssistantStudentContext(
      profile: sampleProfile,
      progressMap: const {},
      notes: const [],
      attempts: const [],
      selectedSubjectName: 'Physics',
      recentHistory: [
        AiChatMessage(
          id: 'm1',
          role: 'assistant',
          content: "Newton's Three Laws of Motion: F = ma.",
          createdAt: DateTime(2026, 12, 23),
        ),
      ],
    );

    final quad = engine.respond(prompt: 'quad 1 -5 6', ctx: ctx);
    expect(quad.handledLocally, isTrue);
    expect(quad.confidence, equals(1.0));
    expect(quad.reply, contains('3'));
    expect(quad.reply, contains('2'));

    expect(engine.respond(prompt: '5!', ctx: ctx).reply, contains('120'));
    expect(engine.respond(prompt: 'si 1000 5 2', ctx: ctx).reply, contains('100'));
    expect(engine.respond(prompt: '36 km/h to m/s', ctx: ctx).reply, contains('10'));

    final ex = engine.respond(prompt: 'example', ctx: ctx);
    expect(ex.handledLocally, isTrue);
    expect(ex.reply, contains('6 N'));

    final deep = engine.respond(
      prompt: 'Write a detailed python code comparing merge sort and quick sort with proof',
      ctx: ctx,
    );
    expect(deep.handledLocally, isFalse);
    expect(deep.confidence, lessThan(0.72));
  });

  test('LocalPrefsService caches UserProfile and isolates BYOK key', () async {
    SharedPreferences.setMockInitialValues({});
    const prefs = LocalPrefsService();

    await prefs.saveCachedProfile(sampleProfile);
    final loaded = await prefs.getCachedProfile('u1');
    expect(loaded, isNotNull);
    expect(loaded!.fullName, 'Aarav Sharma');
    expect(loaded.phone, '+919876543210');

    expect(await prefs.hasUserByokKey(), isFalse);
    await prefs.saveGeminiApiKey('AIza_user_test_key');
    expect(await prefs.hasUserByokKey(), isTrue);
    expect(await prefs.getUserByokApiKey(), 'AIza_user_test_key');

    await prefs.clearCachedProfile('u1');
    expect(await prefs.getCachedProfile('u1'), isNull);
  });

  test('AiQuotaStatus calculates remaining limits and BYOK bypass cleanly', () {
    final fresh = AiQuotaStatus(dateKey: '2026-12-23', used: 3, limit: 10);
    expect(fresh.remaining, 7);
    expect(fresh.isExhausted, isFalse);

    final maxed = AiQuotaStatus(dateKey: '2026-12-23', used: 10, limit: 10);
    expect(maxed.remaining, 0);
    expect(maxed.isExhausted, isTrue);

    final byok = AiQuotaStatus(
      dateKey: '2026-12-23',
      used: 10,
      limit: 10,
      isByok: true,
    );
    expect(byok.isExhausted, isFalse);
    expect(byok.remaining, 10);
    expect(AiQuotaStatus.todayUtcKey(DateTime.utc(2026, 12, 23)), '2026-12-23');
  });
}
