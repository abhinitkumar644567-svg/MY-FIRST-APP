import 'package:flutter/cupertino.dart';

import 'app_colors.dart';

/// Immutable curriculum subject definition with consistent icon & accent.
class SubjectDefinition {
  const SubjectDefinition({
    required this.id,
    required this.name,
    required this.shortLabel,
    required this.tagline,
    required this.icon,
    required this.accentColor,
    required this.totalChapters,
    required this.focusAreas,
  });

  final String id;
  final String name;
  final String shortLabel;
  final String tagline;
  final IconData icon;
  final Color accentColor;
  final int totalChapters;
  final List<String> focusAreas;
}

abstract final class AppSubjects {
  static const List<SubjectDefinition> all = [
    SubjectDefinition(
      id: 'physics',
      name: 'Physics',
      shortLabel: 'PHY',
      tagline: 'Mechanics, optics & electromagnetism',
      icon: CupertinoIcons.scope,
      accentColor: AppColors.physics,
      totalChapters: 14,
      focusAreas: [
        'Kinematics & Laws of Motion',
        'Work, Energy & Rotational Dynamics',
        'Electrostatics & Current Electricity',
        'Optics & Modern Physics',
      ],
    ),
    SubjectDefinition(
      id: 'chemistry',
      name: 'Chemistry',
      shortLabel: 'CHM',
      tagline: 'Physical, organic & inorganic foundations',
      icon: CupertinoIcons.lab_flask,
      accentColor: AppColors.chemistry,
      totalChapters: 16,
      focusAreas: [
        'Atomic Structure & Bonding',
        'Thermodynamics & Equilibrium',
        'Hydrocarbons & Functional Groups',
        'Coordination Compounds',
      ],
    ),
    SubjectDefinition(
      id: 'mathematics',
      name: 'Mathematics',
      shortLabel: 'MTH',
      tagline: 'Calculus, algebra, vectors & probability',
      icon: CupertinoIcons.function,
      accentColor: AppColors.mathematics,
      totalChapters: 15,
      focusAreas: [
        'Sets, Relations & Functions',
        'Matrices & Determinants',
        'Differential & Integral Calculus',
        'Vectors, 3D Geometry & Probability',
      ],
    ),
    SubjectDefinition(
      id: 'biology',
      name: 'Biology',
      shortLabel: 'BIO',
      tagline: 'Cells, genetics & human physiology',
      icon: CupertinoIcons.leaf_arrow_circlepath,
      accentColor: AppColors.biology,
      totalChapters: 13,
      focusAreas: [
        'Cell Structure & Biomolecules',
        'Plant & Human Physiology',
        'Genetics & Molecular Basis',
        'Ecology & Biotechnology',
      ],
    ),
    SubjectDefinition(
      id: 'hindi',
      name: 'Hindi',
      shortLabel: 'HIN',
      tagline: 'Sahitya, vyakaran & composition',
      icon: CupertinoIcons.book_fill,
      accentColor: AppColors.hindi,
      totalChapters: 10,
      focusAreas: [
        'Gadya & Padya Sahitya',
        'Vyakaran & Alankar',
        'Unseen Passages',
        'Formal Letters & Essays',
      ],
    ),
    SubjectDefinition(
      id: 'english',
      name: 'English',
      shortLabel: 'ENG',
      tagline: 'Literature, grammar & writing craft',
      icon: CupertinoIcons.textformat,
      accentColor: AppColors.english,
      totalChapters: 11,
      focusAreas: [
        'Prose & Poetry Analysis',
        'Reading Comprehension',
        'Grammar & Synthesis',
        'Analytical Writing',
      ],
    ),
  ];

  static SubjectDefinition byId(String id) {
    final normalized = id.trim().toLowerCase();
    return all.firstWhere(
      (s) => s.id == normalized || s.name.toLowerCase() == normalized,
      orElse: () => all.first,
    );
  }
}
