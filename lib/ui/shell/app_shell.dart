import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/celestial_sky.dart';
import '../../theme/tokens.dart';
import '../courses/courses_screen.dart';
import '../detail/detail_inspector.dart';
import '../radar/radar_screen.dart';
import '../schedule/schedule_screen.dart';
import '../settings/settings_screen.dart';
import 'sidebar_widgets.dart';

enum AppTab { radar, schedule, courses, settings }

class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  AppTab _tab = AppTab.radar;
  Assessment? _selectedAssessment;
  ChangeEvent? _selectedChange;
  DateTime? _scheduleFocusDate;
  int _scheduleFocusSeq = 0;

  void _inspectAssessment(Assessment a, bool isWide) {
    if (isWide) {
      setState(() {
        _selectedAssessment = a;
        _selectedChange = null;
      });
    } else {
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => DraggableScrollableSheet(
          initialChildSize: 0.78,
          minChildSize: 0.45,
          maxChildSize: 0.94,
          builder: (ctx, scrollController) => Container(
            decoration: BoxDecoration(
              color: ctx.obs.surface,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
              border: Border.all(color: ctx.obs.hairline),
            ),
            child: AssessmentInspector(
              assessment: a,
              scrollController: scrollController,
              onClose: () => Navigator.of(ctx).pop(),
            ),
          ),
        ),
      );
    }
  }

  void _inspectChange(ChangeEvent c, bool isWide) {
    if (isWide) {
      setState(() {
        _selectedChange = c;
        _selectedAssessment = null;
      });
    } else {
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (ctx) => Container(
          decoration: BoxDecoration(
            color: ctx.obs.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            border: Border.all(color: ctx.obs.hairline),
          ),
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          child: SingleChildScrollView(
            child: ChangeInspector(
              event: c,
              onClose: () => Navigator.of(ctx).pop(),
            ),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final appState = ref.watch(appControllerProvider).value ?? const AppState();
    final c = context.obs;
    final width = MediaQuery.sizeOf(context).width;
    final isWide = width >= 960;

    // Keep selected assessment fresh after topic toggles or syncs.
    final liveSelected = _selectedAssessment == null
        ? null
        : appState.assessments.cast<Assessment?>().firstWhere(
              (a) => a?.id == _selectedAssessment!.id,
              orElse: () => _selectedAssessment,
            );

    final body = switch (_tab) {
      AppTab.radar => RadarScreen(
        selectedId: liveSelected?.id,
        onSelectAssessment: (a) => _inspectAssessment(a, isWide),
        onSelectChange: (ev) => _inspectChange(ev, isWide),
        onOpenSettings: () => setState(() => _tab = AppTab.settings),
        onOpenSchedule: () => setState(() => _tab = AppTab.schedule),
      ),
      AppTab.schedule => ScheduleScreen(
        initialDate: _scheduleFocusDate,
        focusNonce: _scheduleFocusSeq,
        onSelectAssessment: (a) => _inspectAssessment(a, isWide),
      ),
      AppTab.courses => CoursesScreen(
        onSelectAssessment: (a) => _inspectAssessment(a, isWide),
      ),
      AppTab.settings => const SettingsScreen(),
    };

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.digit1): () =>
            setState(() => _tab = AppTab.radar),
        const SingleActivator(LogicalKeyboardKey.digit2): () =>
            setState(() => _tab = AppTab.schedule),
        const SingleActivator(LogicalKeyboardKey.digit3): () =>
            setState(() => _tab = AppTab.courses),
        const SingleActivator(LogicalKeyboardKey.escape): () => setState(() {
              _selectedAssessment = null;
              _selectedChange = null;
            }),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: c.canvas,
          body: isWide
              ? Row(
                  children: [
                    _DesktopRail(
                      activeTab: _tab,
                      appState: appState,
                      onSelect: (t) => setState(() {
                        if (t == AppTab.schedule) _scheduleFocusDate = null;
                        _tab = t;
                      }),
                      onSelectAssessment: (a) => _inspectAssessment(a, isWide),
                      onOpenScheduleDate: (d) => setState(() {
                        _scheduleFocusDate = d;
                        _scheduleFocusSeq++;
                        _tab = AppTab.schedule;
                      }),
                      onSync: () =>
                          ref.read(appControllerProvider.notifier).syncAllSources(),
                    ),
                    VerticalDivider(width: 1, thickness: 1, color: c.hairline),
                    Expanded(child: body),
                    if (liveSelected != null || _selectedChange != null) ...[
                      VerticalDivider(width: 1, thickness: 1, color: c.hairline),
                      SizedBox(
                        width: 390,
                        child: Material(
                          color: c.surface,
                          child: liveSelected != null
                              ? AssessmentInspector(
                                  assessment: liveSelected,
                                  onClose: () =>
                                      setState(() => _selectedAssessment = null),
                                )
                              : SingleChildScrollView(
                                  child: ChangeInspector(
                                    event: _selectedChange!,
                                    onClose: () =>
                                        setState(() => _selectedChange = null),
                                  ),
                                ),
                        ),
                      ),
                    ],
                  ],
                )
              : SafeArea(child: body),
          bottomNavigationBar: isWide
              ? null
              : NavigationBar(
                  selectedIndex: _tab.index,
                  height: 64,
                  onDestinationSelected: (idx) =>
                      setState(() => _tab = AppTab.values[idx]),
                  destinations: [
                    NavigationDestination(
                      icon: Badge(
                        isLabelVisible: appState.unseenChangeCount > 0,
                        label: Text('${appState.unseenChangeCount}'),
                        child: const Icon(Icons.radar_outlined),
                      ),
                      selectedIcon: Badge(
                        isLabelVisible: appState.unseenChangeCount > 0,
                        label: Text('${appState.unseenChangeCount}'),
                        child: const Icon(Icons.radar),
                      ),
                      label: 'Radar',
                    ),
                    const NavigationDestination(
                      icon: Icon(Icons.calendar_view_week_outlined),
                      selectedIcon: Icon(Icons.calendar_view_week),
                      label: 'Schedule',
                    ),
                    const NavigationDestination(
                      icon: Icon(Icons.school_outlined),
                      selectedIcon: Icon(Icons.school),
                      label: 'Courses',
                    ),
                    const NavigationDestination(
                      icon: Icon(Icons.tune_outlined),
                      selectedIcon: Icon(Icons.tune),
                      label: 'Settings',
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

class _DesktopRail extends StatelessWidget {
  const _DesktopRail({
    required this.activeTab,
    required this.appState,
    required this.onSelect,
    required this.onSelectAssessment,
    required this.onOpenScheduleDate,
    required this.onSync,
  });

  final AppTab activeTab;
  final AppState appState;
  final ValueChanged<AppTab> onSelect;
  final ValueChanged<Assessment> onSelectAssessment;
  final ValueChanged<DateTime> onOpenScheduleDate;
  final VoidCallback onSync;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return Material(
      color: c.rail,
      child: SizedBox(
        width: 248,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 18, 14, 14),
          child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            child: Row(
              children: [
                ObservatoryEmblem(mode: appState.themeMode, size: 22),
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
          const SizedBox(height: 14),
          _RailItem(
            icon: Icons.radar_rounded,
            label: 'Radar',
            badgeCount: appState.unseenChangeCount,
            selected: activeTab == AppTab.radar,
            onTap: () => onSelect(AppTab.radar),
          ),
          const SizedBox(height: 3),
          _RailItem(
            icon: Icons.calendar_view_week_rounded,
            label: 'Schedule',
            selected: activeTab == AppTab.schedule,
            onTap: () => onSelect(AppTab.schedule),
          ),
          const SizedBox(height: 3),
          _RailItem(
            icon: Icons.school_rounded,
            label: 'Courses',
            selected: activeTab == AppTab.courses,
            onTap: () => onSelect(AppTab.courses),
          ),
          const SizedBox(height: 12),
          Divider(height: 1, color: c.hairline),
          const SizedBox(height: 12),
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  MiniMonthCalendar(
                    assessments: appState.assessments,
                    onSelectDate: (date) {
                      final iso =
                          '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
                      final hit = appState.assessments
                          .cast<Assessment?>()
                          .firstWhere((a) => a?.dateIso == iso, orElse: () => null);
                      if (hit != null) {
                        onSelectAssessment(hit);
                      } else {
                        onOpenScheduleDate(date);
                      }
                    },
                  ),
                  const SizedBox(height: 14),
                  Divider(height: 1, color: c.hairline),
                  const SizedBox(height: 12),
                  WeekSidebarPreview(
                    appState: appState,
                    onSelectAssessment: onSelectAssessment,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          if (appState.moodleConnected ||
              appState.gmailConnected ||
              appState.icsFeedUrls.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: appState.isSyncing ? null : onSync,
                  icon: appState.isSyncing
                      ? SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: c.accent,
                          ),
                        )
                      : const Icon(Icons.sync_rounded, size: 16),
                  label: Text(appState.isSyncing ? 'Syncing…' : 'Sync sources'),
                ),
              ),
            ),
          _RailItem(
            icon: Icons.tune_rounded,
            label: 'Settings',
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

class _RailItem extends StatelessWidget {
  const _RailItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.badgeCount = 0,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final int badgeCount;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return Material(
      color: selected ? c.accentSoft : Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Icon(icon, size: 18, color: selected ? c.accent : c.inkMuted),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: selected ? c.ink : c.inkMuted,
                  ),
                ),
              ),
              if (badgeCount > 0)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: c.accent,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    '$badgeCount',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: Theme.of(context).colorScheme.onPrimary,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
