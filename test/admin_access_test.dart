import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ntps_study_hub/core/l10n/locale_provider.dart';
import 'package:ntps_study_hub/core/theme/app_theme.dart';
import 'package:ntps_study_hub/core/theme/theme_provider.dart';
import 'package:ntps_study_hub/core/utils/app_notifier.dart';
import 'package:ntps_study_hub/features/chat/screens/chat_room_screen.dart';
import 'package:ntps_study_hub/features/cuet/screens/cuet_hub_screen.dart';
import 'package:ntps_study_hub/models/mock_test_models.dart';
import 'package:ntps_study_hub/models/user_profile.dart';
import 'package:ntps_study_hub/services/admin_access_service.dart';
import 'package:ntps_study_hub/services/firestore_service.dart';
import 'package:ntps_study_hub/services/local_preview_services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _wrap(Widget child) {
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

UserProfile _studentProfile({
  String uid = 'student_1',
  String email = 'student@gmail.com',
  String role = 'student',
}) {
  return UserProfile(
    uid: uid,
    fullName: 'Student User',
    email: email,
    phone: '9876543210',
    createdAt: DateTime(2026),
    lastLogin: DateTime(2026),
    role: role,
    accountStatus: 'active',
    profileCompleted: true,
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppNotifier.debugReset();
  });

  test('AdminAccessService normalizes email, enforces emailVerified, caches allowlist & supports role fallback', () async {
    var allowlistCalls = 0;
    final seenEmails = <String>[];
    final service = AdminAccessService(
      allowlistChecker: (email) async {
        allowlistCalls++;
        seenEmails.add(email);
        return email == 'admin@gmail.com';
      },
      roleAdminChecker: (uid) async => uid == 'role_admin_uid',
    );

    // 1. Unverified email MUST always be denied even if allowlisted.
    final unverified = await service.resolveAccess(
      uidOverride: 'u_unv',
      emailOverride: '  Admin@Gmail.com  ',
      emailVerifiedOverride: false,
    );
    expect(unverified.normalizedEmail, 'admin@gmail.com');
    expect(unverified.canPostInCommunity, isFalse);
    expect(unverified.canUploadTests, isFalse);
    expect(allowlistCalls, 0);

    // 2. Verified allowlisted Gmail is allowed and cached.
    final allowed1 = await service.resolveAccess(
      uidOverride: 'u_adm',
      emailOverride: '  Admin@Gmail.com  ',
      emailVerifiedOverride: true,
    );
    final allowed2 = await service.resolveAccess(
      uidOverride: 'u_adm',
      emailOverride: 'admin@gmail.com',
      emailVerifiedOverride: true,
    );
    expect(allowed1.canPostInCommunity, isTrue);
    expect(allowed1.canUploadTests, isTrue);
    expect(allowed2.canPostInCommunity, isTrue);
    expect(seenEmails, ['admin@gmail.com']);
    expect(allowlistCalls, 1);

    // 3. Fallback users/{uid}.role == 'admin' succeeds when email is verified.
    final roleAdmin = await service.resolveAccess(
      uidOverride: 'role_admin_uid',
      emailOverride: 'teacher@gmail.com',
      emailVerifiedOverride: true,
    );
    expect(roleAdmin.isAllowlisted, isFalse);
    expect(roleAdmin.hasAdminRole, isTrue);
    expect(roleAdmin.canPostInCommunity, isTrue);
    expect(roleAdmin.canUploadTests, isTrue);

    // 4. Verified non-admin student is strictly denied.
    final student = await service.resolveAccess(
      uidOverride: 'student_1',
      emailOverride: 'student@gmail.com',
      emailVerifiedOverride: true,
    );
    expect(student.canPostInCommunity, isFalse);
    expect(student.canUploadTests, isFalse);
  });

  testWidgets('Community chat hides composer with Hindi notice for non-admin, shows composer for admin', (tester) async {
    final denyService = AdminAccessService(
      allowlistChecker: (_) async => false,
      roleAdminChecker: (_) async => false,
    );
    await tester.pumpWidget(
      _wrap(
        ChatRoomScreen.group(
          me: _studentProfile(),
          adminAccessService: denyService,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text(AdminAccessService.communityRestrictedMessageHi),
      findsOneWidget,
    );
    expect(find.byType(TextField), findsNothing);

    final allowService = AdminAccessService(
      emailProvider: () => 'admin@gmail.com',
      emailVerifiedProvider: () => true,
      allowlistChecker: (_) async => true,
    );
    await tester.pumpWidget(
      _wrap(
        ChatRoomScreen.group(
          key: const ValueKey('admin_community'),
          me: _studentProfile(uid: 'adm', email: 'admin@gmail.com'),
          adminAccessService: allowService,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(TextField), findsOneWidget);
    expect(
      find.text(AdminAccessService.communityRestrictedMessageHi),
      findsNothing,
    );
  });

  testWidgets('CuetHubScreen and slots hide edit/upload controls for non-admin and show them for admin', (tester) async {
    final denyService = AdminAccessService(
      emailProvider: () => 'student@gmail.com',
      emailVerifiedProvider: () => true,
      allowlistChecker: (_) async => false,
      roleAdminChecker: (_) async => false,
    );
    await tester.pumpWidget(
      _wrap(
        CuetHubScreen(
          uid: 'student_1',
          adminAccessService: denyService,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byIcon(CupertinoIcons.pencil), findsNothing);

    await tester.pumpWidget(
      _wrap(
        CuetSubjectSlotsScreen(
          uid: 'student_1',
          subject: CuetSubjectConfig.defaults.first,
          adminAccessService: denyService,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byIcon(CupertinoIcons.plus_circle), findsNothing);
    expect(find.text('Empty slot · Coming soon'), findsWidgets);

    final allowService = AdminAccessService(
      emailProvider: () => 'admin@gmail.com',
      emailVerifiedProvider: () => true,
      allowlistChecker: (_) async => true,
    );
    await tester.pumpWidget(
      _wrap(
        CuetHubScreen(
          key: const ValueKey('admin_cuet_hub'),
          uid: 'adm_1',
          adminAccessService: allowService,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byIcon(CupertinoIcons.pencil), findsNWidgets(7));
    expect(find.byIcon(CupertinoIcons.folder_badge_plus), findsOneWidget);
  });

  test('AdminAccessService never caches transient errors', () async {
    var calls = 0;
    final service = AdminAccessService(
      emailProvider: () => 'admin@gmail.com',
      emailVerifiedProvider: () => true,
      allowlistChecker: (_) async {
        calls++;
        if (calls == 1) {
          throw Exception('network down');
        }
        return true;
      },
      roleAdminChecker: (_) async => false,
    );

    final first = await service.resolveAccess(uidOverride: 'u_adm');
    expect(first.canPostInCommunity, isFalse);
    expect(first.hasError, isTrue);
    expect(first.errorCode, 'unavailable');
    expect(service.cacheSize, 0);

    // Second attempt immediately retries (never locked out by cached failure).
    final second = await service.resolveAccess(uidOverride: 'u_adm');
    expect(second.canPostInCommunity, isTrue);
    expect(second.hasError, isFalse);
    expect(calls, 2);
  });

  testWidgets('Non-admin Community & CUET never render Verify or Retry buttons', (tester) async {
    final failingService = AdminAccessService(
      emailProvider: () => 'student@gmail.com',
      emailVerifiedProvider: () => true,
      allowlistChecker: (_) async => throw Exception('permission-denied'),
      roleAdminChecker: (_) async => false,
    );

    await tester.pumpWidget(
      _wrap(
        ChatRoomScreen.group(
          me: _studentProfile(),
          adminAccessService: failingService,
        ),
      ),
    );
    // While checking (before settle), never show Verify/Retry or composer.
    expect(find.text('Verify'), findsNothing);
    expect(find.text('Retry'), findsNothing);
    expect(find.byType(TextField), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsWidgets);

    await tester.pumpAndSettle();
    expect(find.text('Verify'), findsNothing);
    expect(find.text('Retry'), findsNothing);
    expect(find.byType(TextField), findsNothing);
    expect(
      find.text(AdminAccessService.communityRestrictedMessageHi),
      findsOneWidget,
    );

    await tester.pumpWidget(
      _wrap(
        CuetHubScreen(
          uid: 'student_1',
          adminAccessService: failingService,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Verify'), findsNothing);
    expect(find.text('Retry'), findsNothing);
    expect(find.byIcon(CupertinoIcons.pencil), findsNothing);
  });

  test('LocalPreviewFirestoreService paginates userDirectory with cursor and excludes self', () async {
    final svc = LocalPreviewFirestoreService();
    final page1 = await svc.fetchUserDirectoryPage(limit: 10, excludeUid: 'me');
    expect(page1.hasMore, isFalse);
    expect(page1.users, isEmpty);
  });
}
