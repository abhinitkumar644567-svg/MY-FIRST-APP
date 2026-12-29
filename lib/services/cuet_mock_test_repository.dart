import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/constants/app_constants.dart';
import '../models/mock_test_models.dart';
import 'admin_access_service.dart';

/// Repository for `Study -> CUET टेस्ट` & Global Published Mock Tests:
/// - Publishes admin-uploaded tests globally to Firestore (`cuetSubjects/{id}/tests/{testId}`
///   AND mirrors to top-level `tests/{testId}`) with `isPublished: true`,
///   `visibility: "public"`, `createdAt`, `updatedAt`, `createdByUid`,
///   `createdByEmail`, `subject`, `examType`, `chapter`, and `order`.
/// - Streams updates in real time to ALL devices via `.snapshots(includeMetadataChanges: true)`.
/// - Supports both single-doc `questions` arrays AND `questions` subcollections.
/// - Uses `SharedPreferences` strictly as offline cache — never as admin-only silo.
class CuetMockTestRepository {
  CuetMockTestRepository({
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
    http.Client? httpClient,
  })  : _firestoreOverride = firestore,
        _authOverride = auth,
        _httpClient = httpClient;

  final FirebaseFirestore? _firestoreOverride;
  final FirebaseAuth? _authOverride;
  final http.Client? _httpClient;

  static const String cuetConfigCollection = 'cuetConfig';
  static const String cuetConfigDocId = 'default';
  static const String cuetSubjectsCollection = 'cuetSubjects';
  static const String testsSubcollection = 'tests';
  static const String questionsSubcollection = 'questions';

  String _subjectsKey(String uid) => 'aartav_cuet_subjects_$uid';
  String _testsKey(String uid, String subjectId) =>
      'aartav_cuet_tests_${uid}_$subjectId';
  String _resultsKey(String uid) => 'aartav_cuet_results_$uid';

  FirebaseFirestore? get _firestore {
    if (AppConstants.deferAuth) return null;
    try {
      return _firestoreOverride ?? FirebaseFirestore.instance;
    } catch (_) {
      return null;
    }
  }

  FirebaseAuth? get _auth {
    if (AppConstants.deferAuth) return null;
    try {
      return _authOverride ?? FirebaseAuth.instance;
    } catch (_) {
      return null;
    }
  }

  Future<SharedPreferences> _prefs() => SharedPreferences.getInstance();

  // ---------------------------------------------------------------------------
  // 6 Editable Subject Configs (Real-Time Stream + Global Firestore Sync)
  // ---------------------------------------------------------------------------

  Stream<List<CuetSubjectConfig>> streamSubjects(String uid) async* {
    final cached = await _loadCachedSubjects(uid);
    yield cached;

    final db = _firestore;
    if (db == null) return;

    yield* db
        .collection(cuetConfigCollection)
        .doc(cuetConfigDocId)
        .snapshots(includeMetadataChanges: true)
        .asyncMap((snap) async {
      if (!snap.exists) return cached;
      final data = snap.data() ?? const <String, dynamic>{};
      final rawList = data['subjects'];
      if (rawList is List && rawList.isNotEmpty) {
        final remote = rawList
            .whereType<Map>()
            .toList()
            .asMap()
            .entries
            .map(
              (e) => CuetSubjectConfig.fromJson(
                Map<String, dynamic>.from(e.value),
                fallbackOrder: e.key,
              ),
            )
            .toList()
          ..sort((a, b) => a.order.compareTo(b.order));
        final trimmed = remote.take(6).toList();
        final prefs = await _prefs();
        await prefs.setString(
          _subjectsKey(uid),
          jsonEncode(trimmed.map((s) => s.toJson()).toList()),
        );
        return trimmed;
      }
      return cached;
    });
  }

  Future<List<CuetSubjectConfig>> _loadCachedSubjects(String uid) async {
    final prefs = await _prefs();
    final localRaw = prefs.getString(_subjectsKey(uid));
    List<CuetSubjectConfig> base = List<CuetSubjectConfig>.from(
      CuetSubjectConfig.defaults,
    );
    if (localRaw != null && localRaw.isNotEmpty) {
      try {
        final decoded = jsonDecode(localRaw);
        if (decoded is List && decoded.isNotEmpty) {
          final parsed = decoded
              .whereType<Map>()
              .toList()
              .asMap()
              .entries
              .map(
                (e) => CuetSubjectConfig.fromJson(
                  Map<String, dynamic>.from(e.value),
                  fallbackOrder: e.key,
                ),
              )
              .toList();
          if (parsed.isNotEmpty) {
            base = parsed.take(6).toList();
          }
        }
      } catch (_) {}
    }
    base.sort((a, b) => a.order.compareTo(b.order));
    return base.take(6).toList();
  }

  Future<List<CuetSubjectConfig>> loadSubjects(String uid) async {
    final base = await _loadCachedSubjects(uid);
    final db = _firestore;
    if (db == null) return base;

    try {
      final configSnap = await db
          .collection(cuetConfigCollection)
          .doc(cuetConfigDocId)
          .get()
          .timeout(const Duration(seconds: 4));
      if (configSnap.exists) {
        final data = configSnap.data() ?? const <String, dynamic>{};
        final rawList = data['subjects'];
        if (rawList is List && rawList.isNotEmpty) {
          final remote = rawList
              .whereType<Map>()
              .toList()
              .asMap()
              .entries
              .map(
                (e) => CuetSubjectConfig.fromJson(
                  Map<String, dynamic>.from(e.value),
                  fallbackOrder: e.key,
                ),
              )
              .toList()
            ..sort((a, b) => a.order.compareTo(b.order));
          final trimmed = remote.take(6).toList();
          final prefs = await _prefs();
          await prefs.setString(
            _subjectsKey(uid),
            jsonEncode(trimmed.map((s) => s.toJson()).toList()),
          );
          return trimmed;
        }
      }
    } catch (_) {}
    return base;
  }

  Future<List<CuetSubjectConfig>> updateSubject({
    required String uid,
    required List<CuetSubjectConfig> current,
    required CuetSubjectConfig updated,
  }) async {
    final next = current.map((s) => s.id == updated.id ? updated : s).toList()
      ..sort((a, b) => a.order.compareTo(b.order));

    final prefs = await _prefs();
    await prefs.setString(
      _subjectsKey(uid),
      jsonEncode(next.map((s) => s.toJson()).toList()),
    );

    // Sync globally to Firestore so every student sees the edited subject name/slots.
    final db = _firestore;
    if (db != null) {
      final batch = db.batch();
      batch.set(
        db.collection(cuetConfigCollection).doc(cuetConfigDocId),
        {
          'title': 'CUET टेस्ट',
          'subjects': next.map((s) => s.toJson()).toList(),
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
      batch.set(
        db.collection(cuetSubjectsCollection).doc(updated.id),
        {
          ...updated.toJson(),
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
      await batch.commit();
    }
    return next;
  }

  // ---------------------------------------------------------------------------
  // 10..15 Editable Test Slots (Real-Time Stream + Global Firestore Publish)
  // ---------------------------------------------------------------------------

  Stream<List<CuetTestSlot>> streamSlots({
    required String uid,
    required CuetSubjectConfig subject,
    bool includeDrafts = false,
  }) async* {
    // Seed immediately from local cache so UI is never blank offline.
    final cachedSlots = await loadSlots(
      uid: uid,
      subject: subject,
      skipRemote: true,
      includeDrafts: includeDrafts,
    );
    yield cachedSlots;

    final db = _firestore;
    if (db == null) return;

    final slotCount = subject.clampedSlotCount;
    final baseQuery = db
        .collection(cuetSubjectsCollection)
        .doc(subject.id)
        .collection(testsSubcollection);
    final query = includeDrafts
        ? baseQuery
        : baseQuery.where('isPublished', isEqualTo: true);
    yield* query
        .snapshots(includeMetadataChanges: true)
        .asyncMap((snap) async {
      final results = await loadResults(uid);
      final bestByTestId = _bestResultsMap(results);
      final slotMap = <int, _SlotPayload>{};
      final remoteDefs = <MockTestDefinition>[];

      for (final doc in snap.docs) {
        final data = doc.data();
        if ((data['isActive'] as bool?) == false) continue;
        if (data['isPublished'] == false) continue;

        final rawSlot = (data['order'] as num?)?.toInt() ??
            (data['slotNumber'] as num?)?.toInt();
        final slotNum = rawSlot ?? (slotMap.length + 1);
        if (slotNum < 1 || slotNum > slotCount) continue;

        MockTestDefinition? embedded;
        if (data['questions'] is List && (data['questions'] as List).isNotEmpty) {
          try {
            embedded = MockTestParser.parseDecoded(
              {...data, 'id': doc.id},
              fallbackSubjectId: subject.id,
              fallbackTitle: (data['title'] as String?) ?? 'Test $slotNum',
              fallbackId: doc.id,
              slotNumber: slotNum,
              source: 'firebase',
            );
            remoteDefs.add(embedded);
          } catch (_) {}
        }

        slotMap[slotNum] = _SlotPayload(
          testId: doc.id,
          mockTest: embedded,
          jsonUrl: (data['jsonUrl'] as String?)?.trim(),
          remoteTitle: (data['title'] as String?)?.trim(),
          remoteQuestionCount:
              (data['questionCount'] as num?)?.toInt() ??
                  embedded?.questions.length ??
                  0,
          hasSubcollectionQuestions:
              embedded == null && ((data['questionCount'] as num?)?.toInt() ?? 0) > 0,
        );
      }

      if (kDebugMode) {
        debugPrint(
          '[CUET_SYNC] subject=${subject.id} activeDocs=${slotMap.length} '
          'fromCache=${snap.metadata.isFromCache}',
        );
      }

      // Cache latest remote snapshot locally for offline access (global source of truth).
      if (!snap.metadata.isFromCache) {
        final prefs = await _prefs();
        await prefs.setString(
          _testsKey(uid, subject.id),
          jsonEncode(remoteDefs.map((t) => t.toJson()).toList()),
        );
      }

      return _buildSlotList(
        subjectId: subject.id,
        slotCount: slotCount,
        slotMap: slotMap,
        bestByTestId: bestByTestId,
      );
    });
  }

  Future<List<CuetTestSlot>> loadSlots({
    required String uid,
    required CuetSubjectConfig subject,
    bool skipRemote = false,
    bool includeDrafts = false,
  }) async {
    final slotCount = subject.clampedSlotCount;
    final localTests = await _loadLocalTests(uid, subject.id);
    final results = await loadResults(uid);
    final bestByTestId = _bestResultsMap(results);
    final slotMap = <int, _SlotPayload>{};

    // Start from local cache for offline resilience.
    for (final test in localTests) {
      final slotNum = test.slotNumber;
      if (slotNum != null && slotNum >= 1 && slotNum <= slotCount) {
        slotMap[slotNum] = _SlotPayload(testId: test.id, mockTest: test);
      }
    }

    final db = skipRemote ? null : _firestore;
    if (db != null) {
      try {
        final baseQuery = db
            .collection(cuetSubjectsCollection)
            .doc(subject.id)
            .collection(testsSubcollection);
        final query = includeDrafts
            ? baseQuery
            : baseQuery.where('isPublished', isEqualTo: true);
        final snap = await query.get().timeout(const Duration(seconds: 5));
        final remoteMap = <int, _SlotPayload>{};
        final remoteDefs = <MockTestDefinition>[];
        for (final doc in snap.docs) {
          final data = doc.data();
          if ((data['isActive'] as bool?) == false) continue;
          if (data['isPublished'] == false) continue;

          final slotNum = (data['order'] as num?)?.toInt() ??
              (data['slotNumber'] as num?)?.toInt() ??
              (remoteMap.length + 1);
          if (slotNum < 1 || slotNum > slotCount) continue;

          MockTestDefinition? embedded;
          if (data['questions'] is List && (data['questions'] as List).isNotEmpty) {
            try {
              embedded = MockTestParser.parseDecoded(
                {...data, 'id': doc.id},
                fallbackSubjectId: subject.id,
                fallbackTitle: (data['title'] as String?) ?? 'Test $slotNum',
                fallbackId: doc.id,
                slotNumber: slotNum,
                source: 'firebase',
              );
              remoteDefs.add(embedded);
            } catch (_) {}
          }

          remoteMap[slotNum] = _SlotPayload(
            testId: doc.id,
            mockTest: embedded,
            jsonUrl: (data['jsonUrl'] as String?)?.trim(),
            remoteTitle: (data['title'] as String?)?.trim(),
            remoteQuestionCount:
                (data['questionCount'] as num?)?.toInt() ??
                    embedded?.questions.length ??
                    0,
            hasSubcollectionQuestions:
                embedded == null && ((data['questionCount'] as num?)?.toInt() ?? 0) > 0,
          );
        }
        slotMap
          ..clear()
          ..addAll(remoteMap);
        final prefs = await _prefs();
        await prefs.setString(
          _testsKey(uid, subject.id),
          jsonEncode(remoteDefs.map((t) => t.toJson()).toList()),
        );
      } catch (_) {}
    }

    return _buildSlotList(
      subjectId: subject.id,
      slotCount: slotCount,
      slotMap: slotMap,
      bestByTestId: bestByTestId,
    );
  }

  /// Loads `questions` subcollection when a Firestore test doc stores questions
  /// as a subcollection instead of an inline array.
  Future<MockTestDefinition?> loadSubcollectionTest({
    required String subjectId,
    required String testId,
    required int slotNumber,
    required String title,
  }) async {
    final db = _firestore;
    if (db == null || testId.isEmpty) return null;
    final qSnap = await db
        .collection(cuetSubjectsCollection)
        .doc(subjectId)
        .collection(testsSubcollection)
        .doc(testId)
        .collection(questionsSubcollection)
        .get()
        .timeout(const Duration(seconds: 6));
    if (qSnap.docs.isEmpty) return null;

    final rawList = qSnap.docs.asMap().entries.map((entry) {
      final data = entry.value.data();
      return <String, dynamic>{
        'id': entry.value.id,
        ...data,
        'order': (data['order'] as num?)?.toInt() ?? entry.key,
      };
    }).toList()
      ..sort(
        (a, b) => ((a['order'] as num?)?.toInt() ?? 0)
            .compareTo((b['order'] as num?)?.toInt() ?? 0),
      );

    return MockTestParser.parseDecoded(
      {
        'id': testId,
        'title': title,
        'subjectId': subjectId,
        'slotNumber': slotNumber,
        'questions': rawList,
      },
      fallbackSubjectId: subjectId,
      fallbackTitle: title,
      fallbackId: testId,
      slotNumber: slotNumber,
      source: 'firebase',
    );
  }

  Future<MockTestDefinition> saveImportedTest({
    required String uid,
    required String subjectId,
    required int slotNumber,
    required String rawJson,
    String? titleOverride,
    String? creatorEmail,
  }) async {
    final parsed = MockTestParser.parseJsonString(
      rawJson,
      fallbackSubjectId: subjectId,
      fallbackTitle: titleOverride?.trim().isNotEmpty == true
          ? titleOverride!.trim()
          : 'Test $slotNumber',
      fallbackId: '${subjectId}_test_$slotNumber',
      slotNumber: slotNumber,
      source: 'firebase',
    );
    final updated = parsed.copyWith(
      slotNumber: slotNumber,
      title: titleOverride?.trim().isNotEmpty == true
          ? titleOverride!.trim()
          : parsed.title,
    );
    await saveTestToSlot(
      uid: uid,
      test: updated,
      creatorEmail: creatorEmail,
    );
    return updated;
  }

  /// Publishes a test globally to Firestore (`cuetSubjects/{subjectId}/tests/{testId}`
  /// AND mirrors to top-level `tests/{testId}`) with all shared student-feed fields,
  /// then updates the local offline cache.
  Future<void> saveTestToSlot({
    required String uid,
    required MockTestDefinition test,
    String? creatorEmail,
  }) async {
    final db = _firestore;
    final slotNum = (test.slotNumber ?? 1).clamp(1, 50);
    final normalizedEmail = AdminAccessService.normalizeEmail(
      creatorEmail ?? _auth?.currentUser?.email,
    );
    final testId = test.id.trim().isNotEmpty
        ? test.id.trim()
        : '${test.subjectId}_test_$slotNum';
    final publishedTest = test.copyWith(
      id: testId,
      slotNumber: slotNum,
      source: db != null ? 'firebase' : test.source,
    );

    if (db != null) {
      final sharedFields = <String, dynamic>{
        'id': testId,
        'title': publishedTest.title,
        'subject': publishedTest.subjectId,
        'subjectId': publishedTest.subjectId,
        'examType': 'cuet',
        'chapter': publishedTest.description.isNotEmpty
            ? publishedTest.description
            : 'Test $slotNum',
        'description': publishedTest.description,
        'order': slotNum,
        'slotNumber': slotNum,
        'durationMinutes': MockTestDefinition.fixedDurationMinutes,
        'durationSeconds': MockTestDefinition.fixedDurationSeconds,
        'totalMarks': publishedTest.totalMarks,
        'questionCount': publishedTest.questions.length,
        'questions': publishedTest.questions.map((q) => q.toJson()).toList(),
        'isPublished': true,
        'isActive': true,
        'visibility': 'public',
        'createdByUid': uid,
        'createdByEmail': normalizedEmail,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      };

      final batch = db.batch();
      final cuetRef = db
          .collection(cuetSubjectsCollection)
          .doc(publishedTest.subjectId)
          .collection(testsSubcollection)
          .doc(testId);
      batch.set(cuetRef, sharedFields, SetOptions(merge: true));

      final globalRef =
          db.collection(AppConstants.testsCollection).doc(testId);
      batch.set(
        globalRef,
        {
          ...sharedFields,
          'scheduledAt': FieldValue.serverTimestamp(),
          'difficulty': 'CUET',
        },
        SetOptions(merge: true),
      );
      await batch.commit();

      if (kDebugMode) {
        debugPrint(
          '[CUET_PUBLISH] published id=$testId subject=${publishedTest.subjectId} '
          'slot=$slotNum qs=${publishedTest.questions.length} by=$normalizedEmail',
        );
      }
    }

    // Update local offline cache.
    final existing = await _loadLocalTests(uid, publishedTest.subjectId);
    final filtered = existing
        .where((t) => t.slotNumber != publishedTest.slotNumber && t.id != testId)
        .toList()
      ..add(publishedTest)
      ..sort(
        (a, b) => (a.slotNumber ?? 999).compareTo(b.slotNumber ?? 999),
      );
    final prefs = await _prefs();
    await prefs.setString(
      _testsKey(uid, publishedTest.subjectId),
      jsonEncode(filtered.map((t) => t.toJson()).toList()),
    );
  }

  Future<MockTestDefinition?> removeTestFromSlot({
    required String uid,
    required String subjectId,
    required int slotNumber,
    String? testId,
  }) async {
    final existing = await _loadLocalTests(uid, subjectId);
    MockTestDefinition? removed;
    final kept = <MockTestDefinition>[];
    for (final t in existing) {
      if ((t.slotNumber == slotNumber || (testId != null && t.id == testId)) &&
          removed == null) {
        removed = t;
      } else {
        kept.add(t);
      }
    }

    final resolvedId = testId?.trim().isNotEmpty == true
        ? testId!.trim()
        : (removed?.id ?? '${subjectId}_test_$slotNumber');

    final db = _firestore;
    if (db != null) {
      final batch = db.batch();
      batch.delete(
        db
            .collection(cuetSubjectsCollection)
            .doc(subjectId)
            .collection(testsSubcollection)
            .doc(resolvedId),
      );
      batch.delete(
        db.collection(AppConstants.testsCollection).doc(resolvedId),
      );
      await batch.commit();
    }

    final prefs = await _prefs();
    await prefs.setString(
      _testsKey(uid, subjectId),
      jsonEncode(kept.map((t) => t.toJson()).toList()),
    );
    return removed;
  }

  /// Fetches a remote JSON mock test from HTTPS / Firebase Storage URL.
  Future<MockTestDefinition> fetchFromJsonUrl({
    required String url,
    required String subjectId,
    required int slotNumber,
    String? titleOverride,
  }) async {
    final uri = Uri.tryParse(url.trim());
    if (uri == null || !(uri.scheme == 'https' || uri.scheme == 'http')) {
      throw const FormatException('Please enter a valid HTTPS JSON URL.');
    }

    final client = _httpClient ?? http.Client();
    final ownsClient = _httpClient == null;
    try {
      final response = await client
          .get(uri, headers: const {'Accept': 'application/json'})
          .timeout(const Duration(seconds: 12));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw FormatException(
          'Could not download test JSON (HTTP ${response.statusCode}).',
        );
      }
      final body = utf8.decode(response.bodyBytes);
      return MockTestParser.parseJsonString(
        body,
        fallbackSubjectId: subjectId,
        fallbackTitle: titleOverride?.trim().isNotEmpty == true
            ? titleOverride!.trim()
            : 'Test $slotNumber',
        fallbackId: '${subjectId}_test_$slotNumber',
        slotNumber: slotNumber,
        source: 'storage',
      );
    } finally {
      if (ownsClient) client.close();
    }
  }

  Map<String, MockTestResultSummary> _bestResultsMap(
    List<MockTestResultSummary> results,
  ) {
    final bestByTestId = <String, MockTestResultSummary>{};
    for (final r in results) {
      final prev = bestByTestId[r.testId];
      if (prev == null || r.score > prev.score) {
        bestByTestId[r.testId] = r;
      }
    }
    return bestByTestId;
  }

  List<CuetTestSlot> _buildSlotList({
    required String subjectId,
    required int slotCount,
    required Map<int, _SlotPayload> slotMap,
    required Map<String, MockTestResultSummary> bestByTestId,
  }) {
    return List<CuetTestSlot>.generate(slotCount, (index) {
      final num = index + 1;
      final payload = slotMap[num];
      final test = payload?.mockTest;
      final effectiveId = test?.id ?? payload?.testId;
      final res = effectiveId != null ? bestByTestId[effectiveId] : null;
      return CuetTestSlot(
        subjectId: subjectId,
        slotNumber: num,
        label: 'Test $num',
        testId: effectiveId,
        mockTest: test,
        jsonUrl: payload?.jsonUrl,
        remoteTitle: payload?.remoteTitle,
        remoteQuestionCount: payload?.remoteQuestionCount ?? 0,
        hasSubcollectionQuestions: payload?.hasSubcollectionQuestions ?? false,
        bestScore: res?.correctCount,
        bestTotal: res?.totalQuestions,
        completed: res != null,
      );
    });
  }

  Future<List<MockTestDefinition>> _loadLocalTests(
    String uid,
    String subjectId,
  ) async {
    final prefs = await _prefs();
    final raw = prefs.getString(_testsKey(uid, subjectId));
    if (raw == null || raw.isEmpty) return const [];
    try {
      final list = jsonDecode(raw);
      if (list is List) {
        return list
            .whereType<Map>()
            .map((m) => MockTestDefinition.fromJson(Map<String, dynamic>.from(m)))
            .toList();
      }
    } catch (_) {}
    return const [];
  }

  // ---------------------------------------------------------------------------
  // Completed Mock Test History (local-first)
  // ---------------------------------------------------------------------------

  Future<List<MockTestResultSummary>> loadResults(String uid) async {
    final prefs = await _prefs();
    final raw = prefs.getString(_resultsKey(uid));
    if (raw == null || raw.isEmpty) return const [];
    try {
      final list = jsonDecode(raw);
      if (list is List) {
        return list
            .whereType<Map>()
            .map(
              (m) => MockTestResultSummary.fromJson(Map<String, dynamic>.from(m)),
            )
            .toList();
      }
    } catch (_) {}
    return const [];
  }

  Future<void> saveResult(String uid, MockTestResultSummary summary) async {
    final existing = await loadResults(uid);
    final updated = [summary, ...existing].take(60).toList();
    final prefs = await _prefs();
    await prefs.setString(
      _resultsKey(uid),
      jsonEncode(updated.map((r) => r.toJson()).toList()),
    );
  }
}

class _SlotPayload {
  const _SlotPayload({
    this.testId,
    this.mockTest,
    this.jsonUrl,
    this.remoteTitle,
    this.remoteQuestionCount = 0,
    this.hasSubcollectionQuestions = false,
  });

  final String? testId;
  final MockTestDefinition? mockTest;
  final String? jsonUrl;
  final String? remoteTitle;
  final int remoteQuestionCount;
  final bool hasSubcollectionQuestions;
}
