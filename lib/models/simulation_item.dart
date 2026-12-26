import 'package:cloud_firestore/cloud_firestore.dart';

enum SimulationType {
  phet,
  interactiveDerivation;

  String get wireValue =>
      this == SimulationType.phet ? 'phet' : 'interactive_derivation';

  static SimulationType fromString(String? raw) {
    final normalized = (raw ?? '').trim().toLowerCase();
    if (normalized == 'interactive_derivation' ||
        normalized == 'derivation' ||
        normalized == 'interactive') {
      return SimulationType.interactiveDerivation;
    }
    return SimulationType.phet;
  }
}

/// Immutable catalog item for PhET HTML5 simulations, interactive visual labs,
/// and step-by-step derivations inside the Study Simulations Hub.
class SimulationItem {
  const SimulationItem({
    required this.id,
    required this.subjectId,
    required this.classLevel,
    required this.type,
    required this.title,
    this.subtitle = '',
    this.url,
    this.canvasKind = 'wave_interference',
    this.formula,
    this.steps = const [],
    this.parameterLabel = 'Parameter',
    this.parameterMin = 1,
    this.parameterMax = 10,
    this.parameterDefault = 5,
    this.unit = '',
    this.summary = '',
    this.isPublished = true,
    this.order = 0,
  });

  final String id;
  final String subjectId; // 'physics' | 'chemistry' | 'math' | 'biology'
  final int classLevel; // 9 | 10 | 11 | 12
  final SimulationType type;
  final String title;
  final String subtitle;
  final String? url;
  final String canvasKind;
  final String? formula;
  final List<String> steps;
  final String parameterLabel;
  final double parameterMin;
  final double parameterMax;
  final double parameterDefault;
  final String unit;
  final String summary;
  final bool isPublished;
  final int order;

  bool get hasExternalSim =>
      type == SimulationType.phet && (url?.trim().startsWith('https://') ?? false);

  bool get isDerivation => type == SimulationType.interactiveDerivation;

  factory SimulationItem.fromJson(Map<String, dynamic> map, {String? id}) {
    final rawSteps = map['steps'];
    return SimulationItem(
      id: id ?? (map['id'] as String?) ?? '',
      subjectId: _normalizeSubject((map['subjectId'] as String?) ?? 'physics'),
      classLevel: (map['classLevel'] as num?)?.toInt() ?? 12,
      type: SimulationType.fromString(map['type'] as String?),
      title: (map['title'] as String?) ?? 'Simulation',
      subtitle: (map['subtitle'] as String?) ?? '',
      url: map['url'] as String?,
      canvasKind: (map['canvasKind'] as String?) ?? 'wave_interference',
      formula: map['formula'] as String?,
      steps: rawSteps is List
          ? rawSteps.map((e) => e.toString()).toList()
          : const [],
      parameterLabel: (map['parameterLabel'] as String?) ?? 'Intensity',
      parameterMin: (map['parameterMin'] as num?)?.toDouble() ?? 1.0,
      parameterMax: (map['parameterMax'] as num?)?.toDouble() ?? 10.0,
      parameterDefault: (map['parameterDefault'] as num?)?.toDouble() ?? 5.0,
      unit: (map['unit'] as String?) ?? '',
      summary: (map['summary'] as String?) ?? '',
      isPublished: (map['isPublished'] as bool?) ?? true,
      order: (map['order'] as num?)?.toInt() ?? 0,
    );
  }

  factory SimulationItem.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    return SimulationItem.fromJson(doc.data() ?? const {}, id: doc.id);
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'subjectId': subjectId,
        'classLevel': classLevel,
        'type': type.wireValue,
        'title': title,
        'subtitle': subtitle,
        if (url != null) 'url': url,
        'canvasKind': canvasKind,
        if (formula != null) 'formula': formula,
        'steps': steps,
        'parameterLabel': parameterLabel,
        'parameterMin': parameterMin,
        'parameterMax': parameterMax,
        'parameterDefault': parameterDefault,
        'unit': unit,
        'summary': summary,
        'isPublished': isPublished,
        'order': order,
      };

  static String _normalizeSubject(String raw) {
    final s = raw.trim().toLowerCase();
    if (s == 'mathematics' || s == 'maths') return 'math';
    return s;
  }
}
