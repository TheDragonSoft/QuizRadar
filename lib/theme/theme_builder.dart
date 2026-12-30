import 'package:flutter/material.dart';

import '../core/models/models.dart';
import 'color_tokens.dart';
import 'motion_tokens.dart';
import 'spacing_tokens.dart';
import 'theme_component_themes.dart';
import 'theme_control_themes.dart';
import 'typography_tokens.dart';

final Map<AppThemeMode, ThemeData> _observatoryThemeCache = {};

ThemeData buildObservatoryTheme(AppThemeMode mode) =>
    _observatoryThemeCache.putIfAbsent(mode, () => _buildObservatoryTheme(mode));

ThemeData _buildObservatoryTheme(AppThemeMode mode) {
  final c = ObservatoryColors.forMode(mode);
  final isDark = mode.isDark;
  final brightness = isDark ? Brightness.dark : Brightness.light;
  final scheme = ColorScheme(
    brightness: brightness,
    primary: c.accent,
    onPrimary: isDark ? const Color(0xFF061021) : Colors.white,
    secondary: c.accent,
    onSecondary: isDark ? const Color(0xFF061021) : Colors.white,
    secondaryContainer: c.accentSoft,
    onSecondaryContainer: c.accent,
    error: c.critical,
    onError: isDark ? const Color(0xFF1F0709) : Colors.white,
    surface: c.surface,
    onSurface: c.ink,
    outline: c.hairline,
    outlineVariant: c.hairlineStrong,
    surfaceContainerHighest: c.surfaceElevated,
  );
  final menuStyle = buildObservatoryMenuStyle(c, isDark: isDark);
  final inputTheme = buildObservatoryInputTheme(c);

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    fontFamily: ObservatoryType.sansFamily,
    colorScheme: scheme,
    scaffoldBackgroundColor: c.canvas,
    dividerColor: c.hairline,
    focusColor: c.accent.withValues(alpha: 0.16),
    hoverColor: c.surfaceHover,
    extensions: [c],
    textTheme: _buildTextTheme(c),
    appBarTheme: buildObservatoryAppBarTheme(c),
    cardTheme: CardThemeData(
      color: c.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: ObservatoryRadius.card,
        side: BorderSide(color: c.hairline),
      ),
    ),
    popupMenuTheme: buildObservatoryPopupMenuTheme(c, isDark: isDark),
    menuTheme: MenuThemeData(style: menuStyle),
    dropdownMenuTheme: DropdownMenuThemeData(
      menuStyle: menuStyle,
      textStyle: TextStyle(
        fontFamily: ObservatoryType.sansFamily,
        fontSize: 13.5,
        fontWeight: FontWeight.w500,
        color: c.ink,
      ),
      inputDecorationTheme: inputTheme,
    ),
    bottomSheetTheme: buildObservatoryBottomSheetTheme(c, isDark: isDark),
    dialogTheme: buildObservatoryDialogTheme(c, isDark: isDark),
    snackBarTheme: buildObservatorySnackBarTheme(c, isDark: isDark),
    tooltipTheme: buildObservatoryTooltipTheme(c, isDark: isDark),
    inputDecorationTheme: inputTheme,
    textButtonTheme: buildObservatoryTextButtonTheme(c),
    iconButtonTheme: buildObservatoryIconButtonTheme(c),
    filledButtonTheme: buildObservatoryFilledButtonTheme(c, scheme),
    outlinedButtonTheme: buildObservatoryOutlinedButtonTheme(c),
    listTileTheme: ListTileThemeData(
      iconColor: c.inkMuted,
      textColor: c.ink,
      subtitleTextStyle: TextStyle(
        fontFamily: ObservatoryType.sansFamily,
        fontSize: 12,
        height: 1.4,
        color: c.inkMuted,
      ),
      shape: const RoundedRectangleBorder(borderRadius: ObservatoryRadius.card),
      horizontalTitleGap: 12,
    ),
    switchTheme: buildObservatorySwitchTheme(c, scheme),
    checkboxTheme: buildObservatoryCheckboxTheme(c, scheme),
    tabBarTheme: buildObservatoryTabBarTheme(c),
    dividerTheme: DividerThemeData(color: c.hairline, thickness: 1, space: 1),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.windows: ObservatoryPageTransitionsBuilder(),
        TargetPlatform.linux: ObservatoryPageTransitionsBuilder(),
        TargetPlatform.macOS: ObservatoryPageTransitionsBuilder(),
        TargetPlatform.android: ObservatoryPageTransitionsBuilder(),
        TargetPlatform.iOS: ObservatoryPageTransitionsBuilder(),
      },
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
          fontWeight: s.contains(WidgetState.selected)
              ? FontWeight.w600
              : FontWeight.w500,
          color: s.contains(WidgetState.selected) ? c.ink : c.inkMuted,
        ),
      ),
    ),
  );
}

TextTheme _buildTextTheme(ObservatoryColors c) => TextTheme(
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
);
