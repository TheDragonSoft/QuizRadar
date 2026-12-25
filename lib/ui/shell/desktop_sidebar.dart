import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/celestial_sky.dart';
import '../../theme/tokens.dart';
import 'app_shell.dart';

export 'tablet_rail.dart';

/// Concept 3 Lunar Icon Rail (`>= 960px` Desktop): calm `72px` vertical rail
/// with observatory emblem, compact nav pills, matte coral badge, and bottom
/// Sync / Theme / Settings controls.
class DesktopSidebar extends StatelessWidget {
  const DesktopSidebar({
    super.key,
    required this.activeTab,
    required this.appState,
    required this.onSelect,
    required this.onOpenPalette,
    required this.onSelectAssessment,
    required this.onOpenScheduleDate,
    required this.onSync,
    required this.onToggleTheme,
  });

  final AppTab activeTab;
  final AppState appState;
  final ValueChanged<AppTab> onSelect;
  final VoidCallback onOpenPalette;
  final ValueChanged<Assessment> onSelectAssessment;
  final ValueChanged<DateTime> onOpenScheduleDate;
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

    return Material(
      color: c.rail,
      child: SizedBox(
        width: 72,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Column(
            children: [
              Tooltip(
                message: 'QuizRadar',
                child: ObservatoryEmblem(
                  mode: appState.themeMode,
                  size: 32,
                  isSyncing: appState.isSyncing,
                ),
              ),
              const SizedBox(height: 18),
              _LunarNavItem(
                icon: Icons.radar_rounded,
                label: 'Radar',
                shortcutHint: 'Ctrl+1',
                badgeCount: appState.unseenChangeCount,
                selected: activeTab == AppTab.radar,
                onTap: () => onSelect(AppTab.radar),
              ),
              const SizedBox(height: 6),
              _LunarNavItem(
                icon: Icons.calendar_view_week_rounded,
                label: 'Schedule',
                shortcutHint: 'Ctrl+2',
                selected: activeTab == AppTab.schedule,
                onTap: () => onSelect(AppTab.schedule),
              ),
              const SizedBox(height: 6),
              _LunarNavItem(
                icon: Icons.school_rounded,
                label: 'Courses',
                shortcutHint: 'Ctrl+3',
                selected: activeTab == AppTab.courses,
                onTap: () => onSelect(AppTab.courses),
              ),
              const Spacer(),
              if (hasSources) ...[
                _LunarActionIcon(
                  tooltip: appState.isSyncing ? 'Syncing…' : 'Sync sources (Ctrl+R)',
                  onTap: canSync ? onSync : null,
                  highlighted: true,
                  child: appState.isSyncing
                      ? SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: c.accent),
                        )
                      : Icon(Icons.sync_rounded, size: 18, color: c.accent),
                ),
                const SizedBox(height: 8),
              ],
              _LunarActionIcon(
                tooltip: isDark ? 'Switch to Solar Dawn' : 'Switch to Obsidian Night',
                onTap: onToggleTheme,
                child: Icon(
                  isDark ? Icons.dark_mode_rounded : Icons.light_mode_rounded,
                  size: 18,
                  color: c.inkMuted,
                ),
              ),
              const SizedBox(height: 8),
              _LunarNavItem(
                icon: Icons.tune_rounded,
                label: 'Settings',
                shortcutHint: 'Ctrl+4',
                selected: activeTab == AppTab.settings,
                onTap: () => onSelect(AppTab.settings),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LunarNavItem extends StatelessWidget {
  const _LunarNavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.shortcutHint,
    this.badgeCount = 0,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final String? shortcutHint;
  final int badgeCount;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final tile = InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: SizedBox(
        width: 58,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 140),
                  width: 44,
                  height: 36,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: selected ? c.accentSoft : Colors.transparent,
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(
                      color: selected ? c.accent.withValues(alpha: 0.35) : Colors.transparent,
                    ),
                  ),
                  child: Icon(icon, size: 20, color: selected ? c.accent : c.inkMuted),
                ),
                if (badgeCount > 0)
                  Positioned(
                    top: -3,
                    right: -4,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                      decoration: BoxDecoration(
                        color: const Color(0xFFDC2626),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '$badgeCount',
                        style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: Colors.white),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 3),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? c.ink : c.inkMuted,
              ),
            ),
          ],
        ),
      ),
    );
    return shortcutHint == null
        ? tile
        : Tooltip(message: '$label ($shortcutHint)', waitDuration: const Duration(milliseconds: 500), child: tile);
  }
}

class _LunarActionIcon extends StatelessWidget {
  const _LunarActionIcon({
    required this.tooltip,
    required this.onTap,
    required this.child,
    this.highlighted = false,
  });

  final String tooltip;
  final VoidCallback? onTap;
  final Widget child;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: highlighted ? c.surface : Colors.transparent,
        borderRadius: BorderRadius.circular(13),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(13),
          child: Container(
            width: 42,
            height: 42,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(13),
              border: Border.all(color: highlighted ? c.hairline : Colors.transparent),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}
