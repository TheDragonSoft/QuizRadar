import 'package:flutter/material.dart';

import 'color_tokens.dart';
import 'spacing_tokens.dart';

/// Shared button and selection-control themes for Celestial Observatory.
WidgetStateProperty<Color?> _hoverFocusOverlay(ObservatoryColors c) =>
    WidgetStateProperty.resolveWith(
      (s) => s.contains(WidgetState.pressed)
          ? c.accentSoft
          : s.contains(WidgetState.hovered) || s.contains(WidgetState.focused)
          ? c.surfaceHover
          : null,
    );

TextButtonThemeData buildObservatoryTextButtonTheme(ObservatoryColors c) =>
    TextButtonThemeData(
      style: ButtonStyle(
        foregroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.disabled)
              ? c.inkMuted.withValues(alpha: 0.6)
              : c.accent,
        ),
        overlayColor: _hoverFocusOverlay(c),
        shape: const WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: ObservatoryRadius.chip),
        ),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        ),
      ),
    );

IconButtonThemeData buildObservatoryIconButtonTheme(ObservatoryColors c) =>
    IconButtonThemeData(
      style: IconButton.styleFrom(
        foregroundColor: c.inkMuted,
        disabledForegroundColor: c.inkMuted.withValues(alpha: 0.5),
        hoverColor: c.surfaceHover,
        focusColor: c.surfaceHover,
        highlightColor: c.accentSoft,
      ),
    );

FilledButtonThemeData buildObservatoryFilledButtonTheme(
  ObservatoryColors c,
  ColorScheme scheme,
) => FilledButtonThemeData(
  style: FilledButton.styleFrom(
    backgroundColor: scheme.primary,
    foregroundColor: scheme.onPrimary,
    disabledBackgroundColor: c.surfaceHover,
    disabledForegroundColor: c.inkMuted,
    elevation: 0,
    visualDensity: VisualDensity.standard,
    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
    shape: const RoundedRectangleBorder(borderRadius: ObservatoryRadius.chip),
  ).copyWith(
    overlayColor: WidgetStateProperty.resolveWith(
      (s) => s.contains(WidgetState.pressed)
          ? scheme.onPrimary.withValues(alpha: 0.16)
          : s.contains(WidgetState.hovered) || s.contains(WidgetState.focused)
          ? scheme.onPrimary.withValues(alpha: 0.10)
          : null,
    ),
  ),
);

OutlinedButtonThemeData buildObservatoryOutlinedButtonTheme(
  ObservatoryColors c,
) => OutlinedButtonThemeData(
  style: OutlinedButton.styleFrom(
    disabledForegroundColor: c.inkMuted,
    visualDensity: VisualDensity.standard,
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    side: BorderSide(color: c.hairlineStrong),
    shape: const RoundedRectangleBorder(borderRadius: ObservatoryRadius.chip),
  ).copyWith(overlayColor: _hoverFocusOverlay(c)),
);

SwitchThemeData buildObservatorySwitchTheme(
  ObservatoryColors c,
  ColorScheme scheme,
) => SwitchThemeData(
  thumbColor: WidgetStateProperty.resolveWith(
    (s) => s.contains(WidgetState.selected) ? scheme.onPrimary : c.inkMuted,
  ),
  trackColor: WidgetStateProperty.resolveWith(
    (s) => s.contains(WidgetState.selected) ? c.accent : c.surfaceElevated,
  ),
  trackOutlineColor: WidgetStateProperty.resolveWith(
    (s) => s.contains(WidgetState.selected)
        ? Colors.transparent
        : c.hairlineStrong,
  ),
);

CheckboxThemeData buildObservatoryCheckboxTheme(
  ObservatoryColors c,
  ColorScheme scheme,
) => CheckboxThemeData(
  fillColor: WidgetStateProperty.resolveWith(
    (s) => s.contains(WidgetState.selected) ? c.accent : Colors.transparent,
  ),
  checkColor: WidgetStatePropertyAll(scheme.onPrimary),
  side: BorderSide(color: c.hairlineStrong, width: 1.5),
  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
);
