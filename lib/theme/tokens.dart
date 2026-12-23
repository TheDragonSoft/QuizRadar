import 'package:flutter/material.dart';

import '../core/models/models.dart';

/// Celestial Observatory typography constants (self-hosted offline in assets/fonts).
class ObservatoryType {
  static const String displayFamily = 'PlusJakartaSans';
  static const String sansFamily = 'PlusJakartaSans';
  static const String monoFamily = 'JetBrainsMono';

  static TextStyle display(
    BuildContext context, {
    double size = 26,
    FontWeight weight = FontWeight.w700,
    Color? color,
    bool italic = false,
  }) => TextStyle(
    fontFamily: displayFamily,
    fontSize: size,
    fontWeight: weight,
    height: 1.18,
    letterSpacing: -0.45,
    fontStyle: italic ? FontStyle.italic : FontStyle.normal,
    color: color ?? context.obs.ink,
  );

  static TextStyle mono(
    BuildContext context, {
    double size = 12.5,
    FontWeight weight = FontWeight.w500,
    Color? color,
  }) => TextStyle(
    fontFamily: monoFamily,
    fontSize: size,
    fontWeight: weight,
    color: color ?? context.obs.inkMuted,
    fontFeatures: const [FontFeature.tabularFigures()],
  );
}

/// Celestial Observatory design tokens — zero hardcoded hexes outside this file.
class ObservatoryColors extends ThemeExtension<ObservatoryColors> {
  const ObservatoryColors({
    required this.canvas,
    required this.rail,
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
  final Color rail;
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
    canvas: Color(0xFFF8F6F0),
    rail: Color(0xFFF2EFE7),
    surface: Color(0xFFFFFFFF),
    surfaceElevated: Color(0xFFF6F3EB),
    surfaceHover: Color(0xFFEDE8DC),
    hairline: Color(0xFFE4DFD2),
    hairlineStrong: Color(0xFFCEC7B6),
    ink: Color(0xFF141923),
    inkMuted: Color(0xFF5A6475),
    accent: Color(0xFF1D4ED8),
    accentSoft: Color(0x141D4ED8),
    solarGold: Color(0xFFB45309),
    critical: Color(0xFFB91C1C),
    high: Color(0xFFB45309),
    medium: Color(0xFF1D4ED8),
    calm: Color(0xFF047857),
    skyTop: Color(0xFFFDF8EC),
    skyBottom: Color(0xFFF3EFE6),
  );

  static const obsidianNight = ObservatoryColors(
    canvas: Color(0xFF060A13),
    rail: Color(0xFF0A101E),
    surface: Color(0xFF0D1424),
    surfaceElevated: Color(0xFF131D33),
    surfaceHover: Color(0xFF192642),
    hairline: Color(0xFF1C2942),
    hairlineStrong: Color(0xFF2B3E63),
    ink: Color(0xFFF1F5FB),
    inkMuted: Color(0xFF8A9CB8),
    accent: Color(0xFF60A5FA),
    accentSoft: Color(0x1F60A5FA),
    solarGold: Color(0xFFFBBF24),
    critical: Color(0xFFF87171),
    high: Color(0xFFFBBF24),
    medium: Color(0xFF60A5FA),
    calm: Color(0xFF34D399),
    skyTop: Color(0xFF050914),
    skyBottom: Color(0xFF0E1A35),
  );

  static const pitchBlack = ObservatoryColors(
    canvas: Color(0xFF000000),
    rail: Color(0xFF05070C),
    surface: Color(0xFF090C13),
    surfaceElevated: Color(0xFF101623),
    surfaceHover: Color(0xFF171F30),
    hairline: Color(0xFF1A2233),
    hairlineStrong: Color(0xFF2B3750),
    ink: Color(0xFFF8FAFC),
    inkMuted: Color(0xFF8898B3),
    accent: Color(0xFF60A5FA),
    accentSoft: Color(0x1F60A5FA),
    solarGold: Color(0xFFFBBF24),
    critical: Color(0xFFF87171),
    high: Color(0xFFFBBF24),
    medium: Color(0xFF60A5FA),
    calm: Color(0xFF34D399),
    skyTop: Color(0xFF000000),
    skyBottom: Color(0xFF070C1A),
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
    Color? rail,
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
    rail: rail ?? this.rail,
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
      rail: Color.lerp(rail, other.rail, t)!,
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
        letterSpacing: -0.4,
        color: c.ink,
      ),
      titleMedium: TextStyle(
        fontFamily: ObservatoryType.sansFamily,
        fontSize: 15,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.15,
        color: c.ink,
      ),
      bodyMedium: TextStyle(
        fontFamily: ObservatoryType.sansFamily,
        fontSize: 14,
        height: 1.45,
        color: c.ink,
      ),
      bodySmall: TextStyle(
        fontFamily: ObservatoryType.sansFamily,
        fontSize: 12.5,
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
        borderSide: BorderSide(color: c.accent, width: 1.5),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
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

extension ObservatoryThemeX on BuildContext {
  ObservatoryColors get obs =>
      Theme.of(this).extension<ObservatoryColors>() ??
      ObservatoryColors.obsidianNight;
}

/// Curated, accessible Celestial Observatory subject palette (works across
/// Solar Dawn, Obsidian Night, and Pitch Black).
const List<String> kCourseColorPalette = [
  '#2563EB', // Cobalt
  '#7C3AED', // Violet
  '#059669', // Emerald
  '#D97706', // Amber
  '#E11D48', // Rose
  '#0891B2', // Cyan
  '#4F46E5', // Indigo
  '#EA580C', // Burnt Orange
  '#0D9488', // Teal
  '#C026D3', // Fuchsia
];

const String kDefaultCourseColorHex = '#2563EB';

/// Assigns distinct palette colors to courses whenever multiple courses share
/// the default `#2563EB` (e.g., after Moodle sync or OCR import) while
/// preserving any non-default custom color a user explicitly chose.
List<Course> assignDistinctCourseColors(List<Course> courses) {
  if (courses.length <= 1) return courses;

  final defaultCount = courses
      .where((c) => c.colorHex.trim().toUpperCase() == kDefaultCourseColorHex)
      .length;
  if (defaultCount <= 1) return courses;

  // Preserve custom colors first; deterministically assign unused palette hues
  // to courses still on the default blue.
  final used = <String>{
    for (final c in courses)
      if (c.colorHex.trim().toUpperCase() != kDefaultCourseColorHex)
        c.colorHex.trim().toUpperCase(),
  };

  final sortedIds = courses
      .where((c) => c.colorHex.trim().toUpperCase() == kDefaultCourseColorHex)
      .map((c) => c.id)
      .toList()
    ..sort();

  final assigned = <String, String>{};
  var paletteIdx = 0;
  for (final id in sortedIds) {
    String? pick;
    for (var tries = 0; tries < kCourseColorPalette.length; tries++) {
      final candidate =
          kCourseColorPalette[(paletteIdx + tries) % kCourseColorPalette.length];
      if (!used.contains(candidate.toUpperCase())) {
        pick = candidate;
        paletteIdx = (paletteIdx + tries + 1) % kCourseColorPalette.length;
        break;
      }
    }
    pick ??= kCourseColorPalette[paletteIdx++ % kCourseColorPalette.length];
    used.add(pick.toUpperCase());
    assigned[id] = pick;
  }

  return [
    for (final c in courses)
      if (assigned.containsKey(c.id))
        c.copyWith(colorHex: assigned[c.id])
      else
        c,
  ];
}

Color parseHexColor(String hex, {Color fallback = const Color(0xFF2563EB)}) {
  final clean = hex.replaceFirst('#', '').trim();
  if (clean.length == 6) {
    final val = int.tryParse('FF$clean', radix: 16);
    if (val != null) return Color(val);
  }
  return fallback;
}
