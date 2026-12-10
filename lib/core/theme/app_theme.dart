import 'package:flutter/material.dart';

class AppColors {
  AppColors._();

  static const csunRed = Color(0xFFD22030);
  static const csunRedDark = Color(0xFFA71927);
  static const charcoal = Color(0xFF252525);
  static const ink = Color(0xFF27313B);
  static const muted = Color(0xFF66727F);
  static const background = Color(0xFFF5F6F8);
  static const border = Color(0xFFDDE1E6);
  static const success = Color(0xFF247A4A);
  static const warning = Color(0xFF9B6800);
  static const softActionBackground = Color(0xFFF0EAEB);
  static const softActionForeground = Color(0xFFA35F63);
}

/// Semantic colors for the custom cards and panels that sit outside Material's
/// standard component defaults. The CSUN logo and QR backgrounds stay fixed.
class AppPalette {
  const AppPalette._(this.isDark);

  final bool isDark;

  static AppPalette of(BuildContext context) =>
      AppPalette._(Theme.of(context).brightness == Brightness.dark);

  Color get background =>
      isDark ? const Color(0xFF15171C) : AppColors.background;
  Color get surface => isDark ? const Color(0xFF20232B) : Colors.white;
  Color get panel => isDark ? const Color(0xFF242830) : const Color(0xFFFCFCFD);
  Color get ink => isDark ? const Color(0xFFF2F2F5) : AppColors.ink;
  Color get muted => isDark ? const Color(0xFFB5BCC8) : AppColors.muted;
  Color get border => isDark ? const Color(0xFF414752) : AppColors.border;
  Color get accent => isDark ? const Color(0xFFFF8993) : AppColors.csunRed;
  Color get success => isDark ? const Color(0xFF88D6AA) : AppColors.success;
  Color get warning => isDark ? const Color(0xFFFFC677) : AppColors.warning;
  Color get info => isDark ? const Color(0xFF8DC7FC) : const Color(0xFF1565C0);
  Color get softActionBackground =>
      isDark ? const Color(0xFF442D33) : AppColors.softActionBackground;
  Color get softActionForeground =>
      isDark ? const Color(0xFFFFB9BF) : AppColors.softActionForeground;

  Color neutral(Color light) => isDark ? const Color(0xFF2A2F38) : light;
  Color attention(Color light) => isDark ? const Color(0xFF35262E) : light;
}

class AppTheme {
  AppTheme._();

  static final lightTheme = _build(Brightness.light);
  static final darkTheme = _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final palette = AppPalette._(brightness == Brightness.dark);
    final colorScheme =
        ColorScheme.fromSeed(
          seedColor: AppColors.csunRed,
          brightness: brightness,
          surface: palette.surface,
        ).copyWith(
          onSurface: palette.ink,
          onSurfaceVariant: palette.muted,
          outlineVariant: palette.border,
          surfaceContainer: palette.panel,
        );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: palette.background,
      dividerColor: palette.border,
      appBarTheme: AppBarThemeData(
        backgroundColor: palette.surface,
        foregroundColor: palette.ink,
        surfaceTintColor: Colors.transparent,
      ),
      cardTheme: CardThemeData(
        color: palette.surface,
        surfaceTintColor: Colors.transparent,
      ),
      dialogTheme: DialogThemeData(backgroundColor: palette.panel),
      popupMenuTheme: PopupMenuThemeData(color: palette.surface),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: palette.surface,
      ),
      textTheme: TextTheme(
        headlineMedium: TextStyle(
          color: palette.ink,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.5,
        ),
        titleLarge: TextStyle(color: palette.ink, fontWeight: FontWeight.w700),
        titleMedium: TextStyle(color: palette.ink, fontWeight: FontWeight.w600),
        bodyMedium: TextStyle(color: palette.ink),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: palette.surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: palette.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: palette.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: palette.accent, width: 2),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.csunRed,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
        ),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        side: BorderSide(color: palette.border),
      ),
    );
  }
}
