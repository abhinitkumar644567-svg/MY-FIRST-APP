import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ntps_study_hub/core/l10n/locale_provider.dart';
import 'package:ntps_study_hub/core/theme/app_theme.dart';
import 'package:ntps_study_hub/core/theme/theme_provider.dart';
import 'package:ntps_study_hub/features/auth/services/auth_controller.dart';
import 'package:ntps_study_hub/features/profile/screens/profile_screen.dart';
import 'package:ntps_study_hub/features/study/screens/study_screen.dart';
import 'package:ntps_study_hub/models/mock_test_models.dart';
import 'package:ntps_study_hub/models/study_track.dart';
import 'package:ntps_study_hub/models/user_profile.dart';
import 'package:ntps_study_hub/services/auth_service.dart';
import 'package:ntps_study_hub/services/cuet_json_file_helper.dart';
import 'package:ntps_study_hub/services/local_preview_services.dart';
import 'package:ntps_study_hub/services/firestore_service.dart';
import 'package:provider/provider.dart';

class _ReactiveTrackFirestore extends LocalPreviewFirestoreService {
  _ReactiveTrackFirestore(this.currentProfile);

  UserProfile currentProfile;
  final StreamController<UserProfile?> controller =
      StreamController<UserProfile?>.broadcast();

  @override
  Stream<UserProfile?> streamUserProfile(String uid) async* {
    yield currentProfile;
    yield* controller.stream;
  }

  @override
  Future<void> updateUserTrack({
    required String uid,
    required String trackKey,
    required String selectedClass,
  }) async {
    currentProfile = currentProfile.copyWith(
      track: trackKey,
      trackKey: trackKey,
      selectedClass: selectedClass,
      grade: selectedClass,
    );
    controller.add(currentProfile);
  }

  void pushTrack(StudyTrack track) {
    currentProfile = currentProfile.copyWith(
      track: track.key,
      trackKey: track.key,
      selectedClass: track.selectedClassValue,
      grade: track.selectedClassValue,
    );
    controller.add(currentProfile);
  }
}

UserProfile _makeProfile(StudyTrack track) => UserProfile(
      uid: 'u_track_1',
      fullName: 'Ananya Verma',
      email: 'ananya@example.com',
      phone: '+919876543210',
      grade: track.selectedClassValue,
      track: track.key,
      selectedClass: track.selectedClassValue,
      trackKey: track.key,
      board: 'CBSE',
      profileCompleted: true,
      createdAt: DateTime(2026, 1, 1),
      lastLogin: DateTime(2026, 12, 30),
    );

void main() {
  test('StudyTrack normalizes all 6 tracks and preserves legacy doc matching', () {
    expect(StudyTrack.normalize('CLASS_9'), StudyTrack.class9);
    expect(StudyTrack.normalize('Class 10'), StudyTrack.class10);
    expect(StudyTrack.normalize('11th'), StudyTrack.class11);
    expect(StudyTrack.normalize('CLASS_12'), StudyTrack.class12);
    expect(StudyTrack.normalize('CUET_UG'), StudyTrack.cuet);
    expect(StudyTrack.normalize('JEE / NEET Prep'), StudyTrack.competitive);

    // Backward-compatible legacy Class 12 doc (no `track` field, only `exam`)
    final legacyClass12Doc = {'exam': 'CLASS_12', 'isPublished': true};
    expect(StudyTrack.class12.matchesDoc(legacyClass12Doc), isTrue);
    expect(StudyTrack.cuet.matchesDoc(legacyClass12Doc), isFalse);
    expect(StudyTrack.class9.matchesDoc(legacyClass12Doc), isFalse);

    // Explicit `track` takes precedence
    final competitiveDoc = {'track': 'COMPETITIVE', 'exam': 'CLASS_12'};
    expect(StudyTrack.competitive.matchesDoc(competitiveDoc), isTrue);
    expect(StudyTrack.class12.matchesDoc(competitiveDoc), isFalse);

    // TestExamType.matchesDoc preserves empty CUET legacy docs
    expect(TestExamType.cuetUg.matchesDoc({'title': 'Legacy Set'}), isTrue);
    expect(TestExamType.class9.matchesDoc({'track': 'CLASS_9'}), isTrue);
    expect(TestExamType.competitive.trackKey, 'COMPETITIVE');
  });

  test('UserProfile cache JSON round-trips track, selectedClass, and trackKey', () {
    final original = _makeProfile(StudyTrack.cuet);
    final restored = UserProfile.fromCacheJson(original.toCacheJson());
    expect(restored.track, 'CUET');
    expect(restored.trackKey, 'CUET');
    expect(restored.selectedClass, 'CUET');
    expect(restored.studyTrack, StudyTrack.cuet);
    expect(restored.normalizedTrackKey, 'CUET');

    // Legacy cached profile without track keys falls back to grade
    final legacy = UserProfile.fromCacheJson({
      'uid': 'legacy_1',
      'fullName': 'Rohan',
      'email': 'rohan@example.com',
      'grade': 'Class 10',
      'createdAt': '2026-01-01T00:00:00.000Z',
      'lastLogin': '2026-01-02T00:00:00.000Z',
    });
    expect(legacy.studyTrack, StudyTrack.class10);
    expect(legacy.normalizedTrackKey, 'CLASS_10');
  });

  test('CuetJsonFileHelper detects all 6 tracks and new track subjects', () {
    final c9 = CuetJsonFileHelper.detectTargetFromPathAndJson(
      fileName: 'algebra_set1.json',
      folderName: 'Class_9_Science',
    );
    expect(c9.exam, TestExamType.class9);
    expect(c9.subjectId, 'science');

    final c10 = CuetJsonFileHelper.detectTargetFromPathAndJson(
      fileName: 'history.json',
      folderName: 'Class 10 Social Science',
    );
    expect(c10.exam, TestExamType.class10);
    expect(c10.subjectId, 'social_science');

    final comp = CuetJsonFileHelper.detectTargetFromPathAndJson(
      fileName: 'jee_mains_mock.json',
      rawJson: '{"track":"COMPETITIVE","subject":"general_awareness","questions":[]}',
    );
    expect(comp.exam, TestExamType.competitive);
    expect(comp.subjectId, 'general_awareness');
  });

  testWidgets('StudyScreen reactively switches hub from Class 9 -> CUET -> Competitive -> Class 12',
      (tester) async {
    final fakeDb = _ReactiveTrackFirestore(_makeProfile(StudyTrack.class9));
    final locale = LocaleProvider(initialCode: 'en');
    final theme = ThemeProvider();
    addTearDown(() async {
      await fakeDb.controller.close();
      locale.dispose();
      theme.dispose();
    });

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<FirestoreService>.value(value: fakeDb),
          ChangeNotifierProvider<LocaleProvider>.value(value: locale),
          ChangeNotifierProvider<ThemeProvider>.value(value: theme),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(body: StudyScreen(profile: fakeDb.currentProfile)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 1. Class 9 hub
    expect(find.byKey(const ValueKey('study_track_hub_CLASS_9')), findsOneWidget);
    expect(find.byKey(const ValueKey('study_cuet_test_card')), findsNothing);

    // 2. Live switch to CUET (with GAT)
    fakeDb.pushTrack(StudyTrack.cuet);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('study_cuet_test_card')), findsOneWidget);
    expect(find.textContaining('GAT'), findsWidgets);

    // 3. Live switch to Competitive Exams
    fakeDb.pushTrack(StudyTrack.competitive);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('study_competitive_hub_card')),
      findsOneWidget,
    );

    // 4. Live switch to Class 12
    fakeDb.pushTrack(StudyTrack.class12);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('study_class12_test_card')), findsOneWidget);
  });

  testWidgets('ProfileScreen shows Change Class / Track shortcut and keeps Leaderboard',
      (tester) async {
    final profile = _makeProfile(StudyTrack.class11);
    final fakeDb = _ReactiveTrackFirestore(profile);
    final fakeAuth = LocalPreviewAuthService();
    final locale = LocaleProvider(initialCode: 'en');
    final theme = ThemeProvider();
    addTearDown(() async {
      await fakeDb.controller.close();
      locale.dispose();
      theme.dispose();
    });

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<AuthService>.value(value: fakeAuth),
          Provider<FirestoreService>.value(value: fakeDb),
          ChangeNotifierProvider<LocaleProvider>.value(value: locale),
          ChangeNotifierProvider<ThemeProvider>.value(value: theme),
          ChangeNotifierProvider<AuthController>(
            create: (_) => AuthController(
              authService: fakeAuth,
              firestoreService: fakeDb,
            ),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(body: ProfileScreen(profile: profile)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('profile_change_track_card')), findsOneWidget);
    expect(find.text('Change Class / Track'), findsOneWidget);
    expect(find.text('11th'), findsOneWidget);
    expect(find.text('Leaderboard'), findsOneWidget);
  });
}
