import 'package:flutter/material.dart';

import 'color_tokens.dart';

/// Celestial Observatory typography tokens (self-hosted offline in assets/fonts).
class ObservatoryType {
  static const String displayFamily = 'PlusJakartaSans';
  static const String sansFamily = 'PlusJakartaSans';
  static const String monoFamily = 'JetBrainsMono';

  static TextStyle display(
    BuildContext context, {
    double size = 24,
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
    color: color ?? _obs(context).ink,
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
    color: color ?? _obs(context).inkMuted,
    fontFeatures: const [FontFeature.tabularFigures()],
  );

  static ObservatoryColors _obs(BuildContext context) =>
      Theme.of(context).extension<ObservatoryColors>() ??
      ObservatoryColors.obsidianNight;
}
