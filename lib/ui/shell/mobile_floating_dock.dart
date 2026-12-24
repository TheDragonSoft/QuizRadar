import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme/tokens.dart';
import 'app_shell.dart';

/// Floating matte pill bottom navigation dock + circular Cobalt `+` FAB (`< 600px`).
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final dockBg = isDark ? const Color(0xFF0D121D) : Colors.white;
    final dockBorder = isDark ? const Color(0xFF202B40) : const Color(0xFFDDD7C9);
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
                color: dockBg,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: dockBorder),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.65 : 0.11),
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
                    activeIcon: Icons.radar,
                    selected: activeTab == AppTab.radar,
                    badgeCount: unseenCount,
                    dockBg: dockBg,
                    onTap: () { HapticFeedback.selectionClick(); onSelectTab(AppTab.radar); },
                  ),
                  _DockTab(
                    label: 'Schedule',
                    icon: Icons.calendar_today_outlined,
                    activeIcon: Icons.calendar_today_rounded,
                    selected: activeTab == AppTab.schedule,
                    dockBg: dockBg,
                    onTap: () { HapticFeedback.selectionClick(); onSelectTab(AppTab.schedule); },
                  ),
                  _DockTab(
                    label: 'Courses',
                    icon: Icons.bookmark_border_rounded,
                    activeIcon: Icons.bookmark_rounded,
                    selected: activeTab == AppTab.courses,
                    dockBg: dockBg,
                    onTap: () { HapticFeedback.selectionClick(); onSelectTab(AppTab.courses); },
                  ),
                  _DockTab(
                    label: 'Settings',
                    icon: Icons.tune_outlined,
                    activeIcon: Icons.tune_rounded,
                    selected: activeTab == AppTab.settings,
                    dockBg: dockBg,
                    onTap: () { HapticFeedback.selectionClick(); onSelectTab(AppTab.settings); },
                  ),
                ],
              ),
            ),
          ),
          if (!isReadOnly) ...[
            const SizedBox(width: 10),
            Tooltip(
              message: 'Add',
              child: Material(
                color: const Color(0xFF2563EB),
                shape: CircleBorder(
                  side: BorderSide(color: c.accent.withValues(alpha: 0.35)),
                ),
                elevation: 6,
                shadowColor: const Color(0xFF1D4ED8).withValues(alpha: 0.38),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () { HapticFeedback.lightImpact(); onTapFab(); },
                  child: const SizedBox(
                    width: 56,
                    height: 56,
                    child: Icon(Icons.add_rounded, size: 26, color: Colors.white),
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
    required this.dockBg,
    required this.onTap,
    this.badgeCount = 0,
  });

  final String label;
  final IconData icon;
  final IconData activeIcon;
  final bool selected;
  final Color dockBg;
  final VoidCallback onTap;
  final int badgeCount;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final fg = selected ? c.accent : c.inkMuted;
    return Expanded(
      child: Material(
        color: selected ? c.accentSoft : Colors.transparent,
        borderRadius: BorderRadius.circular(999),
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: onTap,
          child: SizedBox(
            height: 52,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(selected ? activeIcon : icon, size: 20, color: fg),
                    const SizedBox(height: 2),
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: fg),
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
                        color: const Color(0xFFDC2626),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: dockBg, width: 1.5),
                      ),
                      child: Center(
                        child: Text(
                          badgeCount > 9 ? '9+' : '$badgeCount',
                          style: const TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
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
