import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/celestial_sky.dart';
import '../../theme/tokens.dart';
import '../shared/observatory_ui.dart';
import 'app_shell.dart';
import 'desktop_sidebar_items.dart';
import 'sidebar_week_preview.dart';

export 'tablet_rail.dart';

/// Native Desktop Observatory Sidebar (`224px` at `>= 1080px`, compact `72px`
/// icon rail at `960–1079px`) featuring Brand wordmark, Semester switcher,
/// `Ctrl+K` quick jump, full workspace navigation, `Subjects` quick-access,
/// and Sync / Theme footer.
class DesktopSidebar extends StatelessWidget {
  const DesktopSidebar({
    super.key,
    required this.activeTab,
    required this.appState,
    required this.onSelect,
    required this.onOpenPalette,
    required this.onSync,
    required this.onToggleTheme,
    this.expanded = true,
    this.onSelectCourse,
    this.onManageSemesters,
  });

  final AppTab activeTab;
  final AppState appState;
  final ValueChanged<AppTab> onSelect;
  final VoidCallback onOpenPalette;
  final VoidCallback onSync;
  final VoidCallback onToggleTheme;
  final bool expanded;
  final ValueChanged<String>? onSelectCourse;
  final VoidCallback? onManageSemesters;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final hasSources = appState.moodleConnected || appState.gmailConnected || appState.icsFeedUrls.isNotEmpty;
    final canSync = !appState.isSyncing && !appState.isViewingArchived;
    final isDark = appState.themeMode != AppThemeMode.solarDawn;
    final now = DateTime.now();

    if (!expanded) {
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
                  child: ObservatoryEmblem(mode: appState.themeMode, size: 32, isSyncing: appState.isSyncing),
                ),
                const SizedBox(height: 18),
                CompactRailNavItem(
                  icon: Icons.radar_rounded, label: 'Radar', shortcutHint: 'Ctrl+1',
                  badgeCount: appState.unseenChangeCount, selected: activeTab == AppTab.radar,
                  onTap: () => onSelect(AppTab.radar),
                ),
                const SizedBox(height: 6),
                CompactRailNavItem(
                  icon: Icons.calendar_view_week_rounded, label: 'Schedule', shortcutHint: 'Ctrl+2',
                  selected: activeTab == AppTab.schedule, onTap: () => onSelect(AppTab.schedule),
                ),
                const SizedBox(height: 6),
                CompactRailNavItem(
                  icon: Icons.school_rounded, label: 'Courses', shortcutHint: 'Ctrl+3',
                  selected: activeTab == AppTab.courses, onTap: () => onSelect(AppTab.courses),
                ),
                const Spacer(),
                if (hasSources)
                  IconButton(
                    tooltip: appState.isSyncing ? 'Syncing…' : 'Sync now (Ctrl+R)',
                    onPressed: canSync ? onSync : null,
                    icon: appState.isSyncing
                        ? ObservatorySpinner(size: 16, color: c.accent)
                        : Icon(Icons.sync_rounded, size: 18, color: c.inkMuted),
                  ),
                IconButton(
                  tooltip: isDark ? 'Switch to Solar Dawn' : 'Switch to Obsidian Night',
                  onPressed: onToggleTheme,
                  icon: Icon(isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded, size: 18, color: c.inkMuted),
                ),
                const SizedBox(height: 6),
                CompactRailNavItem(
                  icon: Icons.tune_rounded, label: 'Settings', shortcutHint: 'Ctrl+4',
                  selected: activeTab == AppTab.settings, onTap: () => onSelect(AppTab.settings),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Material(
      color: c.rail,
      child: SizedBox(
        width: 224,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
              child: Row(
                children: [
                  ObservatoryEmblem(mode: appState.themeMode, size: 28, isSyncing: appState.isSyncing),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'QuizRadar',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ObservatoryType.display(context, size: 16.5),
                    ),
                  ),
                ],
              ),
            ),
            if (onManageSemesters != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: SemesterSwitcherPill(onManageSemesters: onManageSemesters!),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
              child: SidebarSearchTrigger(onTap: onOpenPalette),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Column(
                children: [
                  SidebarNavRow(
                    icon: Icons.radar_rounded, label: 'Radar', shortcutHint: 'Ctrl+1',
                    badgeCount: appState.unseenChangeCount, selected: activeTab == AppTab.radar,
                    onTap: () => onSelect(AppTab.radar),
                  ),
                  const SizedBox(height: 2),
                  SidebarNavRow(
                    icon: Icons.calendar_view_week_rounded, label: 'Schedule', shortcutHint: 'Ctrl+2',
                    selected: activeTab == AppTab.schedule, onTap: () => onSelect(AppTab.schedule),
                  ),
                  const SizedBox(height: 2),
                  SidebarNavRow(
                    icon: Icons.school_rounded, label: 'Courses', shortcutHint: 'Ctrl+3',
                    selected: activeTab == AppTab.courses, onTap: () => onSelect(AppTab.courses),
                  ),
                  const SizedBox(height: 2),
                  SidebarNavRow(
                    icon: Icons.tune_rounded, label: 'Settings', shortcutHint: 'Ctrl+4',
                    selected: activeTab == AppTab.settings, onTap: () => onSelect(AppTab.settings),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Divider(height: 1, indent: 14, endIndent: 14, color: c.hairline),
            if (appState.courses.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
                child: Text(
                  'Subjects',
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: c.inkMuted),
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                  children: [
                    for (final course in appState.courses)
                      SidebarSubjectRow(
                        course: course,
                        dueCount: appState.assessments.where((a) =>
                            a.courseId == course.id &&
                            a.effectiveLifecycleState != AssessmentLifecycleState.dismissed &&
                            a.effectiveLifecycleState != AssessmentLifecycleState.submitted &&
                            a.effectiveLifecycleState != AssessmentLifecycleState.graded &&
                            a.isUpcomingAt(now)).length,
                        onTap: () => onSelectCourse?.call(course.id),
                      ),
                  ],
                ),
              ),
            ] else
              const Spacer(),
            Divider(height: 1, color: c.hairline),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
              child: Row(
                children: [
                  if (hasSources)
                    Expanded(
                      child: ObservatoryHoverTile(
                        onTap: canSync ? onSync : null,
                        borderRadius: ObservatoryRadius.chip,
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                        child: Row(
                          children: [
                            appState.isSyncing
                                ? ObservatorySpinner(size: 14, color: c.accent)
                                : Icon(Icons.sync_rounded, size: 15, color: canSync ? c.inkMuted : c.hairlineStrong),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                appState.isSyncing
                                    ? 'Syncing…'
                                    : (appState.lastSyncSummary?.isNotEmpty == true ? appState.lastSyncSummary! : 'Sync now'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 11.5, color: c.inkMuted),
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    const Spacer(),
                  IconButton(
                    tooltip: isDark ? 'Switch to Solar Dawn' : 'Switch to Obsidian Night',
                    constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                    onPressed: onToggleTheme,
                    icon: Icon(
                      isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
                      size: 17,
                      color: c.inkMuted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
