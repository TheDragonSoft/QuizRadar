import 'package:flutter/material.dart';

import '../../state/app_controller.dart';
import '../../theme/celestial_sky.dart';
import '../../theme/tokens.dart';
import 'app_shell.dart';

/// Compact NavigationRail for Tablet viewports (`600..1024px`).
class TabletCompactRail extends StatelessWidget {
  const TabletCompactRail({
    super.key,
    required this.activeTab,
    required this.appState,
    required this.onSelect,
    required this.onOpenPalette,
    required this.onSync,
  });

  final AppTab activeTab;
  final AppState appState;
  final ValueChanged<AppTab> onSelect;
  final VoidCallback onOpenPalette;
  final VoidCallback onSync;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final hasSources = appState.moodleConnected ||
        appState.gmailConnected ||
        appState.icsFeedUrls.isNotEmpty;
    final canSync = !appState.isSyncing && !appState.isViewingArchived;

    return NavigationRail(
      backgroundColor: c.rail,
      selectedIndex: activeTab.index,
      labelType: NavigationRailLabelType.all,
      minWidth: 74,
      groupAlignment: -0.92,
      indicatorColor: c.accentSoft,
      selectedIconTheme: IconThemeData(color: c.accent, size: 22),
      unselectedIconTheme: IconThemeData(color: c.inkMuted, size: 21),
      selectedLabelTextStyle: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: c.ink),
      unselectedLabelTextStyle: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500, color: c.inkMuted),
      leading: Padding(
        padding: const EdgeInsets.only(top: 10, bottom: 10),
        child: Column(
          children: [
            ObservatoryEmblem(mode: appState.themeMode, size: 24),
            const SizedBox(height: 12),
            IconButton(
              tooltip: 'Quick jump (Ctrl+K)',
              onPressed: onOpenPalette,
              style: IconButton.styleFrom(
                minimumSize: const Size(48, 48),
                backgroundColor: c.surface,
                side: BorderSide(color: c.hairline),
                shape: const RoundedRectangleBorder(borderRadius: ObservatoryRadius.chip),
              ),
              icon: Icon(Icons.search_rounded, size: 18, color: c.inkMuted),
            ),
          ],
        ),
      ),
      trailing: hasSources
          ? Expanded(
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: IconButton(
                    tooltip: appState.isSyncing ? 'Syncing…' : 'Sync sources',
                    onPressed: canSync ? onSync : null,
                    style: IconButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      backgroundColor: c.surface,
                      side: BorderSide(color: c.hairline),
                      shape: const RoundedRectangleBorder(borderRadius: ObservatoryRadius.chip),
                    ),
                    icon: appState.isSyncing
                        ? SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: c.accent))
                        : Icon(Icons.sync_rounded, size: 18, color: c.accent),
                  ),
                ),
              ),
            )
          : null,
      onDestinationSelected: (idx) => onSelect(AppTab.values[idx]),
      destinations: [
        NavigationRailDestination(
          icon: Badge(isLabelVisible: appState.unseenChangeCount > 0, label: Text('${appState.unseenChangeCount}'), child: const Icon(Icons.radar_outlined)),
          selectedIcon: Badge(isLabelVisible: appState.unseenChangeCount > 0, label: Text('${appState.unseenChangeCount}'), child: const Icon(Icons.radar)),
          label: const Text('Radar'),
        ),
        const NavigationRailDestination(icon: Icon(Icons.calendar_view_week_outlined), selectedIcon: Icon(Icons.calendar_view_week), label: Text('Schedule')),
        const NavigationRailDestination(icon: Icon(Icons.school_outlined), selectedIcon: Icon(Icons.school), label: Text('Courses')),
        const NavigationRailDestination(icon: Icon(Icons.tune_outlined), selectedIcon: Icon(Icons.tune), label: Text('Settings')),
      ],
    );
  }
}
