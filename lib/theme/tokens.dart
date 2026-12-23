import 'package:flutter/material.dart';

import '../core/models/models.dart';

/// Celestial Observatory design tokens — zero hardcoded hexes outside this file.
class ObservatoryColors extends ThemeExtension<ObservatoryColors> {
  const ObservatoryColors({
    required this.canvas,
    required this.surface,
    required this.surfaceElevated,
    required this.surfaceHover,
    required this.hairline,
    required this.hairlineStrong,
    required this.ink,
    required this.inkMuted,
    required this.accent,
    required this.accentSoft,
    required this.solarGold,
    required this.critical,
    required this.high,
    required this.medium,
    required this.calm,
    required this.skyTop,
    required this.skyBottom,
  });

  final Color canvas;
  final Color surface;
  final Color surfaceElevated;
  final Color surfaceHover;
  final Color hairline;
  final Color hairlineStrong;
  final Color ink;
  final Color inkMuted;
  final Color accent;
  final Color accentSoft;
  final Color solarGold;
  final Color critical;
  final Color high;
  final Color medium;
  final Color calm;
  final Color skyTop;
  final Color skyBottom;

  static const solarDawn = ObservatoryColors(
    canvas: Color(0xFFF6F7FB),
    surface: Color(0xFFFFFFFF),
    surfaceElevated: Color(0xFFFFFFFF),
    surfaceHover: Color(0xFFF0F3FA),
    hairline: Color(0xFFE2E7F2),
    hairlineStrong: Color(0xFFCBD4E6),
    ink: Color(0xFF0E1525),
    inkMuted: Color(0xFF52607A),
    accent: Color(0xFF1E4ED8),
    accentSoft: Color(0x141E4ED8),
    solarGold: Color(0xFFF59E0B),
    critical: Color(0xFFDC2626),
    high: Color(0xFFD97706),
    medium: Color(0xFF2563EB),
    calm: Color(0xFF059669),
    skyTop: Color(0xFFEDF4FF),
    skyBottom: Color(0xFFFFF8EB),
  );

  static const obsidianNight = ObservatoryColors(
    canvas: Color(0xFF070B14),
    surface: Color(0xFF0F1626),
    surfaceElevated: Color(0xFF151F35),
    surfaceHover: Color(0xFF1B2742),
    hairline: Color(0xFF1D2A44),
    hairlineStrong: Color(0xFF2C3E61),
    ink: Color(0xFFF1F5F9),
    inkMuted: Color(0xFF8FA1BD),
    accent: Color(0xFF60A5FA),
    accentSoft: Color(0x1F60A5FA),
    solarGold: Color(0xFFFBBF24),
    critical: Color(0xFFF87171),
    high: Color(0xFFFBBF24),
    medium: Color(0xFF60A5FA),
    calm: Color(0xFF34D399),
    skyTop: Color(0xFF060A15),
    skyBottom: Color(0xFF101B36),
  );

  static const pitchBlack = ObservatoryColors(
    canvas: Color(0xFF000000),
    surface: Color(0xFF090C12),
    surfaceElevated: Color(0xFF111622),
    surfaceHover: Color(0xFF171E2E),
    hairline: Color(0xFF1B2333),
    hairlineStrong: Color(0xFF2B364D),
    ink: Color(0xFFF8FAFC),
    inkMuted: Color(0xFF8A99B3),
    accent: Color(0xFF60A5FA),
    accentSoft: Color(0x1F60A5FA),
    solarGold: Color(0xFFFBBF24),
    critical: Color(0xFFF87171),
    high: Color(0xFFFBBF24),
    medium: Color(0xFF60A5FA),
    calm: Color(0xFF34D399),
    skyTop: Color(0xFF000000),
    skyBottom: Color(0xFF080D1A),
  );

  static ObservatoryColors forMode(AppThemeMode mode) => switch (mode) {
    AppThemeMode.solarDawn => solarDawn,
    AppThemeMode.obsidianNight => obsidianNight,
    AppThemeMode.pitchBlack => pitchBlack,
  };

  Color urgencyColor(UrgencyLevel level) => switch (level) {
    UrgencyLevel.critical => critical,
    UrgencyLevel.high => high,
    UrgencyLevel.medium => medium,
    UrgencyLevel.upcoming => calm,
    UrgencyLevel.past => inkMuted,
  };

  @override
  ObservatoryColors copyWith({
    Color? canvas,
    Color? surface,
    Color? surfaceElevated,
    Color? surfaceHover,
    Color? hairline,
    Color? hairlineStrong,
    Color? ink,
    Color? inkMuted,
    Color? accent,
    Color? accentSoft,
    Color? solarGold,
    Color? critical,
    Color? high,
    Color? medium,
    Color? calm,
    Color? skyTop,
    Color? skyBottom,
  }) => ObservatoryColors(
    canvas: canvas ?? this.canvas,
    surface: surface ?? this.surface,
    surfaceElevated: surfaceElevated ?? this.surfaceElevated,
    surfaceHover: surfaceHover ?? this.surfaceHover,
    hairline: hairline ?? this.hairline,
    hairlineStrong: hairlineStrong ?? this.hairlineStrong,
    ink: ink ?? this.ink,
    inkMuted: inkMuted ?? this.inkMuted,
    accent: accent ?? this.accent,
    accentSoft: accentSoft ?? this.accentSoft,
    solarGold: solarGold ?? this.solarGold,
    critical: critical ?? this.critical,
    high: high ?? this.high,
    medium: medium ?? this.medium,
    calm: calm ?? this.calm,
    skyTop: skyTop ?? this.skyTop,
    skyBottom: skyBottom ?? this.skyBottom,
  );

  @override
  ObservatoryColors lerp(ThemeExtension<ObservatoryColors>? other, double t) {
    if (other is! ObservatoryColors) return this;
    return ObservatoryColors(
      canvas: Color.lerp(canvas, other.canvas, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceElevated: Color.lerp(surfaceElevated, other.surfaceElevated, t)!,
      surfaceHover: Color.lerp(surfaceHover, other.surfaceHover, t)!,
      hairline: Color.lerp(hairline, other.hairline, t)!,
      hairlineStrong: Color.lerp(hairlineStrong, other.hairlineStrong, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      inkMuted: Color.lerp(inkMuted, other.inkMuted, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accentSoft: Color.lerp(accentSoft, other.accentSoft, t)!,
      solarGold: Color.lerp(solarGold, other.solarGold, t)!,
      critical: Color.lerp(critical, other.critical, t)!,
      high: Color.lerp(high, other.high, t)!,
      medium: Color.lerp(medium, other.medium, t)!,
      calm: Color.lerp(calm, other.calm, t)!,
      skyTop: Color.lerp(skyTop, other.skyTop, t)!,
      skyBottom: Color.lerp(skyBottom, other.skyBottom, t)!,
    );
  }
}

ThemeData buildObservatoryTheme(AppThemeMode mode) {
  final c = ObservatoryColors.forMode(mode);
  final brightness = mode.isDark ? Brightness.dark : Brightness.light;
  final scheme = ColorScheme(
    brightness: brightness,
    primary: c.accent,
    onPrimary: mode.isDark ? const Color(0xFF071021) : Colors.white,
    secondary: c.accent,
    onSecondary: mode.isDark ? const Color(0xFF071021) : Colors.white,
    secondaryContainer: c.accentSoft,
    onSecondaryContainer: c.accent,
    error: c.critical,
    onError: Colors.white,
    surface: c.surface,
    onSurface: c.ink,
    outline: c.hairline,
    outlineVariant: c.hairlineStrong,
    surfaceContainerHighest: c.surfaceElevated,
  );

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: c.canvas,
    dividerColor: c.hairline,
    extensions: [c],
    textTheme: TextTheme(
      headlineSmall: TextStyle(
        fontSize: 22,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.35,
        color: c.ink,
      ),
      titleMedium: TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.15,
        color: c.ink,
      ),
      bodyMedium: TextStyle(
        fontSize: 14,
        height: 1.45,
        color: c.ink,
      ),
      bodySmall: TextStyle(
        fontSize: 12.5,
        height: 1.4,
        color: c.inkMuted,
      ),
      labelMedium: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w500,
        color: c.inkMuted,
      ),
    ),
    cardTheme: CardThemeData(
      color: c.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: c.hairline, width: 1),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.surfaceElevated,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: c.hairline),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: c.hairline),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: c.accent, width: 1.6),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        elevation: 0,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        side: BorderSide(color: c.hairlineStrong),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: c.surface,
      selectedColor: c.accentSoft,
      checkmarkColor: c.accent,
      side: BorderSide(color: c.hairlineStrong),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      labelStyle: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: c.ink),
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
      backgroundColor: c.surface,
      indicatorColor: c.accentSoft,
      iconTheme: WidgetStateProperty.resolveWith(
        (s) => IconThemeData(
          color: s.contains(WidgetState.selected) ? c.accent : c.inkMuted,
        ),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (s) => TextStyle(
          fontSize: 12,
          fontWeight:
              s.contains(WidgetState.selected) ? FontWeight.w600 : FontWeight.w500,
          color: s.contains(WidgetState.selected) ? c.ink : c.inkMuted,
        ),
      ),
    ),
  );
}

extension ObservatoryThemeX on BuildContext {
  ObservatoryColors get obs =>
      Theme.of(this).extension<ObservatoryColors>() ??
      ObservatoryColors.obsidianNight;
}

Color parseHexColor(String hex, {Color fallback = const Color(0xFF2563EB)}) {
  final clean = hex.replaceFirst('#', '').trim();
  if (clean.length == 6) {
    final val = int.tryParse('FF$clean', radix: 16);
    if (val != null) return Color(val);
  }
  return fallback;
}
