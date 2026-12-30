import 'package:flutter/cupertino.dart';

/// Canonical class / exam track identifiers used across Profile, Study routing,
/// Firestore queries (`where('track', isEqualTo: trackKey)`), and Admin uploads.
enum StudyTrack {
  class9(
    key: 'CLASS_9',
    labelEn: 'Class 9',
    labelHi: 'कक्षा 9',
    shortEn: '9th',
    shortHi: '9वीं',
    subtitleEn: 'Class 9th study materials & tests',
    subtitleHi: 'कक्षा 9 की अध्ययन सामग्री और टेस्ट',
    accentColorValue: 0xFF0EA5E9,
  ),
  class10(
    key: 'CLASS_10',
    labelEn: 'Class 10',
    labelHi: 'कक्षा 10',
    shortEn: '10th',
    shortHi: '10वीं',
    subtitleEn: 'Class 10th board prep, materials & tests',
    subtitleHi: 'कक्षा 10 बोर्ड तैयारी, सामग्री और टेस्ट',
    accentColorValue: 0xFF14B8A6,
  ),
  class11(
    key: 'CLASS_11',
    labelEn: 'Class 11',
    labelHi: 'कक्षा 11',
    shortEn: '11th',
    shortHi: '11वीं',
    subtitleEn: 'Class 11th study materials & tests',
    subtitleHi: 'कक्षा 11 की अध्ययन सामग्री और टेस्ट',
    accentColorValue: 0xFF6366F1,
  ),
  class12(
    key: 'CLASS_12',
    labelEn: 'Class 12',
    labelHi: 'कक्षा 12',
    shortEn: '12th',
    shortHi: '12वीं',
    subtitleEn: 'Class 12th Board Tests & study hub',
    subtitleHi: 'कक्षा 12 बोर्ड टेस्ट और अध्ययन केंद्र',
    accentColorValue: 0xFF0284C7,
  ),
  cuet(
    key: 'CUET',
    labelEn: 'CUET',
    labelHi: 'CUET (UG)',
    shortEn: 'CUET',
    shortHi: 'CUET',
    subtitleEn: 'Domain subjects + GAT mock tests',
    subtitleHi: 'डोमेन विषय + GAT मॉक टेस्ट',
    accentColorValue: 0xFF7C3AED,
  ),
  competitive(
    key: 'COMPETITIVE',
    labelEn: 'Competitive Exams',
    labelHi: 'प्रतियोगी परीक्षाएँ',
    shortEn: 'Competitive',
    shortHi: 'प्रतियोगी',
    subtitleEn: 'JEE / NEET / General Prep, PYQs & notes',
    subtitleHi: 'JEE / NEET / सामान्य तैयारी, PYQs और नोट्स',
    accentColorValue: 0xFFEA580C,
  );

  const StudyTrack({
    required this.key,
    required this.labelEn,
    required this.labelHi,
    required this.shortEn,
    required this.shortHi,
    required this.subtitleEn,
    required this.subtitleHi,
    required this.accentColorValue,
  });

  /// Canonical Firestore value persisted in `users/{uid}.track`,
  /// `users/{uid}.trackKey`, and Study/Test documents (`track`).
  final String key;
  final String labelEn;
  final String labelHi;
  final String shortEn;
  final String shortHi;
  final String subtitleEn;
  final String subtitleHi;
  final int accentColorValue;

  Color get accentColor => Color(accentColorValue);

  IconData get icon => switch (this) {
        StudyTrack.class9 => CupertinoIcons.book,
        StudyTrack.class10 => CupertinoIcons.book_fill,
        StudyTrack.class11 => CupertinoIcons.layers_alt_fill,
        StudyTrack.class12 => CupertinoIcons.book_circle_fill,
        StudyTrack.cuet => CupertinoIcons.folder_fill,
        StudyTrack.competitive => CupertinoIcons.flame_fill,
      };

  String label({required bool isHindi}) => isHindi ? labelHi : labelEn;
  String shortLabel({required bool isHindi}) => isHindi ? shortHi : shortEn;
  String subtitle({required bool isHindi}) => isHindi ? subtitleHi : subtitleEn;

  /// Canonical `selectedClass` / `grade` text saved for backward compatibility.
  String get selectedClassValue => switch (this) {
        StudyTrack.class9 => 'Class 9',
        StudyTrack.class10 => 'Class 10',
        StudyTrack.class11 => 'Class 11',
        StudyTrack.class12 => 'Class 12',
        StudyTrack.cuet => 'CUET',
        StudyTrack.competitive => 'Competitive Exams',
      };

  /// Safely normalizes any stored or user-entered track/class string.
  static StudyTrack normalize(String? raw, {StudyTrack fallback = StudyTrack.class12}) {
    final clean = (raw ?? '')
        .trim()
        .toUpperCase()
        .replaceAll(RegExp(r'[\s\-/]+'), '_');
    if (clean.isEmpty) return fallback;
    if (clean == 'CLASS_9' ||
        clean == 'CLASS9' ||
        clean == '9TH' ||
        clean == '9' ||
        clean.contains('कक्षा_9') ||
        clean == 'FOUNDATION') {
      return StudyTrack.class9;
    }
    if (clean == 'CLASS_10' ||
        clean == 'CLASS10' ||
        clean == '10TH' ||
        clean == '10' ||
        clean.contains('कक्षा_10')) {
      return StudyTrack.class10;
    }
    if (clean == 'CLASS_11' ||
        clean == 'CLASS11' ||
        clean == '11TH' ||
        clean == '11' ||
        clean.contains('कक्षा_11')) {
      return StudyTrack.class11;
    }
    if (clean == 'CLASS_12' ||
        clean == 'CLASS12' ||
        clean == '12TH' ||
        clean == '12' ||
        clean.contains('कक्षा_12') ||
        clean == 'BOARD') {
      return StudyTrack.class12;
    }
    if (clean.contains('CUET') || clean == 'GAT') {
      return StudyTrack.cuet;
    }
    if (clean.contains('COMPET') ||
        clean.contains('JEE') ||
        clean.contains('NEET') ||
        clean.contains('NDA') ||
        clean.contains('SSC') ||
        clean.contains('GENERAL_PREP') ||
        clean.contains('प्रतियोग')) {
      return StudyTrack.competitive;
    }
    return fallback;
  }

  /// Resolves a user's active track from profile fields, falling back to
  /// legacy `grade` if `trackKey` / `track` / `selectedClass` are absent.
  static StudyTrack resolveFromProfile({
    String? trackKey,
    String? track,
    String? selectedClass,
    String? grade,
  }) {
    for (final candidate in [trackKey, track, selectedClass, grade]) {
      final raw = candidate?.trim() ?? '';
      if (raw.isEmpty || raw.toLowerCase() == 'student') continue;
      final normalized = normalize(raw, fallback: StudyTrack.class12);
      // Verify candidate wasn't an unknown fallback string before accepting.
      final upper = raw.toUpperCase();
      final isKnown = upper.contains('9') ||
          upper.contains('10') ||
          upper.contains('11') ||
          upper.contains('12') ||
          upper.contains('BOARD') ||
          upper.contains('CUET') ||
          upper.contains('GAT') ||
          upper.contains('COMPET') ||
          upper.contains('JEE') ||
          upper.contains('NEET') ||
          upper.contains('FOUNDATION') ||
          upper.contains('PREP') ||
          upper.contains('कक्षा') ||
          upper.contains('प्रतियोग');
      if (isKnown) return normalized;
    }
    return StudyTrack.class12;
  }

  /// Checks whether a Firestore test/resource/note document belongs to this
  /// track (preserving backward compatibility for legacy Class 12 & CUET docs).
  bool matchesDoc(Map<String, dynamic> data) {
    final explicitTrack =
        (data['trackKey'] ?? data['track'] ?? data['selectedClass'])?.toString();
    if (explicitTrack != null && explicitTrack.trim().isNotEmpty) {
      return normalize(explicitTrack) == this;
    }
    final legacyExam = (data['exam'] ?? data['examType'])?.toString();
    if (legacyExam != null && legacyExam.trim().isNotEmpty) {
      return normalize(legacyExam) == this;
    }
    // Legacy resources/tests with no track or exam default cleanly to Class 12.
    return this == StudyTrack.class12;
  }
}
