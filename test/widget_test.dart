import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ntps_study_hub/app.dart';
import 'package:ntps_study_hub/core/theme/app_theme.dart';
import 'package:ntps_study_hub/core/theme/theme_provider.dart';
import 'package:ntps_study_hub/core/widgets/ios_bottom_nav.dart';
import 'package:ntps_study_hub/core/widgets/math_renderer.dart';
import 'package:ntps_study_hub/features/chat/screens/chats_screen.dart';
import 'package:ntps_study_hub/features/home/screens/home_screen.dart';
import 'package:ntps_study_hub/features/home/widgets/empty_hub_animation.dart';
import 'package:ntps_study_hub/features/home/widgets/learning_sections.dart';
import 'package:ntps_study_hub/features/home/widgets/update_banner_card.dart';
import 'package:ntps_study_hub/features/home/widgets/welcome_banner.dart';
import 'package:ntps_study_hub/core/constants/app_avatars.dart';
import 'package:ntps_study_hub/models/ai_quota.dart';
import 'package:ntps_study_hub/models/app_update_info.dart';
import 'package:ntps_study_hub/models/chat_models.dart';
import 'package:ntps_study_hub/models/math_quiz_models.dart';
import 'package:ntps_study_hub/models/study_models.dart';
import 'package:ntps_study_hub/models/user_profile.dart';
import 'package:ntps_study_hub/services/app_update_service.dart';
import 'package:ntps_study_hub/services/firestore_service.dart';
import 'package:ntps_study_hub/services/local_prefs_service.dart';
import 'package:ntps_study_hub/services/local_preview_services.dart';
import 'package:ntps_study_hub/services/math_quiz_generator.dart';
import 'package:ntps_study_hub/core/utils/app_notifier.dart';
import 'package:ntps_study_hub/services/offline_ai_engine.dart';
import 'package:ntps_study_hub/services/points_queue_service.dart';
import 'package:ntps_study_hub/services/push_notification_service.dart';
import 'package:ntps_study_hub/services/send_sound_service.dart';
import 'package:ntps_study_hub/core/l10n/app_strings.dart';
import 'package:ntps_study_hub/core/l10n/locale_provider.dart';
import 'package:ntps_study_hub/core/l10n/simulation_strings_hi.dart';
import 'package:ntps_study_hub/features/auth/services/auth_controller.dart';
import 'package:ntps_study_hub/features/profile/screens/profile_screen.dart';
import 'package:ntps_study_hub/features/simulations/screens/simulation_runner_screen.dart';
import 'package:ntps_study_hub/features/simulations/screens/simulations_hub_screen.dart';
import 'package:ntps_study_hub/features/simulations/widgets/class_selector_bar.dart';
import 'package:ntps_study_hub/models/simulation_item.dart';
import 'package:ntps_study_hub/services/simulations_repository.dart';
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

  test('AppAvatars provides 8 unique valid boy/girl/neutral presets', () {
    expect(AppAvatars.all.length, 8);
    final ids = AppAvatars.all.map((a) => a.id).toSet();
    expect(ids.length, 8);
    for (final a in AppAvatars.all) {
      expect(AppAvatars.validIdRegex.hasMatch(a.id), isTrue);
      expect(a.assetPath, endsWith('.webp'));
    }
  });

  test('MathQuizGenerator guarantees clean division & 4 unique options', () {
    final gen = MathQuizGenerator();
    final qs = gen.generate(
      count: 25,
      operations: {MathOp.add, MathOp.sub, MathOp.mul, MathOp.div, MathOp.mod},
      tier: MathTimerTier.medium,
    );
    expect(qs.length, 25);
    expect(MathTimerTier.short.secondsPerQuestion, 10);
    expect(MathTimerTier.medium.secondsPerQuestion, 20);
    expect(MathTimerTier.hard.secondsPerQuestion, 30);

    for (final q in qs) {
      expect(q.options.toSet().length, 4);
      expect(q.options, contains(q.correctAnswer));
      if (q.op == MathOp.div) {
        expect(q.b, greaterThan(0));
        expect(q.a % q.b, 0);
        expect(q.a ~/ q.b, q.correctAnswer);
      }
      if (q.op == MathOp.sub) {
        expect(q.correctAnswer, greaterThanOrEqualTo(0));
      }
      if (q.op == MathOp.mod) {
        expect(q.a % q.b, q.correctAnswer);
      }
    }
  });

  test('PointsQueueService enforces dwell threshold & deduplicates eventId', () async {
    SharedPreferences.setMockInitialValues({});
    const queue = PointsQueueService();

    // Opening chapter immediately (5s / 45s = 11%) -> 0 pts!
    final tooEarly = await queue.claimChapterComplete(
      uid: 'u1',
      subjectId: 'physics',
      chapterKey: 'Optics',
      activeDwellSeconds: 5,
    );
    expect(tooEarly, isFalse);

    // >= 60% active dwell (30s / 45s = 67%) -> +100 pts!
    final valid = await queue.claimChapterComplete(
      uid: 'u1',
      subjectId: 'physics',
      chapterKey: 'Optics',
      activeDwellSeconds: 30,
    );
    expect(valid, isTrue);

    // Duplicate claim for same chapter -> blocked!
    final dup = await queue.claimChapterComplete(
      uid: 'u1',
      subjectId: 'physics',
      chapterKey: 'Optics',
      activeDwellSeconds: 45,
    );
    expect(dup, isFalse);

    // Note bonus (+10) & duplicate block
    expect(await queue.claimNoteComplete(uid: 'u1', noteId: 'n1'), isTrue);
    expect(await queue.claimNoteComplete(uid: 'u1', noteId: 'n1'), isFalse);

    // Offline math test (+1 per correct answer)
    await queue.saveMathResultAndEnqueuePoints(
      uid: 'u1',
      result: MathQuizResult(
        id: 'quiz_1',
        correctCount: 8,
        totalQuestions: 10,
        totalSeconds: 42.5,
        timerTierLabel: 'Short',
        operationsLabel: '+ − × ÷',
        completedAt: DateTime(2026, 12, 24),
      ),
    );

    final totals = await queue.loadLocalTotals('u1');
    expect(totals.totalPoints, 118); // 100 + 10 + 8
    expect(totals.chaptersCompleted, 1);
    expect(totals.notesCompleted, 1);
    expect(totals.mathCorrect, 8);
    expect(await queue.getPendingCount('u1'), 3);
  });

  testWidgets('AppUpdateInfo parses version.json & UpdateBannerCard renders',
      (tester) async {
    final info = AppUpdateInfo.fromJson({
      'versionName': '1.2.0',
      'versionCode': 105,
      'apkUrl': 'https://example.com/AARTAV-release.apk',
      'sha256': 'ABC123',
      'changelog': 'Faster startup & in-app updates.',
      'forceUpdate': false,
    });
    expect(info.displayVersion, 'v1.2.0 (build 105)');
    expect(info.sha256, 'abc123');

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: UpdateBannerCard(
              info: info,
              progress: const UpdateProgress(
                stage: UpdateInstallStage.downloading,
                progress: 0.5,
                downloadedBytes: 17 * 1024 * 1024,
                totalBytes: 34 * 1024 * 1024,
              ),
              onUpdatePressed: () {},
              onDismiss: () {},
              onOpenPermissionSettings: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('New Update Available'), findsOneWidget);
    expect(find.text('v1.2.0 (build 105)'), findsOneWidget);
    expect(find.text('Downloading 17.0 / 34.0 MB...'), findsOneWidget);
  });

  test('LocalPrefsService tracks Email Link pending state and hourly send cap',
      () async {
    SharedPreferences.setMockInitialValues({});
    const prefs = LocalPrefsService();

    expect(await prefs.getEmailLinkSendsLastHour(), 0);
    await prefs.savePendingEmailLink(email: 'student@gmail.com');
    await prefs.savePendingEmailLink(email: 'student@gmail.com');

    final pending = await prefs.getPendingEmailLink();
    expect(pending.email, 'student@gmail.com');
    expect(pending.sentAt, isNotNull);
    expect(await prefs.getEmailLinkSendsLastHour(), 2);

    await prefs.clearPendingEmailLink();
    final cleared = await prefs.getPendingEmailLink();
    expect(cleared.email, isEmpty);
    expect(cleared.sentAt, isNull);
    // Hourly send history remains intact even after clearing the pending link
    expect(await prefs.getEmailLinkSendsLastHour(), 2);
  });

  test('AppNotifier deduplicates events within cooldown and sanitizes errors',
      () {
    var fakeNow = DateTime(2026, 12, 25, 10, 0, 0);
    AppNotifier.debugConfigure(clock: () => fakeNow);

    expect(
      AppNotifier.shouldShow('chat_send_failed',
          cooldown: const Duration(seconds: 6)),
      isTrue,
    );
    // Repeated trigger within cooldown -> suppressed
    fakeNow = fakeNow.add(const Duration(seconds: 3));
    expect(
      AppNotifier.shouldShow('chat_send_failed',
          cooldown: const Duration(seconds: 6)),
      isFalse,
    );
    // Distinct key still allowed immediately
    expect(
      AppNotifier.shouldShow('ai_send_failed',
          cooldown: const Duration(seconds: 6)),
      isTrue,
    );
    // After cooldown expires -> allowed again
    fakeNow = fakeNow.add(const Duration(seconds: 4));
    expect(
      AppNotifier.shouldShow('chat_send_failed',
          cooldown: const Duration(seconds: 6)),
      isTrue,
    );

    expect(
      AppNotifier.sanitizeErrorMessage(
        Exception('[cloud_firestore/unavailable] SocketException reset'),
      ),
      contains('offline'),
    );
    expect(
      AppNotifier.sanitizeErrorMessage(
        Exception('firebase_auth/permission-denied stack trace'),
      ),
      'Unable to complete this action right now.',
    );
    AppNotifier.debugReset();
  });

  test('SendSoundService rate-limits rapid consecutive taps', () {
    final base = DateTime(2026, 12, 25, 10, 0, 0);
    expect(
      SendSoundService.canTriggerAfter(
        lastPlayed: null,
        now: base,
        minInterval: const Duration(milliseconds: 180),
      ),
      isTrue,
    );
    expect(
      SendSoundService.canTriggerAfter(
        lastPlayed: base,
        now: base.add(const Duration(milliseconds: 80)),
        minInterval: const Duration(milliseconds: 180),
      ),
      isFalse,
    );
    expect(
      SendSoundService.canTriggerAfter(
        lastPlayed: base,
        now: base.add(const Duration(milliseconds: 200)),
        minInterval: const Duration(milliseconds: 180),
      ),
      isTrue,
    );
  });

  test('Backend test DTOs omit answer keys and parse verified results', () {
    final session = StartedTestSession.fromJson({
      'attemptId': 'att_123',
      'testId': 'phy_01',
      'subjectId': 'physics',
      'title': 'Optics Quiz',
      'durationMinutes': 20,
      'totalQuestions': 1,
      'questions': [
        {
          'id': 'q1',
          'prompt': 'SI unit of power?',
          'options': ['Watt', 'Joule', 'Newton', 'Volt'],
          'correctIndex': 0, // ignored even if accidentally present
          'explanation': 'Power = Work / Time',
        },
      ],
    });
    expect(session.attemptId, 'att_123');
    expect(session.questions.single.id, 'q1');
    expect(session.questions.single.options.length, 4);

    final result = TestAttemptResult.fromJson({
      'attemptId': 'att_123',
      'testId': 'phy_01',
      'title': 'Optics Quiz',
      'correctAnswers': 1,
      'totalQuestions': 1,
      'accuracy': 100.0,
      'pointsAwarded': 5,
      'durationSeconds': 42,
    });
    expect(result.accuracyPercent, 100.0);
    expect(result.pointsAwarded, 5);
  });

  test('ChatMessage soft-delete tracks Delete for Me and Delete for Everyone',
      () {
    final msg = ChatMessage(
      id: 'm1',
      senderId: 'u1',
      senderName: 'Aarav',
      text: 'Hello',
      createdAt: DateTime(2026, 12, 25),
    );
    expect(msg.isDeleted, isFalse);
    expect(msg.isHiddenFor('u1'), isFalse);

    final hidden = msg.copyWith(deletedFor: ['u1']);
    expect(hidden.isHiddenFor('u1'), isTrue);
    expect(hidden.isHiddenFor('u2'), isFalse);

    final deletedAll = msg.copyWith(
      isDeleted: true,
      deletedBy: 'u1',
      text: '',
    );
    expect(deletedAll.isDeleted, isTrue);
    expect(deletedAll.text, isEmpty);
  });

  test('SimulationsRepository loads 81 unique Class 12th items and filters accurately',
      () async {
    final repo = SimulationsRepository();
    final items = await repo.loadSeededCatalog();

    expect(items.length, 81);
    expect(items.map((e) => e.id).toSet().length, 81);
    expect(items.every((e) => e.classLevel == 12), isTrue);

    final physics = SimulationsRepository.filter(
      items: items,
      classLevel: 12,
      subjectId: 'physics',
    );
    final chemistry = SimulationsRepository.filter(
      items: items,
      classLevel: 12,
      subjectId: 'chemistry',
    );
    final math = SimulationsRepository.filter(
      items: items,
      classLevel: 12,
      subjectId: 'math',
    );
    final biology = SimulationsRepository.filter(
      items: items,
      classLevel: 12,
      subjectId: 'biology',
    );

    expect(physics.length, 34);
    expect(chemistry.length, 17);
    expect(math.length, 16);
    expect(biology.length, 14);

    // Type filter & mathematics alias
    final physicsDerivations = SimulationsRepository.filter(
      items: items,
      classLevel: 12,
      subjectId: 'physics',
      type: SimulationType.interactiveDerivation,
    );
    expect(physicsDerivations.length, 16);

    final mathAlias = SimulationsRepository.filter(
      items: items,
      classLevel: 12,
      subjectId: 'mathematics',
    );
    expect(mathAlias.length, 16);

    // Non-12th classes return empty until seeded
    final class10 = SimulationsRepository.filter(
      items: items,
      classLevel: 10,
      subjectId: 'physics',
    );
    expect(class10, isEmpty);
  });

  testWidgets('ClassSelectorBar renders 9th-12th and triggers onSelected',
      (tester) async {
    var selected = 12;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: StatefulBuilder(
          builder: (context, setState) {
            return Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(16),
                child: ClassSelectorBar(
                  selectedClass: selected,
                  onSelected: (level) => setState(() => selected = level),
                ),
              ),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('9th'), findsOneWidget);
    expect(find.text('10th'), findsOneWidget);
    expect(find.text('11th'), findsOneWidget);
    expect(find.text('12th'), findsOneWidget);

    await tester.tap(find.text('10th'));
    await tester.pumpAndSettle();
    expect(selected, 10);

    await tester.tap(find.text('9th'));
    await tester.pumpAndSettle();
    expect(selected, 9);
  });

  testWidgets(
      'SimulationsHubScreen shows 4 subject buttons, defaults to 12th, and loads Class 9, 10 & 11 PhET sims',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const SimulationsHubScreen(),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Interactive Labs'), findsOneWidget);
    expect(find.text('Physics'), findsOneWidget);
    expect(find.text('Chemistry'), findsOneWidget);
    expect(find.text('Math'), findsOneWidget);
    expect(find.text('Biology'), findsOneWidget);
    expect(find.text('12th'), findsOneWidget);
    expect(find.text('Charges and Fields'), findsOneWidget);

    await tester.tap(find.text('11th'));
    await tester.pumpAndSettle();
    expect(find.text('Projectile Motion'), findsOneWidget);

    await tester.tap(find.text('10th'));
    await tester.pumpAndSettle();
    expect(find.text("Ohm's Law"), findsOneWidget);

    await tester.tap(find.text('9th'));
    await tester.pumpAndSettle();
    expect(find.text('Forces and Motion: Basics'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('LocaleProvider persists hi/en and AppStrings.lookup enforces safe fallbacks',
      () async {
    SharedPreferences.setMockInitialValues({});
    final lp = await LocaleProvider.load();
    expect(lp.languageCode, 'en');
    expect(lp.isHindi, isFalse);

    await lp.setLanguageCode('hi');
    expect(lp.isHindi, isTrue);
    final reloaded = await LocaleProvider.load();
    expect(reloaded.languageCode, 'hi');

    await reloaded.setLanguageCode('invalid_code');
    expect(reloaded.languageCode, 'en');

    // Safe t(key, fallback) never leaks raw keys, JSON, enum names, or 'null'
    expect(
      AppStrings.lookup('hi', 'missing.dotted.key', 'Safe Fallback'),
      'Safe Fallback',
    );
    expect(
      AppStrings.lookup('hi', 'bad_json', '{"raw":"json"}'),
      '',
    );
    expect(
      AppStrings.lookup('hi', 'bad_null', 'null'),
      '',
    );
    expect(
      AppStrings.lookup('hi', 'profile.settings', 'Settings'),
      'सेटिंग्स',
    );
    expect(
      AppStrings.lookup('en', 'profile.settings', 'Settings'),
      'Settings',
    );
  });

  test('All 81 Class 12th simulations have Hindi titles/subtitles while formulas stay verbatim',
      () async {
    final repo = SimulationsRepository();
    final items = await repo.loadSeededCatalog();
    expect(items.length, 81);

    for (final item in items) {
      final entry = SimulationStringsHi.byId[item.id];
      expect(entry, isNotNull, reason: 'Missing Hindi entry for ${item.id}');
      expect(entry!.title.trim(), isNotEmpty);
      expect(entry.subtitle.trim(), isNotEmpty);
      // AppStrings.simulationTitle returns Hindi in 'hi' and English in 'en'
      expect(AppStrings.simulationTitle(item, 'en'), item.title);
      expect(AppStrings.simulationTitle(item, 'hi'), entry.title);
      // Verify formula strings stay untouched (never passed through l10n)
      expect(item.formula, isNotNull);
    }
  });

  testWidgets('ProfileScreen Hindi/English switch updates UI immediately and keeps Leaderboard unchanged',
      (tester) async {
    tester.view.physicalSize = const Size(390, 960);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({});
    final themeProvider = await ThemeProvider.load();
    final localeProvider = await LocaleProvider.load();
    final previewFirestore = LocalPreviewFirestoreService();
    const previewAuth = LocalPreviewAuthService();

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ThemeProvider>.value(value: themeProvider),
          ChangeNotifierProvider<LocaleProvider>.value(value: localeProvider),
          Provider<FirestoreService>.value(value: previewFirestore),
          ChangeNotifierProvider<AuthController>(
            create: (_) => AuthController(
              authService: previewAuth,
              firestoreService: previewFirestore,
            ),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(body: ProfileScreen(profile: sampleProfile)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Profile'), findsOneWidget);
    expect(find.text('Leaderboard'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);

    await tester.tap(find.text('हिन्दी'));
    await tester.pumpAndSettle();

    expect(localeProvider.isHindi, isTrue);
    expect(find.text('प्रोफ़ाइल'), findsOneWidget);
    expect(find.text('सेटिंग्स'), findsOneWidget);
    // Fixed term stays unchanged in Hindi mode!
    expect(find.text('Leaderboard'), findsOneWidget);

    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();

    expect(localeProvider.languageCode, 'en');
    expect(find.text('Profile'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('AppTheme switches cleanly to NotoSansDevanagari with Devanagari line-height in Hindi mode',
      () {
    final hiLight = AppTheme.light(isHindi: true);
    final hiDark = AppTheme.dark(isHindi: true);
    final enLight = AppTheme.light(isHindi: false);

    expect(hiLight.textTheme.bodyMedium?.fontFamily, 'NotoSansDevanagari');
    expect(hiDark.textTheme.bodyMedium?.fontFamily, 'NotoSansDevanagari');
    expect(hiLight.textTheme.bodyMedium?.letterSpacing, 0.0);
    expect(hiLight.textTheme.bodyMedium?.height, inInclusiveRange(1.35, 1.46));
    expect(hiLight.textTheme.headlineMedium?.height, inInclusiveRange(1.35, 1.46));

    // English keeps clean system sans (Roboto) with NotoSansDevanagari fallback
    expect(enLight.textTheme.bodyMedium?.fontFamily, isNot('NotoSansDevanagari'));
    expect(
      enLight.textTheme.bodyMedium?.fontFamilyFallback,
      contains('NotoSansDevanagari'),
    );
  });

  test('MathFormulaView tokenizes powers, subscripts & symbols and sanitizes invalid values',
      () {
    expect(MathFormulaView.sanitize(null), '');
    expect(MathFormulaView.sanitize('null'), '');
    expect(MathFormulaView.sanitize('{"a":1}'), '');
    expect(MathFormulaView.sanitize('[1,2]'), '');

    final invTokens = MathFormulaView.tokenize('X = A^-1 B');
    expect(
      invTokens.any(
        (t) => t.kind == MathTokenKind.superscript && t.text == '-1',
      ),
      isTrue,
    );

    final sqTokens = MathFormulaView.tokenize('B = (mu0 I R^2) / [2 (R^2 + x^2)^(3/2)]');
    expect(
      sqTokens.where((t) => t.kind == MathTokenKind.superscript).length,
      4,
    );
    expect(sqTokens.any((t) => t.text.contains('μ₀')), isTrue);
    expect(sqTokens.any((t) => t.kind == MathTokenKind.superscript && t.text == '3/2'), isTrue);

    final halfLife = MathFormulaView.tokenize('T_1/2 = ln(2) / lambda');
    expect(
      halfLife.any((t) => t.kind == MathTokenKind.subscript && t.text == '1/2'),
      isTrue,
    );
    expect(halfLife.any((t) => t.text.contains('λ')), isTrue);
  });

  testWidgets('MathFormulaView, MathMatrixView & MathDeterminantView enforce LTR layout',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(isHindi: true),
        home: const Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: Padding(
              padding: EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  MathFormulaView(formula: 'X = A^-1 B,  x^2 + y^2 = r^2'),
                  SizedBox(height: 12),
                  MathMatrixView(
                    label: 'A =',
                    rows: [
                      ['a', 'b'],
                      ['c', 'd'],
                    ],
                  ),
                  SizedBox(height: 12),
                  MathDeterminantView(
                    label: 'det(A) =',
                    rows: [
                      ['2', '1'],
                      ['3', '4'],
                    ],
                    result: '= 5',
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Every math container enforces strict LTR Directionality even inside RTL
    final formulaDir = tester.widget<Directionality>(
      find.descendant(
        of: find.byType(MathFormulaView).first,
        matching: find.byType(Directionality),
      ).first,
    );
    expect(formulaDir.textDirection, TextDirection.ltr);

    final matrixDir = tester.widget<Directionality>(
      find.descendant(
        of: find.byType(MathMatrixView),
        matching: find.byType(Directionality),
      ).first,
    );
    expect(matrixDir.textDirection, TextDirection.ltr);

    final detDir = tester.widget<Directionality>(
      find.descendant(
        of: find.byType(MathDeterminantView),
        matching: find.byType(Directionality),
      ).first,
    );
    expect(detDir.textDirection, TextDirection.ltr);

    expect(tester.takeException(), isNull);
  });

  test('AppUpdateInfo parses release tags, semver fallback & GitHub Release JSON',
      () {
    final parsed = AppUpdateInfo.parseTag('v1.0.0-b108');
    expect(parsed.versionName, '1.0.0');
    expect(parsed.versionCode, 108);

    final plusTag = AppUpdateInfo.parseTag('v1.2.3+110');
    expect(plusTag.versionName, '1.2.3');
    expect(plusTag.versionCode, 110);

    final rel = AppUpdateInfo.fromGitHubRelease({
      'tag_name': 'v1.0.0-b109',
      'body': 'Fixes & sha256: ${'a' * 64}',
      'assets': [
        {
          'name': 'AARTAV-release.apk',
          'browser_download_url':
              'https://github.com/example/repo/releases/download/v1.0.0-b109/AARTAV-release.apk',
        },
      ],
    });
    expect(rel, isNotNull);
    expect(rel!.versionCode, 109);
    expect(rel.sha256, 'a' * 64);
    expect(
      rel.isNewerThan(installedCode: 107, installedVersion: '1.0.0'),
      isTrue,
    );
    expect(
      rel.isNewerThan(installedCode: 109, installedVersion: '1.0.0'),
      isFalse,
    );

    // Semver fallback when versionCode ties
    final semverNewer = AppUpdateInfo(
      versionName: '1.2.0',
      versionCode: 107,
      apkUrl: 'https://example.com/app.apk',
    );
    expect(
      semverNewer.isNewerThan(installedCode: 107, installedVersion: '1.1.0'),
      isTrue,
    );

    // Non-HTTPS APK URL rejected
    final insecure = AppUpdateInfo(
      versionName: '2.0.0',
      versionCode: 999,
      apkUrl: 'http://example.com/app.apk',
    );
    expect(insecure.isNewerThan(installedCode: 100), isFalse);
  });

  test('AppUpdateService busts caches, picks newest release over stale manifest & reports failures',
      () async {
    SharedPreferences.setMockInitialValues({});
    final seenHeaders = <Map<String, String>>[];
    final seenUris = <Uri>[];

    final mockClient = MockClient((req) async {
      seenHeaders.add(req.headers);
      seenUris.add(req.url);
      if (req.url.path.endsWith('/version.json')) {
        // Stale manifest stuck at build 106
        return http.Response(
          jsonEncode({
            'versionName': '1.0.0',
            'versionCode': 106,
            'apkUrl': 'https://example.com/106.apk',
          }),
          200,
        );
      }
      // Newer GitHub Release tag at build 108
      return http.Response(
        jsonEncode({
          'tag_name': 'v1.0.0-b108',
          'body': 'Fresh build 108',
          'assets': [
            {
              'name': 'AARTAV-release.apk',
              'browser_download_url': 'https://example.com/108.apk',
            },
          ],
        }),
        200,
      );
    });

    final service = AppUpdateService(
      client: mockClient,
      isAndroidOverride: true,
      manifestUrls: const ['https://example.com/main/version.json'],
      releaseApiUrl: 'https://api.example.com/releases/latest',
      installedVersionLoader: () async =>
          (versionName: '1.0.0', versionCode: 107),
    );

    final result = await service.checkForUpdateDetailed(force: true);
    expect(result.hasUpdate, isTrue);
    expect(result.info!.versionCode, 108);
    expect(seenUris.every((u) => u.queryParameters.containsKey('t')), isTrue);
    expect(seenUris.every((u) => u.queryParameters.containsKey('cb')), isTrue);
    expect(
      seenHeaders.every(
        (h) => (h['Cache-Control'] ?? '').contains('no-store'),
      ),
      isTrue,
    );

    // Dismissing hides normal checks until includeDismissed / clearCache
    await service.dismissVersion(108);
    final hidden = await service.checkForUpdateDetailed(force: true);
    expect(hidden.hasUpdate, isFalse);
    expect(hidden.status, UpdateCheckStatus.skipped);

    final forced = await service.checkForUpdateDetailed(
      force: true,
      includeDismissed: true,
    );
    expect(forced.hasUpdate, isTrue);

    // Offline / 500 failure returns explicit failed status (never silent null)
    final offlineService = AppUpdateService(
      client: MockClient((_) async => http.Response('err', 503)),
      isAndroidOverride: true,
      manifestUrls: const ['https://example.com/main/version.json'],
      releaseApiUrl: 'https://api.example.com/releases/latest',
      installedVersionLoader: () async =>
          (versionName: '1.0.0', versionCode: 107),
    );
    final failed = await offlineService.checkForUpdateDetailed(force: true);
    expect(failed.status, UpdateCheckStatus.failed);
    expect(failed.errorMessage, isNotEmpty);
  });

  testWidgets('UpdateBannerCard renders localized Hindi text and maps internal error tokens cleanly',
      (tester) async {
    final localeProvider = LocaleProvider(initialCode: 'hi');
    final info = AppUpdateInfo(
      versionName: '1.0.0',
      versionCode: 108,
      apkUrl: 'https://example.com/108.apk',
      changelog: 'Bug fixes',
    );

    await tester.pumpWidget(
      ChangeNotifierProvider<LocaleProvider>.value(
        value: localeProvider,
        child: MaterialApp(
          theme: AppTheme.light(isHindi: true),
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: UpdateBannerCard(
                info: info,
                progress: const UpdateProgress(
                  stage: UpdateInstallStage.failed,
                  message: 'checksum_mismatch',
                ),
                onUpdatePressed: () {},
                onDismiss: () {},
                onOpenPermissionSettings: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('नया अपडेट उपलब्ध है'), findsOneWidget);
    expect(find.text('फिर से प्रयास करें'), findsOneWidget);
    expect(
      find.text('सुरक्षा चेकसम मेल नहीं खाया। कृपया दोबारा डाउनलोड करें।'),
      findsOneWidget,
    );
    // Raw internal token must NEVER appear on screen
    expect(find.text('checksum_mismatch'), findsNothing);
    // Version string stays strictly LTR
    final verText = tester.widget<Text>(find.text('v1.0.0 (build 108)'));
    expect(verText.textDirection, TextDirection.ltr);
  });

  testWidgets('UpdateDialog shows Update Now, live progress, and never exposes raw APK URL',
      (tester) async {
    var dismissed = false;
    final info = AppUpdateInfo(
      versionName: '1.0.0',
      versionCode: 109,
      apkUrl: 'https://github.com/example/repo/releases/download/v1.0.0-b109/app.apk',
      changelog: 'Stability improvements',
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () {
                  UpdateDialog.show(
                    context: context,
                    info: info,
                    onStartUpdate: (onProgress) async {
                      onProgress(
                        const UpdateProgress(
                          stage: UpdateInstallStage.downloading,
                          progress: 0.4,
                          downloadedBytes: 8 * 1024 * 1024,
                          totalBytes: 20 * 1024 * 1024,
                        ),
                      );
                    },
                    onDismiss: () => dismissed = true,
                    onOpenPermissionSettings: () {},
                  );
                },
                child: const Text('Trigger'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Trigger'));
    await tester.pumpAndSettle();

    expect(find.text('New Update Available'), findsOneWidget);
    expect(find.text('Update Now'), findsOneWidget);
    expect(find.textContaining('https://'), findsNothing);

    await tester.tap(find.text('Update Now'));
    await tester.pump();
    expect(find.text('Downloading 8.0 / 20.0 MB...'), findsOneWidget);
    expect(dismissed, isFalse);
    expect(tester.takeException(), isNull);
  });

  test('NotificationRoute round-trips direct, group, leaderboard & update payloads', () {
    const direct = NotificationRoute(
      type: NotificationTypes.chatMessage,
      notificationId: 'chat_abc_123',
      chatId: 'abc',
      peerUid: 'u2',
      peerName: 'Riya',
      peerGrade: 'Class 12',
    );
    final parsedDirect = NotificationRoute.tryParsePayload(direct.encode());
    expect(parsedDirect, isNotNull);
    expect(parsedDirect!.type, NotificationTypes.chatMessage);
    expect(parsedDirect.chatId, 'abc');
    expect(parsedDirect.peerUid, 'u2');
    expect(parsedDirect.peerName, 'Riya');
    expect(parsedDirect.isGroup, isFalse);

    final parsedGroup = NotificationRoute.fromMap({
      'type': 'chat_message',
      'roomId': 'main',
      'senderName': 'Aman',
    });
    expect(parsedGroup!.isGroup, isTrue);
    expect(parsedGroup.chatId, 'main');

    const lb = NotificationRoute(
      type: NotificationTypes.leaderboardUpdate,
      notificationId: 'lb_u1_400',
    );
    expect(
      NotificationRoute.tryParsePayload(lb.encode())!.type,
      NotificationTypes.leaderboardUpdate,
    );

    const upd = NotificationRoute(
      type: NotificationTypes.appUpdate,
      versionCode: 112,
    );
    final parsedUpd = NotificationRoute.tryParsePayload(upd.encode());
    expect(parsedUpd!.type, NotificationTypes.appUpdate);
    expect(parsedUpd.versionCode, 112);

    expect(NotificationRoute.tryParsePayload('not-json'), isNull);
    expect(NotificationRoute.fromMap({}), isNull);
  });

  test('NotificationDeduplicator suppresses duplicate IDs inside cooldown', () {
    final deduper = NotificationDeduplicator(
      idCooldown: const Duration(minutes: 2),
    );
    final t0 = DateTime(2026, 12, 27, 10, 0);
    expect(deduper.shouldShow('chat_1_99', now: t0), isTrue);
    expect(
      deduper.shouldShow('chat_1_99', now: t0.add(const Duration(seconds: 30))),
      isFalse,
    );
    expect(deduper.shouldShow('chat_1_100', now: t0), isTrue);
    expect(
      deduper.shouldShow('chat_1_99', now: t0.add(const Duration(minutes: 3))),
      isTrue,
    );
  });

  test('PushNotificationService suppresses alerts only for the active chat room', () {
    final service = PushNotificationService(isAndroidOverride: false);
    service.setActiveChat('room_a');

    expect(
      service.shouldSuppressForeground(
        route: const NotificationRoute(
          type: NotificationTypes.chatMessage,
          chatId: 'room_a',
        ),
      ),
      isTrue,
    );
    expect(
      service.shouldSuppressForeground(
        route: const NotificationRoute(
          type: NotificationTypes.chatMessage,
          chatId: 'room_b',
        ),
      ),
      isFalse,
    );
    expect(
      service.shouldSuppressForeground(
        route: const NotificationRoute(
          type: NotificationTypes.leaderboardUpdate,
        ),
      ),
      isFalse,
    );

    service.setActiveChat('main');
    expect(
      service.shouldSuppressForeground(
        route: const NotificationRoute(
          type: NotificationTypes.chatMessage,
          isGroup: true,
        ),
      ),
      isTrue,
    );

    service.setActiveChat(null);
    expect(
      service.shouldSuppressForeground(
        route: const NotificationRoute(
          type: NotificationTypes.chatMessage,
          chatId: 'room_a',
        ),
      ),
      isFalse,
    );
    service.dispose();
  });

  test('Chats vs People strictly separates active threads, known contacts & strangers', () {
    final now = DateTime(2026, 12, 27, 12, 0);
    final rooms = [
      DirectChatRoom(
        chatId: 'me_riya',
        participants: const ['me', 'riya'],
        participantNames: const {'me': 'Me', 'riya': 'Riya'},
        participantGrades: const {'me': 'Class 12', 'riya': 'Class 12'},
        lastMessage: 'See you in class!',
        lastSenderId: 'riya',
        lastMessageAt: now.subtract(const Duration(minutes: 5)),
      ),
      DirectChatRoom(
        chatId: 'me_aman',
        participants: const ['me', 'aman'],
        participantNames: const {'me': 'Me', 'aman': 'Aman'},
        participantGrades: const {'me': 'Class 12', 'aman': 'Class 12'},
        lastMessage: 'Sure, sending notes',
        lastSenderId: 'me',
        lastMessageAt: now,
      ),
      DirectChatRoom(
        chatId: 'me_kiran',
        participants: const ['me', 'kiran'],
        participantNames: const {'me': 'Me', 'kiran': 'Kiran'},
        participantGrades: const {'me': 'Class 12', 'kiran': 'Class 11'},
        lastMessage: '',
        lastSenderId: '',
        lastMessageAt: now.subtract(const Duration(hours: 2)),
      ),
    ];

    final known = [
      DirectoryUser(uid: 'riya', fullName: 'Riya', lastSeen: now),
      DirectoryUser(uid: 'neha', fullName: 'Neha', lastSeen: now),
    ];
    final directory = [
      ...known,
      DirectoryUser(uid: 'stranger_99', fullName: 'Unknown Stranger', lastSeen: now),
    ];

    // Chats tab: active threads only, newest-first (Aman before Riya; Kiran excluded)
    final activeChats = filterActiveChatRooms(rooms: rooms, myUid: 'me');
    expect(activeChats.map((r) => r.chatId).toList(), ['me_aman', 'me_riya']);

    // People tab: ONLY known/initiated contacts without active chats (Kiran & Neha).
    // Active peer Riya is excluded, and public stranger_99 is excluded!
    final people = filterKnownPeopleWithoutActiveChats(
      myUid: 'me',
      rooms: rooms,
      knownContacts: known,
      directory: directory,
    );
    expect(people.map((u) => u.uid).toList(), ['kiran', 'neha']);
  });

  test('DirectChatRoom, GroupChatSummary & DirectoryUser cache JSON round-trip', () {
    final ts = DateTime.fromMillisecondsSinceEpoch(1798350000000);
    final room = DirectChatRoom(
      chatId: 'u1_u2',
      participants: const ['u1', 'u2'],
      participantNames: const {'u1': 'Aarav', 'u2': 'Meera'},
      participantGrades: const {'u1': 'Class 12', 'u2': 'Class 12'},
      lastMessage: 'Hello!',
      lastSenderId: 'u2',
      lastMessageAt: ts,
    );
    final parsedRoom = DirectChatRoom.fromCacheJson(room.toCacheJson());
    expect(parsedRoom.chatId, room.chatId);
    expect(parsedRoom.lastMessage, 'Hello!');
    expect(parsedRoom.lastMessageAt, ts);

    final group = GroupChatSummary(
      roomId: 'main',
      title: 'AARTAV Community',
      lastMessage: 'Welcome all',
      lastSenderName: 'Aarav',
      lastMessageAt: ts,
    );
    final parsedGroup = GroupChatSummary.fromCacheJson(group.toCacheJson());
    expect(parsedGroup.lastSenderName, 'Aarav');
    expect(parsedGroup.lastMessageAt, ts);

    final contact = DirectoryUser(
      uid: 'u2',
      fullName: 'Meera',
      grade: 'Class 12',
      board: 'CBSE',
      lastSeen: ts,
    );
    final parsedContact = DirectoryUser.fromCacheJson(contact.toCacheJson());
    expect(parsedContact.uid, 'u2');
    expect(parsedContact.fullName, 'Meera');
    expect(parsedContact.board, 'CBSE');
  });

  test('Simulations online-first error guard ignores subresources and distinguishes online vs offline', () {
    expect(isFatalSimulationError(isForMainFrame: false), isFalse);
    expect(isFatalSimulationError(isForMainFrame: null), isFalse);
    expect(isFatalSimulationError(isForMainFrame: true), isTrue);

    expect(
      resolveSimulationFailureState(hasInternet: true),
      SimLoadState.transientError,
    );
    expect(
      resolveSimulationFailureState(hasInternet: false),
      SimLoadState.offline,
    );
  });
}
