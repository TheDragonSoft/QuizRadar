import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/celestial_sky.dart';
import '../../theme/tokens.dart';
import 'app_shell.dart';
import 'sidebar_week_preview.dart';
import 'sidebar_widgets.dart';

export 'tablet_rail.dart';

/// Full Celestial Observatory sidebar (`> 1024px`) with Semester Switcher pill,
/// `Ctrl+K` trigger, Mini Calendar, Week preview, and Sync status.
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
  });

  final AppTab activeTab;
  final AppState appState;
  final ValueChanged<AppTab> onSelect;
  final VoidCallback onOpenPalette;
  final ValueChanged<Assessment> onSelectAssessment;
  final ValueChanged<DateTime> onOpenScheduleDate;
  final VoidCallback onSync;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final hasSources = appState.moodleConnected ||
        appState.gmailConnected ||
        appState.icsFeedUrls.isNotEmpty;
    final canSync = !appState.isSyncing && !appState.isViewingArchived;

    return Material(
      color: c.rail,
      child: SizedBox(
        width: 236,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                child: Row(
                  children: [
                    ObservatoryEmblem(
                      mode: appState.themeMode,
                      size: 24,
                      isSyncing: appState.isSyncing,
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        'QuizRadar',
                        style: ObservatoryType.display(context, size: 19),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              SemesterSwitcherPill(onManageSemesters: () => onSelect(AppTab.settings)),
              const SizedBox(height: 8),
              Material(
                color: c.surface,
                borderRadius: ObservatoryRadius.chip,
                child: InkWell(
                  onTap: onOpenPalette,
                  borderRadius: ObservatoryRadius.chip,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      borderRadius: ObservatoryRadius.chip,
                      border: Border.all(color: c.hairline),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.search_rounded, size: 16, color: c.inkMuted),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text('Jump to…', style: TextStyle(fontSize: 12.5, color: c.inkMuted), maxLines: 1, overflow: TextOverflow.ellipsis),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: c.surfaceElevated,
                            borderRadius: BorderRadius.circular(5),
                            border: Border.all(color: c.hairline),
                          ),
                          child: Text('Ctrl+K', style: ObservatoryType.mono(context, size: 10)),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              _RailItem(icon: Icons.radar_rounded, label: 'Radar', shortcutHint: 'Ctrl+1', badgeCount: appState.unseenChangeCount, selected: activeTab == AppTab.radar, onTap: () => onSelect(AppTab.radar)),
              const SizedBox(height: 2),
              _RailItem(icon: Icons.calendar_view_week_rounded, label: 'Schedule', shortcutHint: 'Ctrl+2', selected: activeTab == AppTab.schedule, onTap: () => onSelect(AppTab.schedule)),
              const SizedBox(height: 2),
              _RailItem(icon: Icons.school_rounded, label: 'Courses', shortcutHint: 'Ctrl+3', selected: activeTab == AppTab.courses, onTap: () => onSelect(AppTab.courses)),
              const SizedBox(height: 10),
              Divider(height: 1, color: c.hairline),
              const SizedBox(height: 10),
              Expanded(
                child: LayoutBuilder(
                  builder: (ctx, constraints) => SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (constraints.maxHeight >= 340) ...[
                          MiniMonthCalendar(
                            assessments: appState.assessments,
                            onSelectDate: (date) {
                              final iso = '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
                              final hit = appState.assessments.cast<Assessment?>().firstWhere((a) => a?.dateIso == iso, orElse: () => null);
                              if (hit != null) {
                                onSelectAssessment(hit);
                              } else {
                                onOpenScheduleDate(date);
                              }
                            },
                          ),
                          const SizedBox(height: 12),
                          Divider(height: 1, color: c.hairline),
                          const SizedBox(height: 10),
                        ],
                        WeekSidebarPreview(appState: appState, onSelectAssessment: onSelectAssessment),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              if (hasSources)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      OutlinedButton.icon(
                        onPressed: canSync ? onSync : null,
                        icon: appState.isSyncing
                            ? SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: c.accent))
                            : const Icon(Icons.sync_rounded, size: 16),
                        label: Text(appState.isSyncing ? 'Syncing…' : 'Sync sources'),
                      ),
                      if (appState.lastSyncSummary != null && appState.lastSyncSummary!.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            appState.lastSyncSummary!,
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: ObservatoryType.mono(context, size: 10),
                          ),
                        ),
                    ],
                  ),
                ),
              _RailItem(icon: Icons.tune_rounded, label: 'Settings', shortcutHint: 'Ctrl+4', selected: activeTab == AppTab.settings, onTap: () => onSelect(AppTab.settings)),
            ],
          ),
        ),
      ),
    );
  }
}

class _RailItem extends StatelessWidget {
  const _RailItem({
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
    final tile = Material(
      color: selected ? c.accentSoft : Colors.transparent,
      borderRadius: ObservatoryRadius.chip,
      child: InkWell(
        borderRadius: ObservatoryRadius.chip,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          child: Row(
            children: [
              Icon(icon, size: 18, color: selected ? c.accent : c.inkMuted),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(fontSize: 13.5, fontWeight: selected ? FontWeight.w600 : FontWeight.w500, color: selected ? c.ink : c.inkMuted),
                ),
              ),
              if (badgeCount > 0)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(color: c.accent, borderRadius: BorderRadius.circular(99)),
                  child: Text('$badgeCount', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Theme.of(context).colorScheme.onPrimary)),
                ),
            ],
          ),
        ),
      ),
    );
    return shortcutHint == null
        ? tile
        : Tooltip(message: '$label ($shortcutHint)', waitDuration: const Duration(milliseconds: 600), child: tile);
  }
}
