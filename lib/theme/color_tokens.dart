import 'package:flutter/material.dart';

import '../core/models/models.dart';

/// Celestial Observatory color tokens (`05-DESIGN-AND-BRAND.md`).
/// Zero hardcoded color literals belong outside this file.
class ObservatoryColors extends ThemeExtension<ObservatoryColors> {
  const ObservatoryColors({
    required this.canvas,
    required this.rail,
    required this.commandBar,
    required this.dockSurface,
    required this.dockBorder,
    required this.surface,
    required this.surfaceElevated,
    required this.surfaceHover,
    required this.hairline,
    required this.hairlineStrong,
    required this.ink,
    required this.inkSecondary,
    required this.inkMuted,
    required this.accent,
    required this.accentSoft,
    required this.solarGold,
    required this.critical,
    required this.badgeCritical,
    required this.high,
    required this.medium,
    required this.calm,
    required this.liveCoral,
    required this.eventAccent,
    required this.skyTop,
    required this.skyBottom,
    required this.shimmerBase,
    required this.shimmerHighlight,
  });

  final Color canvas;
  final Color rail;
  final Color commandBar;
  final Color dockSurface;
  final Color dockBorder;
  final Color surface;
  final Color surfaceElevated;
  final Color surfaceHover;
  final Color hairline;
  final Color hairlineStrong;
  final Color ink;
  final Color inkSecondary;
  final Color inkMuted;
  final Color accent;
  final Color accentSoft;
  final Color solarGold;
  final Color critical;
  final Color badgeCritical;
  final Color high;
  final Color medium;
  final Color calm;
  final Color liveCoral;
  final Color eventAccent;
  final Color skyTop;
  final Color skyBottom;
  final Color shimmerBase;
  final Color shimmerHighlight;

  static const solarDawn = ObservatoryColors(
    canvas: Color(0xFFF8F6F0),
    rail: Color(0xFFF2EFE7),
    commandBar: Color(0xFFF2EFE7),
    dockSurface: Color(0xFFFFFFFF),
    dockBorder: Color(0xFFDDD7C9),
    surface: Color(0xFFFFFFFF),
    surfaceElevated: Color(0xFFF6F3EB),
    surfaceHover: Color(0xFFEDE8DC),
    hairline: Color(0xFFE4DFD2),
    hairlineStrong: Color(0xFFCEC7B6),
    ink: Color(0xFF141923),
    inkSecondary: Color(0xFF334155),
    inkMuted: Color(0xFF5A6475),
    accent: Color(0xFF1D4ED8),
    accentSoft: Color(0x141D4ED8),
    solarGold: Color(0xFFB45309),
    critical: Color(0xFFB91C1C),
    badgeCritical: Color(0xFFDC2626),
    high: Color(0xFF92400E),
    medium: Color(0xFF1D4ED8),
    calm: Color(0xFF047857),
    liveCoral: Color(0xFFE11D48),
    eventAccent: Color(0xFFBE185D),
    skyTop: Color(0xFFFDF8EC),
    skyBottom: Color(0xFFF3EFE6),
    shimmerBase: Color(0xFFECE7DA),
    shimmerHighlight: Color(0xFFF6F3EB),
  );

  static const obsidianNight = ObservatoryColors(
    canvas: Color(0xFF000000),
    rail: Color(0xFF05070C),
    commandBar: Color(0xFF03050A),
    dockSurface: Color(0xFF0D121D),
    dockBorder: Color(0xFF202B40),
    surface: Color(0xFF090C13),
    surfaceElevated: Color(0xFF101623),
    surfaceHover: Color(0xFF171F30),
    hairline: Color(0xFF1A2233),
    hairlineStrong: Color(0xFF2B3750),
    ink: Color(0xFFF8FAFC),
    inkSecondary: Color(0xFFCBD5E1),
    inkMuted: Color(0xFF8898B3),
    accent: Color(0xFF60A5FA),
    accentSoft: Color(0x1F60A5FA),
    solarGold: Color(0xFFFBBF24),
    critical: Color(0xFFF87171),
    badgeCritical: Color(0xFFDC2626),
    high: Color(0xFFFBBF24),
    medium: Color(0xFF60A5FA),
    calm: Color(0xFF34D399),
    liveCoral: Color(0xFFFB7185),
    eventAccent: Color(0xFFF472B6),
    skyTop: Color(0xFF000000),
    skyBottom: Color(0xFF070C1A),
    shimmerBase: Color(0xFF0F141F),
    shimmerHighlight: Color(0xFF182030),
  );

  static ObservatoryColors forMode(AppThemeMode mode) => switch (mode) {
    AppThemeMode.solarDawn => solarDawn,
    AppThemeMode.obsidianNight => obsidianNight,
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
    Color? commandBar,
    Color? dockSurface,
    Color? dockBorder,
    Color? surface,
    Color? surfaceElevated,
    Color? surfaceHover,
    Color? hairline,
    Color? hairlineStrong,
    Color? ink,
    Color? inkSecondary,
    Color? inkMuted,
    Color? accent,
    Color? accentSoft,
    Color? solarGold,
    Color? critical,
    Color? badgeCritical,
    Color? high,
    Color? medium,
    Color? calm,
    Color? liveCoral,
    Color? eventAccent,
    Color? skyTop,
    Color? skyBottom,
    Color? shimmerBase,
    Color? shimmerHighlight,
  }) => ObservatoryColors(
    canvas: canvas ?? this.canvas,
    rail: rail ?? this.rail,
    commandBar: commandBar ?? this.commandBar,
    dockSurface: dockSurface ?? this.dockSurface,
    dockBorder: dockBorder ?? this.dockBorder,
    surface: surface ?? this.surface,
    surfaceElevated: surfaceElevated ?? this.surfaceElevated,
    surfaceHover: surfaceHover ?? this.surfaceHover,
    hairline: hairline ?? this.hairline,
    hairlineStrong: hairlineStrong ?? this.hairlineStrong,
    ink: ink ?? this.ink,
    inkSecondary: inkSecondary ?? this.inkSecondary,
    inkMuted: inkMuted ?? this.inkMuted,
    accent: accent ?? this.accent,
    accentSoft: accentSoft ?? this.accentSoft,
    solarGold: solarGold ?? this.solarGold,
    critical: critical ?? this.critical,
    badgeCritical: badgeCritical ?? this.badgeCritical,
    high: high ?? this.high,
    medium: medium ?? this.medium,
    calm: calm ?? this.calm,
    liveCoral: liveCoral ?? this.liveCoral,
    eventAccent: eventAccent ?? this.eventAccent,
    skyTop: skyTop ?? this.skyTop,
    skyBottom: skyBottom ?? this.skyBottom,
    shimmerBase: shimmerBase ?? this.shimmerBase,
    shimmerHighlight: shimmerHighlight ?? this.shimmerHighlight,
  );

  @override
  ObservatoryColors lerp(ThemeExtension<ObservatoryColors>? other, double t) {
    if (other is! ObservatoryColors) return this;
    return ObservatoryColors(
      canvas: Color.lerp(canvas, other.canvas, t)!,
      rail: Color.lerp(rail, other.rail, t)!,
      commandBar: Color.lerp(commandBar, other.commandBar, t)!,
      dockSurface: Color.lerp(dockSurface, other.dockSurface, t)!,
      dockBorder: Color.lerp(dockBorder, other.dockBorder, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceElevated: Color.lerp(surfaceElevated, other.surfaceElevated, t)!,
      surfaceHover: Color.lerp(surfaceHover, other.surfaceHover, t)!,
      hairline: Color.lerp(hairline, other.hairline, t)!,
      hairlineStrong: Color.lerp(hairlineStrong, other.hairlineStrong, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      inkSecondary: Color.lerp(inkSecondary, other.inkSecondary, t)!,
      inkMuted: Color.lerp(inkMuted, other.inkMuted, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accentSoft: Color.lerp(accentSoft, other.accentSoft, t)!,
      solarGold: Color.lerp(solarGold, other.solarGold, t)!,
      critical: Color.lerp(critical, other.critical, t)!,
      badgeCritical: Color.lerp(badgeCritical, other.badgeCritical, t)!,
      high: Color.lerp(high, other.high, t)!,
      medium: Color.lerp(medium, other.medium, t)!,
      calm: Color.lerp(calm, other.calm, t)!,
      liveCoral: Color.lerp(liveCoral, other.liveCoral, t)!,
      eventAccent: Color.lerp(eventAccent, other.eventAccent, t)!,
      skyTop: Color.lerp(skyTop, other.skyTop, t)!,
      skyBottom: Color.lerp(skyBottom, other.skyBottom, t)!,
      shimmerBase: Color.lerp(shimmerBase, other.shimmerBase, t)!,
      shimmerHighlight: Color.lerp(shimmerHighlight, other.shimmerHighlight, t)!,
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

/// Shared high-contrast tokens for widgets layered over `CelestialSky`
/// and mobile celestial sky painters (`10-MOBILE-UX-OVERHAUL.md`).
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

  // Solar Dawn sunlit mobile sky & incandescent Sun tokens
  static const Color dawnZenith = Color(0xFFDCE8F8);
  static const Color dawnHorizon = Color(0xFFFBF2DA);
  static const Color dawnCanvasFade = Color(0x00F8F6F0);
  static const Color dawnSunCore = Color(0xFFFFFFFF);
  static const Color dawnSunInner = Color(0xFFFEF9C3);
  static const Color dawnSunGlow = Color(0xFFFACC15);
  static const Color dawnSunCorona = Color(0xFFF59E0B);
  static const Color dawnPillFill = Color(0xCCFFFFFF);
  static const Color dawnPillBorder = Color(0xFFCEC7B6);

  // Obsidian Night pure-OLED mobile sky & constellation tokens
  static const Color nightZenith = Color(0xFF000000);
  static const Color nightCosmos = Color(0xFF070C1A);
  static const Color nightCanvasFade = Color(0x00000000);
  static const Color nightConstellationLine = Color(0xFFC7D2FE);
  static const Color nightRadarArc = Color(0xFF93C5FD);
  static const Color nightGoldStar = Color(0xFFFEF08A);
  static const Color nightCoolStar = Color(0xFFFFFFFF);

  /// Primary text and icon foreground layered directly over the mobile sky header.
  static Color headerForeground(AppThemeMode mode) =>
      mode == AppThemeMode.solarDawn
          ? ObservatoryColors.solarDawn.ink
          : Colors.white;

  /// Pill fill layered directly over the mobile sky header.
  static Color headerPillFill(AppThemeMode mode) =>
      mode == AppThemeMode.solarDawn ? dawnPillFill : glassPillDark;

  /// Pill border layered directly over the mobile sky header.
  static Color headerPillBorder(AppThemeMode mode) =>
      mode == AppThemeMode.solarDawn
          ? ObservatoryColors.solarDawn.hairlineStrong
          : ObservatoryColors.obsidianNight.inkMuted.withValues(alpha: 0.28);
}
