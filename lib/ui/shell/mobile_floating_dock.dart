import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/tokens.dart';
import '../shared/observatory_ui.dart';
import 'app_shell.dart';

/// Floating matte pill bottom navigation dock + circular primary `+` FAB (`< 600px`).
/// Uses a clean matte surface (zero liquid-glass gloss) and a flat matte alert badge.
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

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(14, 0, 14, math.max(12, bottomInset + 8)),
      child: Row(
        children: [
          Expanded(
            child: Container(
              height: 62,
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
              child: Row(
                children: [
                  _DockTab(
                    label: 'Radar',
                    icon: Icons.radar_outlined,
                    activeIcon: Icons.radar_rounded,
                    selected: activeTab == AppTab.radar,
                    badgeCount: unseenCount,
                    onTap: () {
                      observatoryHaptic();
                      onSelectTab(AppTab.radar);
                    },
                  ),
                  _DockTab(
                    label: 'Schedule',
                    icon: Icons.calendar_today_outlined,
                    activeIcon: Icons.calendar_today_rounded,
                    selected: activeTab == AppTab.schedule,
                    onTap: () {
                      observatoryHaptic();
                      onSelectTab(AppTab.schedule);
                    },
                  ),
                  _DockTab(
                    label: 'Courses',
                    icon: Icons.school_outlined,
                    activeIcon: Icons.school_rounded,
                    selected: activeTab == AppTab.courses,
                    onTap: () {
                      observatoryHaptic();
                      onSelectTab(AppTab.courses);
                    },
                  ),
                  _DockTab(
                    label: 'Settings',
                    icon: Icons.tune_outlined,
                    activeIcon: Icons.tune_rounded,
                    selected: activeTab == AppTab.settings,
                    onTap: () {
                      observatoryHaptic();
                      onSelectTab(AppTab.settings);
                    },
                  ),
                ],
              ),
            ),
          ),
          if (!isReadOnly) ...[
            const SizedBox(width: 10),
            ObservatoryPressScale(
              child: Tooltip(
                message: 'Add',
                child: Material(
                  color: scheme.primary,
                  shape: CircleBorder(
                    side: BorderSide(color: c.accent.withValues(alpha: 0.35)),
                  ),
                  elevation: 6,
                  shadowColor: c.accent.withValues(alpha: 0.38),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () {
                      observatoryHaptic(impact: true);
                      onTapFab();
                    },
                    child: SizedBox(
                      width: 56,
                      height: 56,
                      child: Icon(
                        Icons.add_rounded,
                        size: 26,
                        color: scheme.onPrimary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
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
    final morphDuration = ObservatoryMotion.resolve(
      context,
      ObservatoryMotion.fast,
    );
    final badgeFg = ObservatoryColors.solarDawn.surface;

    return Expanded(
      child: Material(
        color: Colors.transparent,
        borderRadius: ObservatoryRadius.pill,
        child: InkWell(
          borderRadius: ObservatoryRadius.pill,
          onTap: onTap,
          child: AnimatedContainer(
            duration: morphDuration,
            curve: ObservatoryMotion.morphCurve,
            height: 52,
            decoration: BoxDecoration(
              color: selected ? c.accentSoft : Colors.transparent,
              borderRadius: ObservatoryRadius.pill,
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    AnimatedSwitcher(
                      duration: morphDuration,
                      switchInCurve: ObservatoryMotion.enterCurve,
                      switchOutCurve: ObservatoryMotion.exitCurve,
                      child: Icon(
                        selected ? activeIcon : icon,
                        key: ValueKey(selected),
                        size: 20,
                        color: fg,
                      ),
                    ),
                    const SizedBox(height: 2),
                    AnimatedDefaultTextStyle(
                      duration: morphDuration,
                      curve: ObservatoryMotion.enterCurve,
                      style: TextStyle(
                        fontFamily: ObservatoryType.sansFamily,
                        fontSize: 10.5,
                        fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                        color: fg,
                      ),
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                if (badgeCount > 0)
                  Positioned(
                    top: 4,
                    right: 12,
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
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800,
                            color: badgeFg,
                            height: 1.1,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
