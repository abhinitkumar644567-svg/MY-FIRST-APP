import 'package:flutter_test/flutter_test.dart';
import 'package:ntps_study_hub/models/mock_test_models.dart';
import 'package:ntps_study_hub/services/admin_access_service.dart';

void main() {
  test('AdminRoleProvider starts clean and resets flags with notification', () {
    final provider = AdminRoleProvider(autoBind: false);
    addTearDown(provider.dispose);

    var notifications = 0;
    provider.addListener(() => notifications++);

    expect(provider.isAdmin, isFalse);
    expect(provider.canPostInCommunity, isFalse);
    expect(provider.canUploadTests, isFalse);
    expect(provider.activeUid, isEmpty);
    expect(provider.normalizedEmail, isEmpty);

    provider.reset();
    expect(provider.isAdmin, isFalse);
    expect(provider.isChecking, isFalse);
    expect(provider.matchedDocPath, isNull);
    expect(notifications, equals(1));
  });

  test('AdminAccessService.normalizeEmail trims and lowercases input', () {
    expect(
      AdminAccessService.normalizeEmail('  AbhinitKumar0129@Gmail.COM  '),
      equals('abhinitkumar0129@gmail.com'),
    );
    expect(AdminAccessService.normalizeEmail(null), isEmpty);
    expect(AdminAccessService.normalizeEmail('   '), isEmpty);
  });

  test('CuetTestSlot marks subcollection-backed tests as ready', () {
    const emptySlot = CuetTestSlot(
      subjectId: 'physics',
      slotNumber: 1,
      label: 'Test 1',
    );
    expect(emptySlot.hasTest, isFalse);

    const subcollectionSlot = CuetTestSlot(
      subjectId: 'physics',
      slotNumber: 2,
      label: 'Test 2',
      testId: 'physics_test_2',
      remoteTitle: 'Electrostatics Drill',
      remoteQuestionCount: 25,
      hasSubcollectionQuestions: true,
    );
    expect(subcollectionSlot.hasTest, isTrue);
    expect(subcollectionSlot.displayTitle, equals('Electrostatics Drill'));
    expect(subcollectionSlot.questionCount, equals(25));
    expect(subcollectionSlot.testId, equals('physics_test_2'));
  });

  test('MockTestParser handles answerIndex, options, and duration safely', () {
    final parsed = MockTestParser.parseDecoded(
      {
        'id': 'cuet_phy_1',
        'title': 'Physics Mock 1',
        'subject': 'physics',
        'durationMinutes': 60,
        'questions': [
          {
            'prompt': 'SI unit of electric flux?',
            'options': ['N·m²/C', 'N/C', 'J/C', 'V/m'],
            'answerIndex': 0,
          },
        ],
      },
      fallbackSubjectId: 'physics',
      slotNumber: 1,
      source: 'firebase',
    );

    expect(parsed.id, equals('cuet_phy_1'));
    expect(parsed.subjectId, equals('physics'));
    expect(parsed.questions, hasLength(1));
    expect(parsed.questions.first.correctIndex, equals(0));
    expect(parsed.durationSeconds, equals(MockTestDefinition.fixedDurationSeconds));
  });
}
