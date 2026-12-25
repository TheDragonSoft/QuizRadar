import 'package:flutter/material.dart';

import '../core/models/models.dart';
import 'color_tokens.dart';
import 'spacing_tokens.dart';
import 'typography_tokens.dart';

ThemeData buildObservatoryTheme(AppThemeMode mode) {
  final c = ObservatoryColors.forMode(mode);
  final brightness = mode.isDark ? Brightness.dark : Brightness.light;
  final scheme = ColorScheme(
    brightness: brightness,
    primary: c.accent,
    onPrimary: mode.isDark ? const Color(0xFF061021) : Colors.white,
    secondary: c.accent,
    onSecondary: mode.isDark ? const Color(0xFF061021) : Colors.white,
    secondaryContainer: c.accentSoft,
    onSecondaryContainer: c.accent,
    error: c.critical,
    onError: mode.isDark ? const Color(0xFF1F0709) : Colors.white,
    surface: c.surface,
    onSurface: c.ink,
    outline: c.hairline,
    outlineVariant: c.hairlineStrong,
    surfaceContainerHighest: c.surfaceElevated,
  );

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    fontFamily: ObservatoryType.sansFamily,
    colorScheme: scheme,
    scaffoldBackgroundColor: c.canvas,
    dividerColor: c.hairline,
    extensions: [c],
    textTheme: TextTheme(
      headlineSmall: TextStyle(
        fontFamily: ObservatoryType.displayFamily,
        fontSize: 24,
        fontWeight: FontWeight.w700,
        height: 1.18,
        letterSpacing: -0.45,
        color: c.ink,
      ),
      titleLarge: TextStyle(
        fontFamily: ObservatoryType.displayFamily,
        fontSize: 18,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.25,
        color: c.ink,
      ),
      titleMedium: TextStyle(
        fontFamily: ObservatoryType.sansFamily,
        fontSize: 16,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.2,
        color: c.ink,
      ),
      bodyMedium: TextStyle(
        fontFamily: ObservatoryType.sansFamily,
        fontSize: 13.5,
        height: 1.45,
        color: c.ink,
      ),
      bodySmall: TextStyle(
        fontFamily: ObservatoryType.sansFamily,
        fontSize: 12,
        height: 1.4,
        color: c.inkMuted,
      ),
      labelMedium: TextStyle(
        fontFamily: ObservatoryType.sansFamily,
        fontSize: 12,
        fontWeight: FontWeight.w500,
        color: c.inkMuted,
      ),
      labelLarge: const TextStyle(
        fontFamily: ObservatoryType.sansFamily,
        fontSize: 13,
        fontWeight: FontWeight.w600,
      ),
    ),
    cardTheme: CardThemeData(
      color: c.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: ObservatoryRadius.card,
        side: BorderSide(color: c.hairline, width: 1),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: c.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: ObservatoryRadius.sheet,
        side: BorderSide(color: c.hairline, width: 1),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.surfaceElevated,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: ObservatoryRadius.chip,
        borderSide: BorderSide(color: c.hairline),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: ObservatoryRadius.chip,
        borderSide: BorderSide(color: c.hairline),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: ObservatoryRadius.chip,
        borderSide: BorderSide(color: c.accent, width: 2),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: ObservatoryRadius.chip,
        borderSide: BorderSide(color: c.critical, width: 1.2),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: ObservatoryRadius.chip,
        borderSide: BorderSide(color: c.critical, width: 2),
      ),
      errorStyle: TextStyle(fontSize: 12, color: c.critical, height: 1.3),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
        disabledBackgroundColor: c.surfaceHover,
        disabledForegroundColor: c.inkMuted,
        elevation: 0,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        shape: const RoundedRectangleBorder(borderRadius: ObservatoryRadius.chip),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        disabledForegroundColor: c.inkMuted,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        side: BorderSide(color: c.hairlineStrong),
        shape: const RoundedRectangleBorder(borderRadius: ObservatoryRadius.chip),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: c.surface,
      selectedColor: c.accentSoft,
      checkmarkColor: c.accent,
      side: BorderSide(color: c.hairlineStrong),
      shape: const RoundedRectangleBorder(borderRadius: ObservatoryRadius.chip),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? c.accentSoft : c.surface,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? c.accent : c.inkMuted,
        ),
        side: WidgetStatePropertyAll(BorderSide(color: c.hairlineStrong)),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: c.rail,
      indicatorColor: c.accentSoft,
      iconTheme: WidgetStateProperty.resolveWith(
        (s) => IconThemeData(
          color: s.contains(WidgetState.selected) ? c.accent : c.inkMuted,
        ),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (s) => TextStyle(
          fontFamily: ObservatoryType.sansFamily,
          fontSize: 12,
          fontWeight:
              s.contains(WidgetState.selected) ? FontWeight.w600 : FontWeight.w500,
          color: s.contains(WidgetState.selected) ? c.ink : c.inkMuted,
        ),
      ),
    ),
  );
}
