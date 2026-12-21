import 'package:flutter/material.dart';

/// Refined iOS-inspired color tokens designed for clarity, depth, and
/// restrained elegance across both light and dark appearances.
abstract final class AppColors {
  // Primary brand accents (Apple-inspired crisp blue, never neon)
  static const Color lightAccent = Color(0xFF0071E3);
  static const Color darkAccent = Color(0xFF2997FF);
  static const Color lightAccentSoft = Color(0xFFEAF3FF);
  static const Color darkAccentSoft = Color(0xFF152A42);

  // Light canvas & surfaces
  static const Color lightBackground = Color(0xFFF5F5F7);
  static const Color lightSurface = Color(0xFFFFFFFF);
  static const Color lightSurfaceElevated = Color(0xFFFAFAFC);
  static const Color lightSurfaceMuted = Color(0xFFECEEF2);
  static const Color lightTextPrimary = Color(0xFF111114);
  static const Color lightTextSecondary = Color(0xFF5E626E);
  static const Color lightTextTertiary = Color(0xFF8A8F9B);
  static const Color lightHairline = Color(0x14000000);

  // Dark canvas & surfaces
  static const Color darkBackground = Color(0xFF09090C);
  static const Color darkSurface = Color(0xFF141418);
  static const Color darkSurfaceElevated = Color(0xFF1C1C22);
  static const Color darkSurfaceMuted = Color(0xFF23232A);
  static const Color darkTextPrimary = Color(0xFFF5F5F7);
  static const Color darkTextSecondary = Color(0xFFA0A5B1);
  static const Color darkTextTertiary = Color(0xFF6E737E);
  static const Color darkHairline = Color(0x1FFFFFFF);

  // Semantic colors
  static const Color successLight = Color(0xFF1D8F52);
  static const Color successDark = Color(0xFF34C77B);
  static const Color warningLight = Color(0xFFC2720A);
  static const Color warningDark = Color(0xFFF5A623);
  static const Color errorLight = Color(0xFFD03030);
  static const Color errorDark = Color(0xFFFF5E5E);

  // Subject accents (harmonized, refined, high-legibility)
  static const Color physics = Color(0xFF0A66C2);
  static const Color chemistry = Color(0xFF0D9488);
  static const Color mathematics = Color(0xFF4F46E5);
  static const Color biology = Color(0xFF16A34A);
  static const Color hindi = Color(0xFFD97706);
  static const Color english = Color(0xFFBE3455);
}
