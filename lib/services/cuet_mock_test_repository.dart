import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/constants/app_constants.dart';
import '../models/mock_test_models.dart';

/// Repository for `Study -> CUET टेस्ट`:
/// - Manages 6 editable subject cards (`cuetConfig/default` + local cache)
/// - Manages 10..15 ordered test slots (`Test 1`, `Test 2`, ...) per subject
/// - Parses dynamic JSON from Firestore, HTTPS/Firebase Storage URLs, or import
/// - Never hardcodes questions or answers inside the APK.
class CuetMockTestRepository {
  CuetMockTestRepository({
    FirebaseFirestore? firestore,
    http.Client? httpClient,
  })  : _firestoreOverride = firestore,
        _httpClient = httpClient;

  final FirebaseFirestore? _firestoreOverride;
  final http.Client? _httpClient;

  static const String cuetConfigCollection = 'cuetConfig';
  static const String cuetConfigDocId = 'default';
  static const String cuetSubjectsCollection = 'cuetSubjects';
  static const String testsSubcollection = 'tests';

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

  Future<SharedPreferences> _prefs() => SharedPreferences.getInstance();

  // ---------------------------------------------------------------------------
  // 6 Editable Subject Configs
  // ---------------------------------------------------------------------------

  Future<List<CuetSubjectConfig>> loadSubjects(String uid) async {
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

    // Attempt lightweight remote sync from Firestore `cuetConfig/default` or
    // `cuetSubjects` collection without blocking/crashing offline users.
    final db = _firestore;
    if (db != null) {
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
                .toList();
            if (remote.isNotEmpty) {
              // Merge remote names while preserving local custom edits only if none remote
              base = remote.take(6).toList();
              await prefs.setString(
                _subjectsKey(uid),
                jsonEncode(base.map((s) => s.toJson()).toList()),
              );
            }
          }
        }
      } catch (_) {
        // Offline or rules not deployed yet — stay cleanly on cached/default cards
      }
    }

    base.sort((a, b) => a.order.compareTo(b.order));
    return base.take(6).toList();
  }

  Future<List<CuetSubjectConfig>> updateSubject({
    required String uid,
    required List<CuetSubjectConfig> current,
    required CuetSubjectConfig updated,
  }) async {
    final next = current
        .map((s) => s.id == updated.id ? updated : s)
        .toList()
      ..sort((a, b) => a.order.compareTo(b.order));
    final prefs = await _prefs();
    await prefs.setString(
      _subjectsKey(uid),
      jsonEncode(next.map((s) => s.toJson()).toList()),
    );
    return next;
  }

  // ---------------------------------------------------------------------------
  // 10..15 Editable Test Slots per Subject
  // ---------------------------------------------------------------------------

  Future<List<CuetTestSlot>> loadSlots({
    required String uid,
    required CuetSubjectConfig subject,
  }) async {
    final slotCount = subject.clampedSlotCount;
    final localTests = await _loadLocalTests(uid, subject.id);
    final results = await loadResults(uid);
    final bestByTestId = <String, MockTestResultSummary>{};
    for (final r in results) {
      final prev = bestByTestId[r.testId];
      if (prev == null || r.score > prev.score) {
        bestByTestId[r.testId] = r;
      }
    }

    // Slot map (1..slotCount)
    final slotMap = <int, _SlotPayload>{};

    // Load remote slot metadata from Firestore `cuetSubjects/{subjectId}/tests`
    final db = _firestore;
    if (db != null) {
      try {
        final snap = await db
            .collection(cuetSubjectsCollection)
            .doc(subject.id)
            .collection(testsSubcollection)
            .get()
            .timeout(const Duration(seconds: 4));
        for (final doc in snap.docs) {
          final data = doc.data();
          if ((data['isActive'] as bool?) == false) continue;
          final slotNum = (data['slotNumber'] as num?)?.toInt() ??
              (slotMap.length + 1);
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
            } catch (_) {}
          }

          slotMap[slotNum] = _SlotPayload(
            mockTest: embedded,
            jsonUrl: (data['jsonUrl'] as String?)?.trim(),
            remoteTitle: (data['title'] as String?)?.trim(),
            remoteQuestionCount:
                (data['questionCount'] as num?)?.toInt() ??
                    embedded?.questions.length ??
                    0,
          );
        }
      } catch (_) {
        // Offline or not provisioned — fall back cleanly to local imports
      }
    }

    // Local imported tests override matching slots so user edits/imports work immediately
    for (final test in localTests) {
      final slotNum = test.slotNumber;
      if (slotNum != null && slotNum >= 1 && slotNum <= slotCount) {
        slotMap[slotNum] = _SlotPayload(mockTest: test);
      }
    }

    return List<CuetTestSlot>.generate(slotCount, (index) {
      final num = index + 1;
      final payload = slotMap[num];
      final test = payload?.mockTest;
      final res = test != null ? bestByTestId[test.id] : null;
      return CuetTestSlot(
        subjectId: subject.id,
        slotNumber: num,
        label: 'Test $num',
        mockTest: test,
        jsonUrl: payload?.jsonUrl,
        remoteTitle: payload?.remoteTitle,
        remoteQuestionCount: payload?.remoteQuestionCount ?? 0,
        bestScore: res?.correctCount,
        bestTotal: res?.totalQuestions,
        completed: res != null,
      );
    });
  }

  Future<MockTestDefinition> saveImportedTest({
    required String uid,
    required String subjectId,
    required int slotNumber,
    required String rawJson,
    String? titleOverride,
  }) async {
    final parsed = MockTestParser.parseJsonString(
      rawJson,
      fallbackSubjectId: subjectId,
      fallbackTitle: titleOverride?.trim().isNotEmpty == true
          ? titleOverride!.trim()
          : 'Test $slotNumber',
      fallbackId: '${subjectId}_test_$slotNumber',
      slotNumber: slotNumber,
      source: 'json_import',
    );
    final updated = parsed.copyWith(
      slotNumber: slotNumber,
      title: titleOverride?.trim().isNotEmpty == true
          ? titleOverride!.trim()
          : parsed.title,
    );
    await saveTestToSlot(uid: uid, test: updated);
    return updated;
  }

  Future<void> saveTestToSlot({
    required String uid,
    required MockTestDefinition test,
  }) async {
    final existing = await _loadLocalTests(uid, test.subjectId);
    final filtered = existing
        .where((t) => t.slotNumber != test.slotNumber && t.id != test.id)
        .toList();
    filtered.add(test);
    filtered.sort(
      (a, b) => (a.slotNumber ?? 999).compareTo(b.slotNumber ?? 999),
    );
    final prefs = await _prefs();
    await prefs.setString(
      _testsKey(uid, test.subjectId),
      jsonEncode(filtered.map((t) => t.toJson()).toList()),
    );
  }

  Future<MockTestDefinition?> removeTestFromSlot({
    required String uid,
    required String subjectId,
    required int slotNumber,
  }) async {
    final existing = await _loadLocalTests(uid, subjectId);
    MockTestDefinition? removed;
    final kept = <MockTestDefinition>[];
    for (final t in existing) {
      if (t.slotNumber == slotNumber && removed == null) {
        removed = t;
      } else {
        kept.add(t);
      }
    }
    final prefs = await _prefs();
    await prefs.setString(
      _testsKey(uid, subjectId),
      jsonEncode(kept.map((t) => t.toJson()).toList()),
    );
    return removed;
  }

  /// Fetches a remote JSON mock test from HTTPS / Firebase Storage URL and
  /// parses it dynamically without caching secrets or hardcoded content.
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
    this.mockTest,
    this.jsonUrl,
    this.remoteTitle,
    this.remoteQuestionCount = 0,
  });

  final MockTestDefinition? mockTest;
  final String? jsonUrl;
  final String? remoteTitle;
  final int remoteQuestionCount;
}
