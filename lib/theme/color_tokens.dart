import 'package:flutter/material.dart';

import '../core/models/models.dart';

/// Celestial Observatory color tokens (`05-DESIGN-AND-BRAND.md`).
/// Zero hardcoded color literals belong outside this file.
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
    required this.liveCoral,
    required this.eventAccent,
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
  final Color liveCoral;
  final Color eventAccent;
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
    high: Color(0xFF92400E),
    medium: Color(0xFF1D4ED8),
    calm: Color(0xFF047857),
    liveCoral: Color(0xFFE11D48),
    eventAccent: Color(0xFFBE185D),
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
    liveCoral: Color(0xFFFB7185),
    eventAccent: Color(0xFFF472B6),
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
    liveCoral: Color(0xFFFB7185),
    eventAccent: Color(0xFFF472B6),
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

  /// Accessible tinted surface for schedule/course tiles paired with [ink].
  Color subjectTileFill(Color subjectAccent, {required bool isDark}) =>
      subjectAccent.withValues(alpha: isDark ? 0.18 : 0.10);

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
    Color? liveCoral,
    Color? eventAccent,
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
    liveCoral: liveCoral ?? this.liveCoral,
    eventAccent: eventAccent ?? this.eventAccent,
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
      liveCoral: Color.lerp(liveCoral, other.liveCoral, t)!,
      eventAccent: Color.lerp(eventAccent, other.eventAccent, t)!,
      skyTop: Color.lerp(skyTop, other.skyTop, t)!,
      skyBottom: Color.lerp(skyBottom, other.skyBottom, t)!,
    );
  }
}

Color parseHexColor(String hex, {Color fallback = const Color(0xFF2563EB)}) {
  final clean = hex.replaceFirst('#', '').trim();
  if (clean.length == 6) {
    final val = int.tryParse('FF$clean', radix: 16);
    if (val != null) return Color(val);
  }
  return fallback;
}

/// Shared high-contrast tokens for widgets layered over `CelestialSky`.
class ObservatorySkyTokens {
  const ObservatorySkyTokens._();

  static const Color glassFillDark = Color(0x66020617);
  static const Color glassFillDawn = Color(0xB808142E);
  static const Color glassPillDark = Color(0x5C020617);
  static const Color glassClassBar = Color(0x52020617);
  static const Color goldPillFill = Color(0xFFFACC15);
  static const Color goldPillInk = Color(0xFF141923);
  static const Color goldUrgentBorder = Color(0x80FACC15);
  static const Color goldSoftText = Color(0xFFFDE68A);
}
