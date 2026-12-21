import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ntps_study_hub/app.dart';
import 'package:ntps_study_hub/core/theme/app_theme.dart';
import 'package:ntps_study_hub/core/theme/theme_provider.dart';
import 'package:ntps_study_hub/core/widgets/ios_bottom_nav.dart';
import 'package:ntps_study_hub/features/home/widgets/learning_sections.dart';
import 'package:ntps_study_hub/features/home/widgets/welcome_banner.dart';
import 'package:ntps_study_hub/models/user_profile.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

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
    expect(find.text('Tests'), findsOneWidget);
    expect(find.text('Study'), findsOneWidget);
    expect(find.text('AI Chat'), findsOneWidget);
    expect(find.text('Profile'), findsOneWidget);

    await tester.tap(find.text('Study'));
    await tester.pumpAndSettle();
    expect(selected, 2);

    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    expect(selected, 4);
  });

  testWidgets('WelcomeBanner and SubjectsGrid render in dark mode',
      (tester) async {
    final profile = UserProfile(
      uid: 'u1',
      fullName: 'Aarav Sharma',
      email: 'aarav@ntps.edu',
      createdAt: DateTime(2026, 1, 1),
      lastLogin: DateTime(2026, 12, 21),
      grade: 'Class 12',
      board: 'CBSE',
      profileCompleted: true,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                WelcomeBanner(
                  profile: profile,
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
