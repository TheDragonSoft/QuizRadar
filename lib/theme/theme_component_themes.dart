import 'package:flutter/material.dart';

import 'color_tokens.dart';
import 'spacing_tokens.dart';
import 'typography_tokens.dart';

/// Shared Material 3 component themes for menus, overlays, and controls.
MenuStyle buildObservatoryMenuStyle(
  ObservatoryColors c, {
  required bool isDark,
}) => MenuStyle(
  backgroundColor: WidgetStatePropertyAll(c.surface),
  surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
  elevation: const WidgetStatePropertyAll(6),
  shadowColor: WidgetStatePropertyAll(
    Colors.black.withValues(alpha: isDark ? 0.42 : 0.12),
  ),
  side: WidgetStatePropertyAll(BorderSide(color: c.hairlineStrong)),
  shape: const WidgetStatePropertyAll(
    RoundedRectangleBorder(borderRadius: ObservatoryRadius.card),
  ),
  padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(vertical: 6)),
);

InputDecorationTheme buildObservatoryInputTheme(ObservatoryColors c) =>
    InputDecorationTheme(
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
    );

AppBarTheme buildObservatoryAppBarTheme(ObservatoryColors c) => AppBarTheme(
  backgroundColor: c.commandBar,
  foregroundColor: c.ink,
  elevation: 0,
  scrolledUnderElevation: 0,
  surfaceTintColor: Colors.transparent,
  shape: Border(bottom: BorderSide(color: c.hairline)),
  titleTextStyle: TextStyle(
    fontFamily: ObservatoryType.displayFamily,
    fontSize: 18,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.25,
    color: c.ink,
  ),
);

PopupMenuThemeData buildObservatoryPopupMenuTheme(
  ObservatoryColors c, {
  required bool isDark,
}) {
  final style = TextStyle(
    fontFamily: ObservatoryType.sansFamily,
    fontSize: 13.5,
    fontWeight: FontWeight.w500,
    color: c.ink,
  );
  return PopupMenuThemeData(
    color: c.surface,
    surfaceTintColor: Colors.transparent,
    elevation: 6,
    shadowColor: Colors.black.withValues(alpha: isDark ? 0.42 : 0.12),
    shape: RoundedRectangleBorder(
      borderRadius: ObservatoryRadius.card,
      side: BorderSide(color: c.hairlineStrong),
    ),
    textStyle: style,
    labelTextStyle: WidgetStatePropertyAll(style),
    menuPadding: const EdgeInsets.symmetric(vertical: 6),
  );
}

BottomSheetThemeData buildObservatoryBottomSheetTheme(
  ObservatoryColors c, {
  required bool isDark,
}) => BottomSheetThemeData(
  backgroundColor: c.surface,
  surfaceTintColor: Colors.transparent,
  modalBackgroundColor: c.surface,
  modalBarrierColor: Colors.black.withValues(alpha: isDark ? 0.62 : 0.36),
  dragHandleColor: c.hairlineStrong,
  dragHandleSize: const Size(36, 4),
  showDragHandle: false,
  shape: RoundedRectangleBorder(
    borderRadius: const BorderRadius.vertical(
      top: Radius.circular(ObservatoryRadius.lg),
    ),
    side: BorderSide(color: c.hairline),
  ),
);

DialogThemeData buildObservatoryDialogTheme(
  ObservatoryColors c, {
  required bool isDark,
}) => DialogThemeData(
  backgroundColor: c.surface,
  surfaceTintColor: Colors.transparent,
  elevation: 0,
  barrierColor: Colors.black.withValues(alpha: isDark ? 0.62 : 0.38),
  shape: RoundedRectangleBorder(
    borderRadius: ObservatoryRadius.sheet,
    side: BorderSide(color: c.hairlineStrong),
  ),
  titleTextStyle: TextStyle(
    fontFamily: ObservatoryType.displayFamily,
    fontSize: 18,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.25,
    color: c.ink,
  ),
  contentTextStyle: TextStyle(
    fontFamily: ObservatoryType.sansFamily,
    fontSize: 13.5,
    height: 1.45,
    color: c.inkSecondary,
  ),
);

SnackBarThemeData buildObservatorySnackBarTheme(
  ObservatoryColors c, {
  required bool isDark,
}) => SnackBarThemeData(
  behavior: SnackBarBehavior.floating,
  backgroundColor: isDark ? c.surfaceElevated : c.ink,
  contentTextStyle: TextStyle(
    fontFamily: ObservatoryType.sansFamily,
    fontSize: 13.5,
    fontWeight: FontWeight.w500,
    color: isDark ? c.ink : Colors.white,
  ),
  actionTextColor: isDark ? c.accent : ObservatorySkyTokens.goldPillFill,
  shape: RoundedRectangleBorder(
    borderRadius: ObservatoryRadius.card,
    side: BorderSide(color: isDark ? c.hairlineStrong : Colors.transparent),
  ),
  elevation: 4,
  insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
);

TooltipThemeData buildObservatoryTooltipTheme(
  ObservatoryColors c, {
  required bool isDark,
}) => TooltipThemeData(
  decoration: BoxDecoration(
    color: isDark ? c.surfaceElevated : c.ink,
    borderRadius: ObservatoryRadius.chip,
    border: Border.all(color: isDark ? c.hairlineStrong : Colors.transparent),
  ),
  textStyle: TextStyle(
    fontFamily: ObservatoryType.sansFamily,
    fontSize: 12,
    fontWeight: FontWeight.w500,
    color: isDark ? c.ink : Colors.white,
  ),
  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
  waitDuration: const Duration(milliseconds: 450),
);

TabBarThemeData buildObservatoryTabBarTheme(ObservatoryColors c) =>
    TabBarThemeData(
      indicatorColor: c.accent,
      labelColor: c.ink,
      unselectedLabelColor: c.inkMuted,
      dividerColor: c.hairline,
      indicatorSize: TabBarIndicatorSize.label,
      labelStyle: const TextStyle(
        fontFamily: ObservatoryType.sansFamily,
        fontSize: 13.5,
        fontWeight: FontWeight.w700,
      ),
      unselectedLabelStyle: const TextStyle(
        fontFamily: ObservatoryType.sansFamily,
        fontSize: 13.5,
        fontWeight: FontWeight.w500,
      ),
    );
