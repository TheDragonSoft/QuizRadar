import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/tokens.dart';
import '../shared/observatory_ui.dart';
import 'app_shell.dart';

/// Floating matte pill bottom navigation dock + context-aware `+` FAB (`< 600px`).
///
/// Includes an [IgnorePointer] bottom fade scrim so scrolled cards melt smoothly
/// underneath, clamped text scaling (`<= 1.3x`) for `360dp` safety, and an
/// animated FAB that collapses cleanly on Settings or read-only archived terms.
class MobileFloatingDock extends StatelessWidget {
  const MobileFloatingDock({
    super.key,
    required this.activeTab,
    required this.unseenCount,
    required this.isReadOnly,
    required this.onSelectTab,
    required this.onTapFab,
  });

  final AppTab activeTab;
  final int unseenCount;
  final bool isReadOnly;
  final ValueChanged<AppTab> onSelectTab;
  final VoidCallback onTapFab;

  String get _fabTooltip => switch (activeTab) {
    AppTab.radar => 'Add assessment',
    AppTab.schedule => 'Add event',
    AppTab.courses => 'Add course',
    AppTab.settings => 'Add',
  };

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bottomPad = math.max(12.0, MediaQuery.paddingOf(context).bottom + 8.0);
    final showFab = !isReadOnly && activeTab != AppTab.settings;

    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: Stack(
        alignment: Alignment.bottomCenter,
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0.0, 0.58, 1.0],
                    colors: [
                      c.canvas.withValues(alpha: 0.0),
                      c.canvas.withValues(alpha: 0.92),
                      c.canvas,
                    ],
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(14, 18, 14, bottomPad),
            child: Row(
              children: [
                Expanded(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 56),
                    child: Container(
                      padding: const EdgeInsets.all(5),
                      decoration: BoxDecoration(
                        color: c.dockSurface,
                        borderRadius: ObservatoryRadius.pill,
                        border: Border.all(color: c.dockBorder),
                        boxShadow: [
                          BoxShadow(
                            color: scheme.shadow.withValues(alpha: isDark ? 0.65 : 0.11),
                            blurRadius: 22,
                            offset: const Offset(0, 8),
                          ),
                        ],
                      ),
                      child: Row(children: [
                        _DockTab(
                          label: 'Radar', icon: Icons.radar_outlined, activeIcon: Icons.radar_rounded,
                          selected: activeTab == AppTab.radar, badgeCount: unseenCount,
                          onTap: () { ObservatoryHaptics.selection(); onSelectTab(AppTab.radar); },
                        ),
                        _DockTab(
                          label: 'Schedule', icon: Icons.calendar_today_outlined, activeIcon: Icons.calendar_today_rounded,
                          selected: activeTab == AppTab.schedule,
                          onTap: () { ObservatoryHaptics.selection(); onSelectTab(AppTab.schedule); },
                        ),
                        _DockTab(
                          label: 'Courses', icon: Icons.school_outlined, activeIcon: Icons.school_rounded,
                          selected: activeTab == AppTab.courses,
                          onTap: () { ObservatoryHaptics.selection(); onSelectTab(AppTab.courses); },
                        ),
                        _DockTab(
                          label: 'Settings', icon: Icons.tune_outlined, activeIcon: Icons.tune_rounded,
                          selected: activeTab == AppTab.settings,
                          onTap: () { ObservatoryHaptics.selection(); onSelectTab(AppTab.settings); },
                        ),
                      ]),
                    ),
                  ),
                ),
                _DockFab(show: showFab, tooltip: _fabTooltip, onTap: onTapFab),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DockFab extends StatelessWidget {
  const _DockFab({required this.show, required this.tooltip, required this.onTap});

  final bool show;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final scheme = Theme.of(context).colorScheme;
    final duration = ObservatoryMotion.resolve(context, ObservatoryMotion.fast);

    final fabBody = OverflowBox(
      minWidth: 0,
      maxWidth: 66,
      alignment: Alignment.centerRight,
      child: IgnorePointer(
        ignoring: !show,
        child: Align(
          alignment: Alignment.centerRight,
          child: AnimatedOpacity(
            duration: duration,
            curve: ObservatoryMotion.enterCurve,
            opacity: show ? 1.0 : 0.0,
            child: AnimatedScale(
              duration: duration,
              curve: ObservatoryMotion.springFast,
              scale: show ? 1.0 : 0.72,
              child: Semantics(
                button: true, enabled: show, hidden: !show, label: tooltip,
                child: ObservatoryPressScale(
                  enabled: show,
                  child: Tooltip(
                    message: tooltip,
                    child: Material(
                      color: scheme.primary,
                      shape: CircleBorder(side: BorderSide(color: c.accent.withValues(alpha: 0.35))),
                      elevation: 6,
                      shadowColor: c.accent.withValues(alpha: 0.38),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: show ? () { ObservatoryHaptics.confirm(); onTap(); } : null,
                        child: SizedBox(width: 56, height: 56, child: Icon(Icons.add_rounded, size: 26, color: scheme.onPrimary)),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    return AnimatedContainer(
      duration: duration,
      curve: ObservatoryMotion.morphCurve,
      width: show ? 66 : 0,
      height: 56,
      child: show ? fabBody : ClipRect(child: fabBody),
    );
  }
}

class _DockTab extends StatelessWidget {
  const _DockTab({
    required this.label,
    required this.icon,
    required this.activeIcon,
    required this.selected,
    required this.onTap,
    this.badgeCount = 0,
  });

  final String label;
  final IconData icon;
  final IconData activeIcon;
  final bool selected;
  final VoidCallback onTap;
  final int badgeCount;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final fg = selected ? c.accent : c.inkMuted;
    final morphDuration = ObservatoryMotion.resolve(context, ObservatoryMotion.fast);
    final badgeFg = ObservatoryColors.solarDawn.surface;
    final semanticLabel = badgeCount > 0 ? '$label, $badgeCount unread' : label;

    return Expanded(
      child: Semantics(
        selected: selected,
        button: true,
        excludeSemantics: true,
        label: semanticLabel,
        child: Material(
          color: Colors.transparent,
          borderRadius: ObservatoryRadius.pill,
          child: InkWell(
            borderRadius: ObservatoryRadius.pill,
            onTap: onTap,
            child: AnimatedContainer(
              duration: morphDuration,
              curve: ObservatoryMotion.morphCurve,
              constraints: const BoxConstraints(minHeight: 50),
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
              decoration: BoxDecoration(
                color: selected ? c.accentSoft : Colors.transparent,
                borderRadius: ObservatoryRadius.pill,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SizedBox(
                    width: 26,
                    height: 22,
                    child: Stack(
                      clipBehavior: Clip.none,
                      alignment: Alignment.center,
                      children: [
                        AnimatedSwitcher(
                          duration: morphDuration,
                          switchInCurve: ObservatoryMotion.enterCurve,
                          switchOutCurve: ObservatoryMotion.exitCurve,
                          child: Icon(selected ? activeIcon : icon, key: ValueKey(selected), size: 20, color: fg),
                        ),
                        if (badgeCount > 0)
                          Positioned(
                            top: -4,
                            right: -10,
                            child: Container(
                              constraints: const BoxConstraints(minWidth: 15, minHeight: 15),
                              padding: const EdgeInsets.symmetric(horizontal: 4),
                              decoration: BoxDecoration(
                                color: c.badgeCritical,
                                borderRadius: ObservatoryRadius.pill,
                                border: Border.all(color: c.dockSurface, width: 1.5),
                              ),
                              child: Center(
                                child: Text(
                                  badgeCount > 9 ? '9+' : '$badgeCount',
                                  style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: badgeFg, height: 1.1),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 2),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: AnimatedDefaultTextStyle(
                      duration: morphDuration,
                      curve: ObservatoryMotion.enterCurve,
                      style: TextStyle(
                        fontFamily: ObservatoryType.sansFamily,
                        fontSize: 10.5,
                        fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                        color: fg,
                      ),
                      child: Text(label, maxLines: 1),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
