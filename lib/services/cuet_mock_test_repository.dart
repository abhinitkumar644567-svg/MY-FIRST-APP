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

  static const String cuetTestsCollection = 'cuetTests';
  static const String cuetConfigCollection = 'cuetConfig';
  static const String cuetConfigDocId = 'default';
  static const String cuetSubjectsCollection = 'cuetSubjects';
  static const String testsSubcollection = 'tests';
  static const String questionsSubcollection = 'questions';
  static const int maxBatchOperations = 400; // Strictly <= 400 ops (Firestore limit 500)

  String _subjectsKey(String uid) => 'aartav_cuet_subjects_$uid';
  String _testsKey(String uid, String subjectId) =>
      'aartav_cuet_tests_${uid}_$subjectId';
  String _bankTestsKey(String uid, String subjectId) =>
      'aartav_cuet_bank_${uid}_$subjectId';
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

  List<CuetSubjectConfig> _ensureGatIncluded(List<CuetSubjectConfig> list) {
    final result = List<CuetSubjectConfig>.from(list);
    final hasGat = result.any((s) => s.id == 'gat');
    if (!hasGat) {
      result.add(
        CuetSubjectConfig.defaults.firstWhere((s) => s.id == 'gat'),
      );
    }
    result.sort((a, b) => a.order.compareTo(b.order));
    return result.take(12).toList();
  }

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
        final merged = _ensureGatIncluded(remote);
        final prefs = await _prefs();
        await prefs.setString(
          _subjectsKey(uid),
          jsonEncode(merged.map((s) => s.toJson()).toList()),
        );
        return merged;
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
            base = parsed.take(12).toList();
          }
        }
      } catch (_) {}
    }
    return _ensureGatIncluded(base);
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
          final merged = _ensureGatIncluded(remote);
          final prefs = await _prefs();
          await prefs.setString(
            _subjectsKey(uid),
            jsonEncode(merged.map((s) => s.toJson()).toList()),
          );
          return merged;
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
  // ---------------------------------------------------------------------------
  // Scalable Multi-File / Append-Only CUET Question Bank (`cuetTests/{testId}`)
  // Metadata stored in `cuetTests/{testId}` (no inline array -> zero 1 MiB cap)
  // Questions stored individually in `cuetTests/{testId}/questions/{questionId}`
  // Writes chunked strictly in batches of <= 400 ops (`maxBatchOperations`).
  // ---------------------------------------------------------------------------

  static int _idCounter = 0;

  /// Generates a sanitized, collision-resistant Firestore document ID.
  static String sanitizeDocId(String raw, {required String fallback}) {
    final cleaned = raw
        .trim()
        .replaceAll(RegExp(r'[^a-zA-Z0-9_-]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    if (cleaned.isEmpty) return fallback;
    return cleaned.length > 96 ? cleaned.substring(0, 96) : cleaned;
  }

  /// Generates a unique `cuetTests/{testId}` ID that never clobbers an existing set.
  static String generateUniqueTestId(
    String subjectId, {
    String? preferredId,
    Set<String> existingIds = const {},
  }) {
    final subj = sanitizeDocId(subjectId.toLowerCase(), fallback: 'cuet');
    final candidate = preferredId != null && preferredId.trim().isNotEmpty
        ? sanitizeDocId(preferredId, fallback: '${subj}_set')
        : '';
    if (candidate.isNotEmpty && !existingIds.contains(candidate)) {
      return candidate;
    }
    _idCounter++;
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final base = candidate.isNotEmpty ? '${candidate}_$stamp' : '${subj}_set_$stamp';
    if (!existingIds.contains(base)) return base;
    return '${base}_$_idCounter';
  }

  /// Normalizes a question ID (e.g., `CUET-PHY-01`) for idempotent merging.
  static String normalizeQuestionId(
    MockTestQuestion q, {
    required String subjectId,
    required int sequenceNumber,
    required Set<String> usedIdsInBatch,
  }) {
    final raw = q.id.trim();
    final isGenericFallback = RegExp(r'^q_\d+$').hasMatch(raw);
    String base;
    if (raw.isNotEmpty && !isGenericFallback) {
      base = sanitizeDocId(raw, fallback: 'q_$sequenceNumber');
    } else {
      final code = subjectId.length >= 3
          ? subjectId.substring(0, 3).toUpperCase()
          : subjectId.toUpperCase();
      final padded = sequenceNumber.toString().padLeft(2, '0');
      base = 'CUET-$code-$padded';
    }
    if (usedIdsInBatch.add(base)) return base;
    var suffix = 2;
    while (!usedIdsInBatch.add('${base}_$suffix')) {
      suffix++;
    }
    return '${base}_$suffix';
  }

  /// Returns existing question IDs for duplicate-ID preview before Mode B merge.
  Future<Set<String>> fetchExistingQuestionIds({
    required String uid,
    required String subjectId,
    required String testId,
  }) async {
    final db = _firestore;
    if (db != null) {
      try {
        final qSnap = await db
            .collection(cuetTestsCollection)
            .doc(testId)
            .collection(questionsSubcollection)
            .get()
            .timeout(const Duration(seconds: 6));
        if (qSnap.docs.isNotEmpty) {
          return qSnap.docs.map((d) => d.id).toSet();
        }
      } catch (_) {}
    }
    final local = await _loadLocalBankTests(uid, subjectId);
    for (final t in local) {
      if (t.id == testId) {
        return t.questions.map((q) => q.id).toSet();
      }
    }
    return const <String>{};
  }

  /// Additive / idempotent chunked JSON importer supporting:
  /// - Mode A (`CuetImportMode.newTest`): Always creates a unique `cuetTests/{testId}`.
  /// - Mode B (`CuetImportMode.appendToExisting`): Merges into an existing test's
  ///   `questions` subcollection by ID (`skip` or `overwrite` duplicates).
  /// Writes are strictly chunked in `WriteBatch` commits of <= 400 operations.
  Future<CuetImportResult> importJsonBatch({
    required String uid,
    required String subjectId,
    required MockTestDefinition parsed,
    required CuetImportMode mode,
    String? targetTestId,
    CuetDuplicateStrategy duplicateStrategy = CuetDuplicateStrategy.skip,
    String? chapter,
    String? folderName,
    TestExamType examType = TestExamType.cuetUg,
    String? creatorEmail,
    int? order,
    void Function(CuetImportProgress progress)? onProgress,
  }) async {
    final db = _firestore;
    final normalizedEmail = AdminAccessService.normalizeEmail(
      creatorEmail ?? _auth?.currentUser?.email,
    );
    final resolvedChapter = (chapter != null && chapter.trim().isNotEmpty)
        ? chapter.trim()
        : parsed.chapter;
    final resolvedFolderName =
        (folderName != null && folderName.trim().isNotEmpty)
            ? folderName.trim()
            : parsed.folderName;
    final resolvedExamValue = examType.firestoreValue;
    final resolvedLegacyExamType = examType.legacyExamType;

    final existingLocalTests = await _loadLocalBankTests(uid, subjectId);
    final knownTestIds = existingLocalTests.map((t) => t.id).toSet();

    // Determine target testId without ever overwriting existing sets in Mode A.
    String resolvedTestId;
    MockTestDefinition? existingLocalTarget;
    Map<String, dynamic> existingMeta = const {};
    final existingQuestionIds = <String>{};
    var existingBatchCount = 0;

    if (mode == CuetImportMode.appendToExisting) {
      if (targetTestId == null || targetTestId.trim().isEmpty) {
        throw const FormatException('Select an existing test to append into.');
      }
      resolvedTestId = targetTestId.trim();
      for (final t in existingLocalTests) {
        if (t.id == resolvedTestId) {
          existingLocalTarget = t;
          existingQuestionIds.addAll(t.questions.map((q) => q.id));
          break;
        }
      }
      if (db != null) {
        final metaSnap =
            await db.collection(cuetTestsCollection).doc(resolvedTestId).get();
        if (metaSnap.exists) {
          existingMeta = metaSnap.data() ?? const <String, dynamic>{};
          existingBatchCount = (existingMeta['batchCount'] as num?)?.toInt() ?? 1;
        }
        final qSnap = await db
            .collection(cuetTestsCollection)
            .doc(resolvedTestId)
            .collection(questionsSubcollection)
            .get();
        for (final doc in qSnap.docs) {
          existingQuestionIds.add(doc.id);
        }
      }
    } else {
      if (db != null) {
        try {
          final existingSnap = await db
              .collection(cuetTestsCollection)
              .where('subjectId', isEqualTo: subjectId)
              .get();
          for (final d in existingSnap.docs) {
            knownTestIds.add(d.id);
          }
        } catch (_) {}
      }
      final preferredId = parsed.id.contains('_set_') ? null : parsed.id;
      resolvedTestId = generateUniqueTestId(
        subjectId,
        preferredId: preferredId,
        existingIds: knownTestIds,
      );
    }

    final startOrder = existingQuestionIds.length;
    final usedBatchIds = <String>{};
    final toWrite = <MockTestQuestion>[];
    var addedCount = 0;
    var updatedCount = 0;
    var skippedCount = 0;

    for (var i = 0; i < parsed.questions.length; i++) {
      final rawQ = parsed.questions[i];
      final qId = normalizeQuestionId(
        rawQ,
        subjectId: subjectId,
        sequenceNumber: startOrder + i + 1,
        usedIdsInBatch: usedBatchIds,
      );
      final normalizedQ = MockTestQuestion(
        id: qId,
        prompt: rawQ.prompt,
        options: rawQ.options,
        correctIndex: rawQ.correctIndex,
        explanation: rawQ.explanation,
        section: rawQ.section ?? (resolvedChapter.isNotEmpty ? resolvedChapter : null),
        marks: rawQ.marks,
        negativeMarks: rawQ.negativeMarks,
      );

      final alreadyExists = existingQuestionIds.contains(qId);
      if (alreadyExists) {
        if (duplicateStrategy == CuetDuplicateStrategy.skip) {
          skippedCount++;
          continue;
        }
        updatedCount++;
      } else {
        addedCount++;
      }
      toWrite.add(normalizedQ);
    }

    final resolvedTitle = mode == CuetImportMode.appendToExisting
        ? ((existingMeta['title'] as String?)?.trim().isNotEmpty == true
            ? (existingMeta['title'] as String).trim()
            : (existingLocalTarget?.title ?? parsed.title))
        : parsed.title;
    final resolvedOrder = mode == CuetImportMode.appendToExisting
        ? ((existingMeta['order'] as num?)?.toInt() ??
            existingLocalTarget?.order ??
            0)
        : (order ?? (knownTestIds.length + 1));
    final totalQuestionsInTest = existingQuestionIds.length + addedCount;
    final totalMarks = totalQuestionsInTest * 5;
    final nextBatchCount =
        mode == CuetImportMode.appendToExisting ? existingBatchCount + 1 : 1;

    final totalBatches = toWrite.isEmpty
        ? 1
        : ((toWrite.length + maxBatchOperations - 1) ~/ maxBatchOperations);

    var committedBatches = 0;
    if (db != null) {
      // 1. Write metadata doc first (NO inline `questions` array -> zero 1 MiB limit).
      final metaRef = db.collection(cuetTestsCollection).doc(resolvedTestId);
      final metaData = <String, dynamic>{
        'id': resolvedTestId,
        'title': resolvedTitle,
        'subject': subjectId,
        'subjectId': subjectId,
        if (resolvedChapter.isNotEmpty) 'chapter': resolvedChapter,
        if (resolvedFolderName.isNotEmpty) 'folderName': resolvedFolderName,
        'description': parsed.description,
        'exam': resolvedExamValue,
        'examType': resolvedLegacyExamType,
        'track': examType.trackKey,
        'durationMinutes': MockTestDefinition.fixedDurationMinutes,
        'durationSeconds': MockTestDefinition.fixedDurationSeconds,
        'totalQuestions': totalQuestionsInTest,
        'questionCount': totalQuestionsInTest,
        'totalMarks': totalMarks,
        'order': resolvedOrder,
        'batchCount': nextBatchCount,
        'isPublished': true,
        'isActive': true,
        'visibility': 'public',
        'source': 'firebase',
        'createdByUid': uid,
        'createdByEmail': normalizedEmail,
        if (mode == CuetImportMode.newTest || !existingMeta.containsKey('createdAt'))
          'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      };

      onProgress?.call(
        CuetImportProgress(
          completedQuestions: 0,
          totalQuestions: toWrite.length,
          completedBatches: 0,
          totalBatches: totalBatches,
          phaseLabel: 'Preparing ${toWrite.length} question${toWrite.length == 1 ? '' : 's'}...',
        ),
      );

      await metaRef.set(metaData, SetOptions(merge: true));

      // 2. Commit individual question docs in chunks strictly <= 400 ops each.
      for (var start = 0; start < toWrite.length; start += maxBatchOperations) {
        final end = (start + maxBatchOperations < toWrite.length)
            ? start + maxBatchOperations
            : toWrite.length;
        final batch = db.batch();
        for (var idx = start; idx < end; idx++) {
          final q = toWrite[idx];
          final qRef = metaRef.collection(questionsSubcollection).doc(q.id);
          batch.set(
            qRef,
            <String, dynamic>{
              'id': q.id,
              'prompt': q.prompt,
              'options': q.options,
              if (q.correctIndex != null) 'correctIndex': q.correctIndex,
              if (q.explanation != null && q.explanation!.isNotEmpty)
                'explanation': q.explanation,
              if (q.section != null && q.section!.isNotEmpty) 'section': q.section,
              if (resolvedChapter.isNotEmpty) 'chapter': resolvedChapter,
              'order': startOrder + idx,
              'marks': q.marks,
              'negativeMarks': q.negativeMarks,
              'updatedAt': FieldValue.serverTimestamp(),
            },
            SetOptions(merge: true),
          );
        }
        await batch.commit();
        committedBatches++;
        onProgress?.call(
          CuetImportProgress(
            completedQuestions: end,
            totalQuestions: toWrite.length,
            completedBatches: committedBatches,
            totalBatches: totalBatches,
            phaseLabel: 'Uploaded batch $committedBatches of $totalBatches ($end / ${toWrite.length})',
          ),
        );
      }

      // 3. Mirror lightweight metadata ONLY (no `questions` array) to global `tests/{testId}`.
      final globalRef =
          db.collection(AppConstants.testsCollection).doc(resolvedTestId);
      await globalRef.set(
        <String, dynamic>{
          'id': resolvedTestId,
          'title': resolvedTitle,
          'subject': subjectId,
          'subjectId': subjectId,
          if (resolvedChapter.isNotEmpty) 'chapter': resolvedChapter,
          if (resolvedFolderName.isNotEmpty) 'folderName': resolvedFolderName,
          'description': parsed.description,
          'exam': resolvedExamValue,
          'examType': resolvedLegacyExamType,
          'track': examType.trackKey,
          'sourceCollection': cuetTestsCollection,
          'durationMinutes': MockTestDefinition.fixedDurationMinutes,
          'durationSeconds': MockTestDefinition.fixedDurationSeconds,
          'totalQuestions': totalQuestionsInTest,
          'questionCount': totalQuestionsInTest,
          'totalMarks': totalMarks,
          'order': resolvedOrder,
          'isPublished': true,
          'isActive': true,
          'visibility': 'public',
          'difficulty': examType.label,
          'createdByUid': uid,
          'createdByEmail': normalizedEmail,
          if (mode == CuetImportMode.newTest || !existingMeta.containsKey('createdAt'))
            'createdAt': FieldValue.serverTimestamp(),
          'scheduledAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );

      if (kDebugMode) {
        debugPrint(
          '[CUET_BATCH_IMPORT] exam=$resolvedExamValue mode=${mode.name} '
          'testId=$resolvedTestId folder=$resolvedFolderName '
          'added=$addedCount updated=$updatedCount skipped=$skippedCount '
          'total=$totalQuestionsInTest batches=$committedBatches',
        );
      }
    } else {
      committedBatches = totalBatches;
      onProgress?.call(
        CuetImportProgress(
          completedQuestions: toWrite.length,
          totalQuestions: toWrite.length,
          completedBatches: committedBatches,
          totalBatches: totalBatches,
          phaseLabel: 'Saved locally (${toWrite.length} questions)',
        ),
      );
    }

    // 4. Update offline cache cleanly (merging by question ID for Mode B).
    final mergedQuestionsMap = <String, MockTestQuestion>{};
    if (mode == CuetImportMode.appendToExisting && existingLocalTarget != null) {
      for (final q in existingLocalTarget.questions) {
        mergedQuestionsMap[q.id] = q;
      }
    }
    for (final q in toWrite) {
      mergedQuestionsMap[q.id] = q;
    }
    final mergedDef = MockTestDefinition(
      id: resolvedTestId,
      title: resolvedTitle,
      subjectId: subjectId,
      description: parsed.description,
      chapter: resolvedChapter,
      folderName: resolvedFolderName,
      exam: resolvedExamValue,
      order: resolvedOrder,
      durationSeconds: MockTestDefinition.fixedDurationSeconds,
      source: db != null ? 'firebase' : 'json_import',
      questions: mergedQuestionsMap.values.toList(),
      updatedAt: DateTime.now(),
    );
    final nextCache = existingLocalTests
        .where((t) => t.id != resolvedTestId)
        .toList()
      ..add(mergedDef)
      ..sort((a, b) => a.order.compareTo(b.order));
    final prefs = await _prefs();
    await prefs.setString(
      _bankTestsKey(uid, subjectId),
      jsonEncode(nextCache.map((t) => t.toJson()).toList()),
    );

    return CuetImportResult(
      testId: resolvedTestId,
      title: resolvedTitle,
      subjectId: subjectId,
      mode: mode,
      addedCount: addedCount,
      updatedCount: updatedCount,
      skippedCount: skippedCount,
      totalQuestionsInTest: totalQuestionsInTest,
      batchesCommitted: committedBatches,
    );
  }

  /// Uploads an entire folder or multi-select batch of validated JSON items
  /// without ever aborting valid files if one JSON is invalid.
  Future<FolderUploadResult> importFolderBatch({
    required String uid,
    required List<FolderUploadBatchItem> items,
    TestExamType? examOverride,
    String? subjectOverride,
    String? folderNameOverride,
    CuetDuplicateStrategy duplicateStrategy = CuetDuplicateStrategy.skip,
    String? creatorEmail,
    void Function(FolderUploadProgress progress)? onProgress,
  }) async {
    var uploaded = 0;
    var skipped = 0;
    var failed = 0;
    var totalQuestions = 0;
    final errors = <String>[];
    final total = items.length;

    for (var i = 0; i < total; i++) {
      final item = items[i];
      if (!item.isValid || item.parsed == null) {
        skipped++;
        errors.add('${item.fileName}: ${item.errorMessage ?? 'Invalid JSON'}');
        onProgress?.call(
          FolderUploadProgress(
            currentFileIndex: i + 1,
            totalFiles: total,
            currentFileName: item.fileName,
            currentFileFraction: 1.0,
            overallFraction: (i + 1) / total,
            phaseLabel: 'Skipped invalid file: ${item.fileName}',
          ),
        );
        continue;
      }

      final targetExam = examOverride ?? item.detectedExam;
      final targetSubject = (subjectOverride != null && subjectOverride.isNotEmpty)
          ? subjectOverride
          : item.detectedSubjectId;
      final targetFolder = (folderNameOverride != null && folderNameOverride.trim().isNotEmpty)
          ? folderNameOverride.trim()
          : item.folderName;

      try {
        final res = await importJsonBatch(
          uid: uid,
          subjectId: targetSubject,
          parsed: item.parsed!.definition.copyWith(
            subjectId: targetSubject,
            exam: targetExam.firestoreValue,
            folderName: targetFolder,
          ),
          mode: CuetImportMode.newTest,
          duplicateStrategy: duplicateStrategy,
          folderName: targetFolder,
          examType: targetExam,
          creatorEmail: creatorEmail,
          order: i + 1,
          onProgress: (p) {
            onProgress?.call(
              FolderUploadProgress(
                currentFileIndex: i + 1,
                totalFiles: total,
                currentFileName: item.fileName,
                currentFileFraction: p.fraction,
                overallFraction: (i + p.fraction) / total,
                phaseLabel: p.phaseLabel,
              ),
            );
          },
        );
        uploaded++;
        totalQuestions += res.totalQuestionsInTest;
      } catch (e) {
        failed++;
        errors.add('${item.fileName}: upload failed');
      }
    }

    return FolderUploadResult(
      uploadedFiles: uploaded,
      skippedFiles: skipped,
      failedFiles: failed,
      totalQuestionsUploaded: totalQuestions,
      errors: errors,
    );
  }

  /// Real-time stream of ALL published tests/sets for a given [examType] +
  /// [subjectId] (no `createdBy` filters, legacy docs preserved under `CUET_UG`).
  Stream<List<CuetTestSummary>> streamAllPublishedTests({
    required String uid,
    required String subjectId,
    TestExamType examType = TestExamType.cuetUg,
    bool includeDrafts = false,
  }) async* {
    // Seed immediately from local cache for instant offline-first load.
    final cached = await _buildLocalBankSummaries(
      uid,
      subjectId,
      examType: examType,
    );
    yield cached;

    final db = _firestore;
    if (db == null) return;

    Query<Map<String, dynamic>> query = db
        .collection(cuetTestsCollection)
        .where('subjectId', isEqualTo: subjectId);
    if (!includeDrafts) {
      query = query.where('isPublished', isEqualTo: true);
    }

    yield* query.snapshots(includeMetadataChanges: true).asyncMap((snap) async {
      final results = await loadResults(uid);
      final bestByTestId = _bestResultsMap(results);
      final merged = <String, CuetTestSummary>{};

      // Also include any legacy `cuetSubjects/{subjectId}/tests` docs for CUET_UG.
      if (examType == TestExamType.cuetUg) {
        try {
          final legBase = db
              .collection(cuetSubjectsCollection)
              .doc(subjectId)
              .collection(testsSubcollection);
          final legQuery = includeDrafts
              ? legBase
              : legBase.where('isPublished', isEqualTo: true);
          final legSnap = await legQuery.get().timeout(const Duration(seconds: 4));
          for (final doc in legSnap.docs) {
            final data = doc.data();
            if ((data['isActive'] as bool?) == false) continue;
            if (!examType.matchesDoc(data)) continue;
            final inline = _parseInlineQuestionsSafe(data['questions']);
            final res = bestByTestId[doc.id];
            merged[doc.id] = CuetTestSummary(
              id: doc.id,
              title: (data['title'] as String?)?.trim().isNotEmpty == true
                  ? (data['title'] as String).trim()
                  : 'Test',
              subjectId: subjectId,
              chapter: (data['chapter'] as String?)?.trim() ?? '',
              folderName: (data['folderName'] as String?)?.trim() ?? '',
              description: (data['description'] as String?)?.trim() ?? '',
              exam: (data['exam'] as String?)?.trim() ?? 'CUET_UG',
              durationMinutes: (data['durationMinutes'] as num?)?.toInt() ?? 60,
              durationSeconds: (data['durationSeconds'] as num?)?.toInt() ??
                  MockTestDefinition.fixedDurationSeconds,
              totalQuestions: (data['totalQuestions'] as num?)?.toInt() ??
                  (data['questionCount'] as num?)?.toInt() ??
                  inline.length,
              totalMarks: (data['totalMarks'] as num?)?.toInt() ?? 0,
              order: (data['order'] as num?)?.toInt() ??
                  (data['slotNumber'] as num?)?.toInt() ??
                  0,
              slotNumber: (data['slotNumber'] as num?)?.toInt(),
              batchCount: (data['batchCount'] as num?)?.toInt() ?? 1,
              isPublished: (data['isPublished'] as bool?) ?? true,
              isActive: (data['isActive'] as bool?) ?? true,
              sourceCollection: cuetSubjectsCollection,
              jsonUrl: (data['jsonUrl'] as String?)?.trim(),
              inlineQuestions: inline,
              createdAt: _parseOptionalTimestamp(data['createdAt']),
              updatedAt: _parseOptionalTimestamp(data['updatedAt']),
              bestScore: res?.correctCount,
              bestTotal: res?.totalQuestions,
              completed: res != null,
            );
          }
        } catch (_) {}
      }

      // Overlay scalable `cuetTests` docs (source of truth for new imports).
      for (final doc in snap.docs) {
        final data = doc.data();
        if ((data['isActive'] as bool?) == false) continue;
        if (!examType.matchesDoc(data)) continue;
        final inline = _parseInlineQuestionsSafe(data['questions']);
        final res = bestByTestId[doc.id];
        merged[doc.id] = CuetTestSummary(
          id: doc.id,
          title: (data['title'] as String?)?.trim().isNotEmpty == true
              ? (data['title'] as String).trim()
              : 'Mock Test',
          subjectId: subjectId,
          chapter: (data['chapter'] as String?)?.trim() ?? '',
          folderName: (data['folderName'] as String?)?.trim() ?? '',
          description: (data['description'] as String?)?.trim() ?? '',
          exam: (data['exam'] as String?)?.trim() ?? examType.firestoreValue,
          durationMinutes: (data['durationMinutes'] as num?)?.toInt() ?? 60,
          durationSeconds: (data['durationSeconds'] as num?)?.toInt() ??
              MockTestDefinition.fixedDurationSeconds,
          totalQuestions: (data['totalQuestions'] as num?)?.toInt() ??
              (data['questionCount'] as num?)?.toInt() ??
              inline.length,
          totalMarks: (data['totalMarks'] as num?)?.toInt() ?? 0,
          order: (data['order'] as num?)?.toInt() ??
              (data['slotNumber'] as num?)?.toInt() ??
              0,
          slotNumber: (data['slotNumber'] as num?)?.toInt(),
          batchCount: (data['batchCount'] as num?)?.toInt() ?? 1,
          isPublished: (data['isPublished'] as bool?) ?? true,
          isActive: (data['isActive'] as bool?) ?? true,
          sourceCollection: cuetTestsCollection,
          jsonUrl: (data['jsonUrl'] as String?)?.trim(),
          inlineQuestions: inline,
          createdAt: _parseOptionalTimestamp(data['createdAt']),
          updatedAt: _parseOptionalTimestamp(data['updatedAt']),
          bestScore: res?.correctCount,
          bestTotal: res?.totalQuestions,
          completed: res != null,
        );
      }

      final items = merged.values.toList()
        ..sort((a, b) {
          final byOrder = a.order.compareTo(b.order);
          if (byOrder != 0 && a.order > 0 && b.order > 0) return byOrder;
          final aTime = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
          final bTime = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
          return bTime.compareTo(aTime);
        });

      if (kDebugMode) {
        debugPrint(
          '[CUET_BANK_SYNC] exam=${examType.firestoreValue} subject=$subjectId '
          'sets=${items.length} fromCache=${snap.metadata.isFromCache}',
        );
      }
      return items;
    });
  }

  /// Loads ALL questions for a [CuetTestSummary] (supports `cuetTests/{id}/questions`,
  /// legacy `cuetSubjects/{subjectId}/tests/{id}/questions`, inline arrays, URL, and cache).
  Future<MockTestDefinition> loadQuestionsForTest({
    required String uid,
    required CuetTestSummary summary,
  }) async {
    if (summary.hasInlineQuestions) {
      return MockTestDefinition(
        id: summary.id,
        title: summary.title,
        subjectId: summary.subjectId,
        description: summary.description,
        chapter: summary.chapter,
        exam: summary.exam,
        order: summary.order,
        durationSeconds: summary.durationSeconds > 0
            ? summary.durationSeconds
            : MockTestDefinition.fixedDurationSeconds,
        source: 'firebase',
        questions: summary.inlineQuestions,
      );
    }

    final db = _firestore;
    if (db != null) {
      final collectionRef = summary.sourceCollection == cuetSubjectsCollection
          ? db
              .collection(cuetSubjectsCollection)
              .doc(summary.subjectId)
              .collection(testsSubcollection)
              .doc(summary.id)
              .collection(questionsSubcollection)
          : db
              .collection(cuetTestsCollection)
              .doc(summary.id)
              .collection(questionsSubcollection);

      final qSnap =
          await collectionRef.get().timeout(const Duration(seconds: 12));
      if (qSnap.docs.isNotEmpty) {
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

        final parsed = MockTestParser.parseDecoded(
          {
            'id': summary.id,
            'title': summary.title,
            'subjectId': summary.subjectId,
            'chapter': summary.chapter,
            'exam': summary.exam,
            'description': summary.description,
            'order': summary.order,
            'questions': rawList,
          },
          fallbackSubjectId: summary.subjectId,
          fallbackTitle: summary.title,
          fallbackId: summary.id,
          source: 'firebase',
        );
        return parsed;
      }
    }

    if (summary.jsonUrl != null && summary.jsonUrl!.isNotEmpty) {
      return fetchFromJsonUrl(
        url: summary.jsonUrl!,
        subjectId: summary.subjectId,
        slotNumber: summary.slotNumber ?? 1,
        titleOverride: summary.title,
      );
    }

    // Offline cache fallback.
    final local = await _loadLocalBankTests(uid, summary.subjectId);
    for (final t in local) {
      if (t.id == summary.id) return t;
    }

    throw const FormatException('No questions found for this test yet.');
  }

  /// Deletes a published CUET test set and all its question docs in chunks <= 400 ops.
  Future<void> deletePublishedTest({
    required String uid,
    required CuetTestSummary summary,
  }) async {
    final db = _firestore;
    if (db != null) {
      final metaRef = summary.sourceCollection == cuetSubjectsCollection
          ? db
              .collection(cuetSubjectsCollection)
              .doc(summary.subjectId)
              .collection(testsSubcollection)
              .doc(summary.id)
          : db.collection(cuetTestsCollection).doc(summary.id);

      final qSnap = await metaRef.collection(questionsSubcollection).get();
      final docs = qSnap.docs;
      for (var start = 0; start < docs.length; start += maxBatchOperations) {
        final end = (start + maxBatchOperations < docs.length)
            ? start + maxBatchOperations
            : docs.length;
        final batch = db.batch();
        for (var i = start; i < end; i++) {
          batch.delete(docs[i].reference);
        }
        await batch.commit();
      }

      final metaBatch = db.batch();
      metaBatch.delete(metaRef);
      metaBatch.delete(
        db.collection(AppConstants.testsCollection).doc(summary.id),
      );
      await metaBatch.commit();
    }

    final local = await _loadLocalBankTests(uid, summary.subjectId);
    final kept = local.where((t) => t.id != summary.id).toList();
    final prefs = await _prefs();
    await prefs.setString(
      _bankTestsKey(uid, summary.subjectId),
      jsonEncode(kept.map((t) => t.toJson()).toList()),
    );
  }

  Future<List<CuetTestSummary>> _buildLocalBankSummaries(
    String uid,
    String subjectId, {
    TestExamType examType = TestExamType.cuetUg,
  }) async {
    final local = await _loadLocalBankTests(uid, subjectId);
    final results = await loadResults(uid);
    final bestByTestId = _bestResultsMap(results);
    return local
        .where((t) => TestExamType.normalize(t.exam) == examType)
        .map((t) {
      final res = bestByTestId[t.id];
      return CuetTestSummary(
        id: t.id,
        title: t.title,
        subjectId: t.subjectId,
        chapter: t.chapter,
        folderName: t.folderName,
        description: t.description,
        exam: t.exam,
        totalQuestions: t.questions.length,
        totalMarks: t.totalMarks,
        order: t.order,
        sourceCollection: 'local',
        inlineQuestions: t.questions,
        updatedAt: t.updatedAt,
        bestScore: res?.correctCount,
        bestTotal: res?.totalQuestions,
        completed: res != null,
      );
    }).toList();
  }

  Future<List<MockTestDefinition>> _loadLocalBankTests(
    String uid,
    String subjectId,
  ) async {
    final prefs = await _prefs();
    final raw = prefs.getString(_bankTestsKey(uid, subjectId));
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

  List<MockTestQuestion> _parseInlineQuestionsSafe(Object? raw) {
    if (raw is! List || raw.isEmpty) return const [];
    final out = <MockTestQuestion>[];
    for (var i = 0; i < raw.length; i++) {
      final item = raw[i];
      if (item is Map) {
        try {
          out.add(MockTestQuestion.fromJson(Map<String, dynamic>.from(item), index: i));
        } catch (_) {}
      }
    }
    return out;
  }

  DateTime? _parseOptionalTimestamp(Object? value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value);
    return null;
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
