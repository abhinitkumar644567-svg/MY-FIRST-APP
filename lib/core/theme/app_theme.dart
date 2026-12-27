import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../constants/app_colors.dart';
import '../constants/app_constants.dart';

/// Custom theme extension delivering Liquid Glass material properties,
/// subtle ambient gradients, hairline borders, and tactile shadows.
@immutable
class NtpsGlassTheme extends ThemeExtension<NtpsGlassTheme> {
  const NtpsGlassTheme({
    required this.glassFill,
    required this.glassNavFill,
    required this.glassBorder,
    required this.glassHighlight,
    required this.glassShadow,
    required this.cardSurface,
    required this.cardMuted,
    required this.cardBorder,
    required this.cardShadow,
    required this.ambientGradient,
    required this.textSecondary,
    required this.textTertiary,
    required this.accentSoft,
    required this.success,
    required this.warning,
    required this.blurSigma,
  });

  final Color glassFill;
  final Color glassNavFill;
  final Color glassBorder;
  final Color glassHighlight;
  final Color glassShadow;
  final Color cardSurface;
  final Color cardMuted;
  final Color cardBorder;
  final Color cardShadow;
  final LinearGradient ambientGradient;
  final Color textSecondary;
  final Color textTertiary;
  final Color accentSoft;
  final Color success;
  final Color warning;
  final double blurSigma;

  static const light = NtpsGlassTheme(
    glassFill: Color(0xCCFFFFFF),
    glassNavFill: Color(0xBDFFFFFF),
    glassBorder: Color(0x99FFFFFF),
    glassHighlight: Color(0x40FFFFFF),
    glassShadow: Color(0x140D111A),
    cardSurface: AppColors.lightSurface,
    cardMuted: AppColors.lightSurfaceMuted,
    cardBorder: Color(0x10000000),
    cardShadow: Color(0x0A0E121B),
    ambientGradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [
        Color(0xFFF3F6FC),
        Color(0xFFF6F6F8),
        Color(0xFFF2F4F8),
      ],
      stops: [0.0, 0.52, 1.0],
    ),
    textSecondary: AppColors.lightTextSecondary,
    textTertiary: AppColors.lightTextTertiary,
    accentSoft: AppColors.lightAccentSoft,
    success: AppColors.successLight,
    warning: AppColors.warningLight,
    blurSigma: 26,
  );

  static const dark = NtpsGlassTheme(
    glassFill: Color(0xAA1B1B22),
    glassNavFill: Color(0xB818181F),
    glassBorder: Color(0x28FFFFFF),
    glassHighlight: Color(0x14FFFFFF),
    glassShadow: Color(0x55000000),
    cardSurface: AppColors.darkSurface,
    cardMuted: AppColors.darkSurfaceMuted,
    cardBorder: Color(0x18FFFFFF),
    cardShadow: Color(0x38000000),
    ambientGradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [
        Color(0xFF0C1018),
        Color(0xFF09090C),
        Color(0xFF0D0E14),
      ],
      stops: [0.0, 0.52, 1.0],
    ),
    textSecondary: AppColors.darkTextSecondary,
    textTertiary: AppColors.darkTextTertiary,
    accentSoft: AppColors.darkAccentSoft,
    success: AppColors.successDark,
    warning: AppColors.warningDark,
    blurSigma: 28,
  );

  @override
  NtpsGlassTheme copyWith({
    Color? glassFill,
    Color? glassNavFill,
    Color? glassBorder,
    Color? glassHighlight,
    Color? glassShadow,
    Color? cardSurface,
    Color? cardMuted,
    Color? cardBorder,
    Color? cardShadow,
    LinearGradient? ambientGradient,
    Color? textSecondary,
    Color? textTertiary,
    Color? accentSoft,
    Color? success,
    Color? warning,
    double? blurSigma,
  }) {
    return NtpsGlassTheme(
      glassFill: glassFill ?? this.glassFill,
      glassNavFill: glassNavFill ?? this.glassNavFill,
      glassBorder: glassBorder ?? this.glassBorder,
      glassHighlight: glassHighlight ?? this.glassHighlight,
      glassShadow: glassShadow ?? this.glassShadow,
      cardSurface: cardSurface ?? this.cardSurface,
      cardMuted: cardMuted ?? this.cardMuted,
      cardBorder: cardBorder ?? this.cardBorder,
      cardShadow: cardShadow ?? this.cardShadow,
      ambientGradient: ambientGradient ?? this.ambientGradient,
      textSecondary: textSecondary ?? this.textSecondary,
      textTertiary: textTertiary ?? this.textTertiary,
      accentSoft: accentSoft ?? this.accentSoft,
      success: success ?? this.success,
      warning: warning ?? this.warning,
      blurSigma: blurSigma ?? this.blurSigma,
    );
  }

  @override
  NtpsGlassTheme lerp(ThemeExtension<NtpsGlassTheme>? other, double t) {
    if (other is! NtpsGlassTheme) return this;
    return NtpsGlassTheme(
      glassFill: Color.lerp(glassFill, other.glassFill, t)!,
      glassNavFill: Color.lerp(glassNavFill, other.glassNavFill, t)!,
      glassBorder: Color.lerp(glassBorder, other.glassBorder, t)!,
      glassHighlight: Color.lerp(glassHighlight, other.glassHighlight, t)!,
      glassShadow: Color.lerp(glassShadow, other.glassShadow, t)!,
      cardSurface: Color.lerp(cardSurface, other.cardSurface, t)!,
      cardMuted: Color.lerp(cardMuted, other.cardMuted, t)!,
      cardBorder: Color.lerp(cardBorder, other.cardBorder, t)!,
      cardShadow: Color.lerp(cardShadow, other.cardShadow, t)!,
      ambientGradient:
          LinearGradient.lerp(ambientGradient, other.ambientGradient, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textTertiary: Color.lerp(textTertiary, other.textTertiary, t)!,
      accentSoft: Color.lerp(accentSoft, other.accentSoft, t)!,
      success: Color.lerp(success, other.success, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      blurSigma: glassFill.a == other.glassFill.a
          ? other.blurSigma
          : blurSigma + (other.blurSigma - blurSigma) * t,
    );
  }
}

extension NtpsThemeContext on BuildContext {
  NtpsGlassTheme get glass =>
      Theme.of(this).extension<NtpsGlassTheme>() ?? NtpsGlassTheme.light;

  ColorScheme get colors => Theme.of(this).colorScheme;

  TextTheme get textStyles => Theme.of(this).textTheme;

  bool get isDark => Theme.of(this).brightness == Brightness.dark;
}

abstract final class AppTheme {
  static const String devanagariFontFamily = 'NotoSansDevanagari';
  static const List<String> _englishFallback = [devanagariFontFamily];
  static const List<String> _hindiFallback = ['Roboto', 'sans-serif'];

  static ThemeData? _lightEn;
  static ThemeData? _lightHi;
  static ThemeData? _darkEn;
  static ThemeData? _darkHi;

  static ThemeData light({bool isHindi = false}) => isHindi
      ? (_lightHi ??= _buildTheme(Brightness.light, isHindi: true))
      : (_lightEn ??= _buildTheme(Brightness.light, isHindi: false));

  static ThemeData dark({bool isHindi = false}) => isHindi
      ? (_darkHi ??= _buildTheme(Brightness.dark, isHindi: true))
      : (_darkEn ??= _buildTheme(Brightness.dark, isHindi: false));

  static ThemeData _buildTheme(Brightness brightness, {bool isHindi = false}) {
    final isDark = brightness == Brightness.dark;
    final accent = isDark ? AppColors.darkAccent : AppColors.lightAccent;
    final background =
        isDark ? AppColors.darkBackground : AppColors.lightBackground;
    final surface = isDark ? AppColors.darkSurface : AppColors.lightSurface;
    final textPrimary =
        isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary;
    final textSecondary =
        isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary;
    final error = isDark ? AppColors.errorDark : AppColors.errorLight;
    final hairline = isDark ? AppColors.darkHairline : AppColors.lightHairline;
    final glassExt = isDark ? NtpsGlassTheme.dark : NtpsGlassTheme.light;

    final colorScheme = ColorScheme(
      brightness: brightness,
      primary: accent,
      onPrimary: Colors.white,
      primaryContainer: glassExt.accentSoft,
      onPrimaryContainer: isDark ? AppColors.darkAccent : AppColors.lightAccent,
      secondary: isDark ? const Color(0xFF8E93A1) : const Color(0xFF4B5563),
      onSecondary: Colors.white,
      surface: surface,
      onSurface: textPrimary,
      onSurfaceVariant: textSecondary,
      error: error,
      onError: Colors.white,
      outline: hairline,
      outlineVariant: isDark
          ? const Color(0x14FFFFFF)
          : const Color(0x0D000000),
      surfaceContainerLowest: background,
      surfaceContainerLow:
          isDark ? const Color(0xFF111115) : const Color(0xFFFAFAFC),
      surfaceContainer: surface,
      surfaceContainerHigh:
          isDark ? AppColors.darkSurfaceElevated : const Color(0xFFF0F1F5),
      surfaceContainerHighest:
          isDark ? AppColors.darkSurfaceMuted : AppColors.lightSurfaceMuted,
    );

    final baseText =
        isDark ? Typography.whiteMountainView : Typography.blackMountainView;
    final activeFont = isHindi ? devanagariFontFamily : null;
    final fallbackFonts = isHindi ? _hindiFallback : _englishFallback;
    // Negative letterSpacing breaks Devanagari shirorekha/matra ligatures, so
    // tracking is relaxed to 0.0 and line-height expanded to 1.35-1.46 in Hindi.
    double track(double enTracking) => isHindi ? 0.0 : enTracking;
    double lineHeight(double enHeight, double hiHeight) =>
        isHindi ? hiHeight : enHeight;

    final textTheme = baseText.copyWith(
      displayLarge: TextStyle(
        fontFamily: activeFont,
        fontFamilyFallback: fallbackFonts,
        fontSize: 34,
        fontWeight: FontWeight.w700,
        letterSpacing: track(-0.9),
        height: lineHeight(1.12, 1.35),
        color: textPrimary,
      ),
      displayMedium: TextStyle(
        fontFamily: activeFont,
        fontFamilyFallback: fallbackFonts,
        fontSize: 28,
        fontWeight: FontWeight.w700,
        letterSpacing: track(-0.7),
        height: lineHeight(1.15, 1.36),
        color: textPrimary,
      ),
      headlineMedium: TextStyle(
        fontFamily: activeFont,
        fontFamilyFallback: fallbackFonts,
        fontSize: 22,
        fontWeight: FontWeight.w700,
        letterSpacing: track(-0.45),
        height: lineHeight(1.2, 1.38),
        color: textPrimary,
      ),
      titleLarge: TextStyle(
        fontFamily: activeFont,
        fontFamilyFallback: fallbackFonts,
        fontSize: 18,
        fontWeight: FontWeight.w600,
        letterSpacing: track(-0.3),
        height: lineHeight(1.25, 1.38),
        color: textPrimary,
      ),
      titleMedium: TextStyle(
        fontFamily: activeFont,
        fontFamilyFallback: fallbackFonts,
        fontSize: 16,
        fontWeight: FontWeight.w600,
        letterSpacing: track(-0.2),
        height: lineHeight(1.3, 1.4),
        color: textPrimary,
      ),
      titleSmall: TextStyle(
        fontFamily: activeFont,
        fontFamilyFallback: fallbackFonts,
        fontSize: 14,
        fontWeight: FontWeight.w600,
        letterSpacing: track(-0.1),
        height: lineHeight(1.3, 1.4),
        color: textPrimary,
      ),
      bodyLarge: TextStyle(
        fontFamily: activeFont,
        fontFamilyFallback: fallbackFonts,
        fontSize: 15,
        fontWeight: FontWeight.w400,
        letterSpacing: track(-0.1),
        height: lineHeight(1.45, 1.45),
        color: textPrimary,
      ),
      bodyMedium: TextStyle(
        fontFamily: activeFont,
        fontFamilyFallback: fallbackFonts,
        fontSize: 14,
        fontWeight: FontWeight.w400,
        letterSpacing: track(-0.05),
        height: lineHeight(1.42, 1.45),
        color: textSecondary,
      ),
      bodySmall: TextStyle(
        fontFamily: activeFont,
        fontFamilyFallback: fallbackFonts,
        fontSize: 12.5,
        fontWeight: FontWeight.w400,
        height: lineHeight(1.35, 1.42),
        color: textSecondary,
      ),
      labelLarge: TextStyle(
        fontFamily: activeFont,
        fontFamilyFallback: fallbackFonts,
        fontSize: 15,
        fontWeight: FontWeight.w600,
        letterSpacing: track(-0.15),
        height: lineHeight(1.25, 1.38),
        color: textPrimary,
      ),
      labelMedium: TextStyle(
        fontFamily: activeFont,
        fontFamilyFallback: fallbackFonts,
        fontSize: 12,
        fontWeight: FontWeight.w600,
        letterSpacing: track(0.1),
        height: lineHeight(1.25, 1.38),
        color: textSecondary,
      ),
      labelSmall: TextStyle(
        fontFamily: activeFont,
        fontFamilyFallback: fallbackFonts,
        fontSize: 11,
        fontWeight: FontWeight.w500,
        letterSpacing: track(0.05),
        height: lineHeight(1.25, 1.38),
        color: glassExt.textTertiary,
      ),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      fontFamily: activeFont,
      fontFamilyFallback: fallbackFonts,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: background,
      textTheme: textTheme,
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: CupertinoPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
        },
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        foregroundColor: textPrimary,
        titleTextStyle: textTheme.titleLarge,
        systemOverlayStyle:
            isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      ),
      dividerTheme: DividerThemeData(
        color: hairline,
        thickness: 0.8,
        space: 1,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: isDark
            ? const Color(0xFF1A1A21)
            : const Color(0xFFF1F2F6),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        hintStyle: TextStyle(
          fontSize: 14.5,
          color: glassExt.textTertiary,
          fontWeight: FontWeight.w400,
        ),
        labelStyle: TextStyle(
          fontSize: 14,
          color: textSecondary,
        ),
        errorStyle: TextStyle(
          fontSize: 12,
          color: error,
          fontWeight: FontWeight.w500,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppConstants.inputRadius),
          borderSide: BorderSide(color: glassExt.cardBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppConstants.inputRadius),
          borderSide: BorderSide(color: glassExt.cardBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppConstants.inputRadius),
          borderSide: BorderSide(color: accent, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppConstants.inputRadius),
          borderSide: BorderSide(color: error, width: 1.2),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppConstants.inputRadius),
          borderSide: BorderSide(color: error, width: 1.5),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        elevation: 0,
        backgroundColor:
            isDark ? const Color(0xFF26262F) : const Color(0xFF1B1C22),
        contentTextStyle: const TextStyle(
          color: Colors.white,
          fontSize: 13.5,
          fontWeight: FontWeight.w500,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        showDragHandle: true,
        dragHandleColor: isDark
            ? const Color(0x40FFFFFF)
            : const Color(0x28000000),
      ),
      extensions: [glassExt],
    );
  }
}
