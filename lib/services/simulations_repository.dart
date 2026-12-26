import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/services.dart';

import '../models/simulation_item.dart';

/// Loads the bundled Class 12th simulation catalog instantly (offline-first)
/// and optionally overlays published updates from Firestore `simulations`.
class SimulationsRepository {
  SimulationsRepository({FirebaseFirestore? firestore})
      : _firestore = firestore;

  static const String seedAssetPath = 'assets/data/simulations_class12.json';
  final FirebaseFirestore? _firestore;
  List<SimulationItem>? _cachedItems;

  /// Returns cached items immediately, loading the bundled JSON seed once.
  Future<List<SimulationItem>> loadSeededCatalog() async {
    if (_cachedItems != null) return _cachedItems!;
    final raw = await rootBundle.loadString(seedAssetPath);
    final decoded = jsonDecode(raw);
    final rawList = decoded is Map<String, dynamic> ? decoded['items'] : decoded;
    final items = rawList is List
        ? rawList
            .whereType<Map<String, dynamic>>()
            .map(SimulationItem.fromJson)
            .where((item) => item.isPublished)
            .toList()
        : <SimulationItem>[];
    items.sort((a, b) => a.order.compareTo(b.order));
    _cachedItems = items;
    return items;
  }

  /// Merges remote published entries from Firestore `simulations` over the seed.
  /// Silently falls back to bundled catalog when offline or collection is empty.
  Future<List<SimulationItem>> syncFromFirestore() async {
    final seed = await loadSeededCatalog();
    final db = _firestore ?? _safeFirestore();
    if (db == null) return seed;

    try {
      final snap = await db
          .collection('simulations')
          .get()
          .timeout(const Duration(seconds: 6));
      if (snap.docs.isEmpty) return seed;

      final byId = <String, SimulationItem>{
        for (final item in seed) item.id: item,
      };
      for (final doc in snap.docs) {
        final item = SimulationItem.fromFirestore(doc);
        if (item.isPublished) {
          byId[item.id] = item;
        } else {
          byId.remove(item.id);
        }
      }
      final merged = byId.values.toList()
        ..sort((a, b) => a.order.compareTo(b.order));
      _cachedItems = merged;
      return merged;
    } catch (_) {
      return seed;
    }
  }

  FirebaseFirestore? _safeFirestore() {
    try {
      return FirebaseFirestore.instance;
    } catch (_) {
      return null;
    }
  }

  /// Filters catalog items cleanly by class, subject, optional type, and query.
  static List<SimulationItem> filter({
    required List<SimulationItem> items,
    required int classLevel,
    required String subjectId,
    SimulationType? type,
    String query = '',
  }) {
    final q = query.trim().toLowerCase();
    final targetSubject =
        subjectId == 'mathematics' ? 'math' : subjectId.toLowerCase();
    return items.where((item) {
      if (item.classLevel != classLevel) return false;
      if (item.subjectId != targetSubject) return false;
      if (type != null && item.type != type) return false;
      if (q.isNotEmpty) {
        final hay =
            '${item.title} ${item.subtitle} ${item.formula ?? ''}'.toLowerCase();
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList()
      ..sort((a, b) => a.order.compareTo(b.order));
  }
}
