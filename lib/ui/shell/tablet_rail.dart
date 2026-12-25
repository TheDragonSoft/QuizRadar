import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/celestial_sky.dart';
import '../../theme/tokens.dart';
import '../shared/busy_label.dart';
import 'app_shell.dart';

/// Concept 3-inspired Lunar NavigationRail for Tablet viewports (`600..959px`).
class TabletCompactRail extends StatelessWidget {
  const TabletCompactRail({
    super.key,
    required this.activeTab,
    required this.appState,
    required this.onSelect,
    required this.onOpenPalette,
    required this.onSync,
    required this.onToggleTheme,
  });

  final AppTab activeTab;
  final AppState appState;
  final ValueChanged<AppTab> onSelect;
  final VoidCallback onOpenPalette;
  final VoidCallback onSync;
  final VoidCallback onToggleTheme;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final hasSources = appState.moodleConnected ||
        appState.gmailConnected ||
        appState.icsFeedUrls.isNotEmpty;
    final canSync = !appState.isSyncing && !appState.isViewingArchived;
    final isDark = appState.themeMode != AppThemeMode.solarDawn;
    final badgeFg = ObservatoryColors.solarDawn.surface;

    return NavigationRail(
      backgroundColor: c.rail,
      selectedIndex: activeTab.index,
      labelType: NavigationRailLabelType.all,
      minWidth: 74,
      groupAlignment: -0.92,
      indicatorColor: c.accentSoft,
      indicatorShape: RoundedRectangleBorder(
        borderRadius: ObservatoryRadius.card,
        side: BorderSide(color: c.accent.withValues(alpha: 0.3)),
      ),
      selectedIconTheme: IconThemeData(color: c.accent, size: 21),
      unselectedIconTheme: IconThemeData(color: c.inkMuted, size: 20),
      selectedLabelTextStyle: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: c.ink),
      unselectedLabelTextStyle: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w500, color: c.inkMuted),
      leading: Padding(
        padding: const EdgeInsets.only(top: 10, bottom: 12),
        child: Column(
          children: [
            ObservatoryEmblem(mode: appState.themeMode, size: 28, isSyncing: appState.isSyncing),
            const SizedBox(height: 12),
            IconButton(
              tooltip: 'Quick jump (Ctrl+K)',
              onPressed: onOpenPalette,
              style: IconButton.styleFrom(
                minimumSize: const Size(44, 44),
                backgroundColor: c.surface,
                hoverColor: c.surfaceHover,
                side: BorderSide(color: c.hairline),
                shape: const RoundedRectangleBorder(borderRadius: ObservatoryRadius.card),
              ),
              icon: Icon(Icons.search_rounded, size: 18, color: c.inkMuted),
            ),
          ],
        ),
      ),
      trailing: Expanded(
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (hasSources) ...[
                  IconButton(
                    tooltip: appState.isSyncing ? 'Syncing…' : 'Sync sources',
                    onPressed: canSync ? onSync : null,
                    style: IconButton.styleFrom(
                      minimumSize: const Size(44, 44),
                      backgroundColor: c.surface,
                      hoverColor: c.surfaceHover,
                      side: BorderSide(color: c.hairline),
                      shape: const RoundedRectangleBorder(borderRadius: ObservatoryRadius.card),
                    ),
                    icon: appState.isSyncing
                        ? ObservatorySpinner(size: 16, color: c.accent)
                        : Icon(Icons.sync_rounded, size: 18, color: c.accent),
                  ),
                  const SizedBox(height: 8),
                ],
                IconButton(
                  tooltip: isDark ? 'Switch to Solar Dawn' : 'Switch to Obsidian Night',
                  onPressed: onToggleTheme,
                  style: IconButton.styleFrom(
                    minimumSize: const Size(44, 44),
                    hoverColor: c.surfaceHover,
                    shape: const RoundedRectangleBorder(borderRadius: ObservatoryRadius.card),
                  ),
                  icon: Icon(
                    isDark ? Icons.dark_mode_rounded : Icons.light_mode_rounded,
                    size: 18,
                    color: c.inkMuted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      onDestinationSelected: (idx) => onSelect(AppTab.values[idx]),
      destinations: [
        NavigationRailDestination(
          icon: Badge(
            isLabelVisible: appState.unseenChangeCount > 0,
            backgroundColor: c.badgeCritical,
            textColor: badgeFg,
            label: Text('${appState.unseenChangeCount}'),
            child: const Icon(Icons.radar_outlined),
          ),
          selectedIcon: Badge(
            isLabelVisible: appState.unseenChangeCount > 0,
            backgroundColor: c.badgeCritical,
            textColor: badgeFg,
            label: Text('${appState.unseenChangeCount}'),
            child: const Icon(Icons.radar_rounded),
          ),
          label: const Text('Radar'),
        ),
        const NavigationRailDestination(
          icon: Icon(Icons.calendar_view_week_outlined),
          selectedIcon: Icon(Icons.calendar_view_week_rounded),
          label: Text('Schedule'),
        ),
        const NavigationRailDestination(
          icon: Icon(Icons.school_outlined),
          selectedIcon: Icon(Icons.school_rounded),
          label: Text('Courses'),
        ),
        const NavigationRailDestination(
          icon: Icon(Icons.tune_outlined),
          selectedIcon: Icon(Icons.tune_rounded),
          label: Text('Settings'),
        ),
      ],
    );
  }
}
