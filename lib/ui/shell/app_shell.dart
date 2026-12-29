import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../core/plan/conflict_detector.dart';
import '../../platform/android_share.dart';
import '../../platform/android_widget.dart';
import '../../platform/background_sync.dart';
import '../../platform/desktop_tray.dart';
import '../../state/app_controller.dart';
import '../../theme/ambient_starfield.dart';
import '../../theme/tokens.dart';
import '../courses/course_editor_sheet.dart';
import '../courses/courses_screen.dart';
import '../import/timetable_import_dialog.dart';
import '../radar/assessment_form_sheet.dart';
import '../radar/radar_screen.dart';
import '../schedule/custom_event_sheet.dart';
import '../schedule/schedule_screen.dart';
import '../settings/settings_screen.dart';
import '../shared/observatory_ui.dart';
import 'command_palette.dart';
import 'desktop_sidebar.dart';
import 'mobile_add_sheet.dart';
import 'mobile_floating_dock.dart';
import 'observatory_companion_pane.dart';
import 'shell_inspector_pane.dart';
import 'shell_inspector_sheets.dart';
import 'shell_shortcuts.dart';
import 'shell_status_banners.dart';

enum AppTab { radar, schedule, courses, settings }

/// Adaptive 3-tier shell (`<600px` Mobile nav bar, `600..1024px` Tablet rail,
/// `>1024px` Desktop sidebar + 2-pane live inspector + `Ctrl+K`/`Ctrl+N` shortcuts).
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> with WidgetsBindingObserver {
  AppTab _tab = AppTab.radar;
  Assessment? _selectedAssessment;
  ChangeEvent? _selectedChange;
  DateTime? _scheduleFocusDate;
  int _scheduleFocusSeq = 0;
  String? _focusedCourseId;
  int _courseFocusSeq = 0;
  late final BackgroundSyncController _bgSync;
  late final DesktopTrayService _tray;
  late final AndroidShareService _shareService;
  late final AndroidWidgetService _widgetService;
  bool _servicesSyncedOnce = false;
  (bool, bool, int, int, bool, String)? _lastTraySnapshot;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _tray = ref.read(desktopTrayServiceProvider)..attach(onSyncRequested: _triggerManualSync);
    _widgetService = AndroidWidgetService();
    _shareService = AndroidShareService()..attach(onEvent: _handleSharedImageEvent);
    _bgSync = BackgroundSyncController(
      onTriggerSync: () => ref.read(syncNotifierProvider.notifier).syncAllSources(manual: false),
      isSyncing: () => ref.read(syncNotifierProvider).valueOrNull?.isSyncing ?? false,
      hasConnectedSources: () {
        final s = ref.read(appControllerProvider).valueOrNull;
        return s != null && !s.isViewingArchived && (s.moodleConnected || s.gmailConnected || s.icsFeedUrls.isNotEmpty);
      },
    );
    final initial = ref.read(appControllerProvider).valueOrNull;
    if (initial != null) _syncPlatformServices(initial);
    WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) _shareService.consumeInitialShare(); });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      final current = ref.read(appControllerProvider).valueOrNull;
      if (current != null) _widgetService.sync(current);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _bgSync.dispose(); _tray.detach(); _shareService.detach();
    super.dispose();
  }

  void _syncPlatformServices(AppState s) {
    if (!_servicesSyncedOnce) { _servicesSyncedOnce = true; _bgSync.start(intervalMinutes: s.autoSyncMinutes); }
    else { _bgSync.updateInterval(s.autoSyncMinutes); }
    final conflicted = ConflictDetector.countActiveConflicts(s.assessments, DateTime.now());
    final authExpired = s.moodleAuthExpired || s.gmailAuthExpired;
    final nextUp = buildTrayNextUpSummary(s);
    final snap = (s.minimizeToTray, s.isSyncing, s.unseenChangeCount, conflicted, authExpired, nextUp);
    if (_lastTraySnapshot != snap) {
      _lastTraySnapshot = snap;
      _tray.configure(
        minimizeToTray: s.minimizeToTray, isSyncing: s.isSyncing, unseenChangeCount: s.unseenChangeCount,
        conflictedCount: conflicted, authExpired: authExpired, nextUpSummary: nextUp,
      );
    }
    _widgetService.sync(s);
  }

  Future<void> _handleSharedImageEvent(SharedImageEvent event) async {
    if (!mounted) return;
    await handleSharedImageIntake(
      context, event: event, semState: ref.read(semesterNotifierProvider).valueOrNull,
      onReturnToActive: () => ref.read(semesterNotifierProvider.notifier).returnToActiveSemester(),
    );
  }

  void _triggerManualSync() {
    if (ref.read(semesterNotifierProvider).valueOrNull?.isViewingArchived ?? false) return;
    _bgSync.recordSyncAttempt();
    ref.read(syncNotifierProvider.notifier).syncAllSources(manual: true);
  }

  void _openNewAssessment(AppState appState) {
    if (appState.isViewingArchived || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
    showAssessmentFormSheet(context);
  }

  void _openScheduleDate(DateTime d) => setState(() { _scheduleFocusDate = d; _scheduleFocusSeq++; _tab = AppTab.schedule; });
  void _openCourse(String cid) => setState(() { _focusedCourseId = cid; _courseFocusSeq++; _tab = AppTab.courses; });

  void _openPalette(AppState appState, bool dock) {
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
    showCommandPalette(
      context, appState: appState, onJumpTab: (t) => setState(() => _tab = t),
      onSelectAssessment: (a) => _inspectAssessment(a, dock), onSelectCourse: _openCourse,
      onSync: _triggerManualSync,
      onImportTimetable: () { if (!appState.isViewingArchived) showTimetableImport(context); },
      onAddAssessment: () => _openNewAssessment(appState),
      onAddCourse: () { if (!appState.isViewingArchived) showCourseEditorSheet(context); },
      onJumpToday: () => _openScheduleDate(DateTime.now()),
      onSwitchSemester: (id) {
        final sem = appState.semesters.firstWhere((s) => s.id == id);
        final n = ref.read(semesterNotifierProvider.notifier);
        sem.isArchived ? n.inspectSemester(id) : n.switchActiveSemester(id);
      },
      onSetTheme: (m) => ref.read(settingsNotifierProvider.notifier).setTheme(m),
    );
  }

  void _inspectAssessment(Assessment a, bool dock) => dock
      ? setState(() { _selectedAssessment = a; _selectedChange = null; })
      : showAssessmentInspectorSheet(context, a);

  void _inspectChange(ChangeEvent c, bool dock) => dock
      ? setState(() { _selectedChange = c; _selectedAssessment = null; })
      : showChangeInspectorSheet(context, c);

  void _toggleTheme(AppState appState) => ref.read(settingsNotifierProvider.notifier).setTheme(
    appState.themeMode == AppThemeMode.solarDawn ? AppThemeMode.obsidianNight : AppThemeMode.solarDawn,
  );

  @override
  Widget build(BuildContext context) {
    ref.listen<AsyncValue<AppState>>(appControllerProvider, (_, next) {
      final s = next.valueOrNull;
      if (s != null) _syncPlatformServices(s);
    });
    final appState = ref.watch(appControllerProvider).value ?? const AppState();
    final c = context.obs;
    final width = MediaQuery.sizeOf(context).width;
    final isDesktop = width >= 960;
    final isWideSidebar = width >= 1080;
    final isTablet = width >= 600 && !isDesktop;
    final dockInspector = isDesktop;
    final showCompanion = width >= 1180 && _tab == AppTab.radar;
    final liveSelected = _selectedAssessment == null
        ? null
        : appState.assessments.cast<Assessment?>().firstWhere((a) => a?.id == _selectedAssessment!.id, orElse: () => null);
    final liveChange = _selectedChange == null
        ? null
        : appState.changes.cast<ChangeEvent?>().firstWhere((ev) => ev?.id == _selectedChange!.id, orElse: () => null);
    final hasMobileBanner = !isDesktop && !isTablet && ShellStatusBanners.hasVisibleBanner(appState);
    void selectTab(AppTab t) => setState(() { if (t == AppTab.schedule) _scheduleFocusDate = null; _tab = t; });
    final tabBody = AmbientObservatoryBackdrop(
      mode: appState.themeMode,
      child: Stack(children: [
        Column(children: [
          ShellStatusBanners(onOpenSettings: () => setState(() => _tab = AppTab.settings)),
          Expanded(
            child: MediaQuery.removePadding(context: context, removeTop: hasMobileBanner, child: AnimatedSwitcher(
              duration: ObservatoryMotion.resolve(context, ObservatoryMotion.fast),
              switchInCurve: ObservatoryMotion.enterCurve, switchOutCurve: ObservatoryMotion.exitCurve,
              transitionBuilder: (child, anim) => ObservatoryMotion.isReduced(context)
                  ? child
                  : FadeTransition(opacity: anim, child: SlideTransition(
                      position: Tween<Offset>(begin: const Offset(0, 0.015), end: Offset.zero).animate(anim), child: child)),
              child: KeyedSubtree(
                key: ValueKey(_tab),
                child: switch (_tab) {
                  AppTab.radar => RadarScreen(
                    selectedId: liveSelected?.id,
                    onSelectAssessment: (a) => _inspectAssessment(a, dockInspector),
                    onSelectChange: (ev) => _inspectChange(ev, dockInspector),
                    onOpenSettings: () => setState(() => _tab = AppTab.settings),
                    onOpenSchedule: () => setState(() => _tab = AppTab.schedule),
                    onOpenScheduleDate: _openScheduleDate,
                    onOpenPalette: () => _openPalette(appState, dockInspector),
                  ),
                  AppTab.schedule => ScheduleScreen(
                    initialDate: _scheduleFocusDate, focusNonce: _scheduleFocusSeq,
                    onSelectAssessment: (a) => _inspectAssessment(a, dockInspector),
                  ),
                  AppTab.courses => CoursesScreen(
                    focusedCourseId: _focusedCourseId, focusNonce: _courseFocusSeq,
                    onSelectAssessment: (a) => _inspectAssessment(a, dockInspector),
                    onOpenPalette: () => _openPalette(appState, dockInspector),
                  ),
                  AppTab.settings => const SettingsScreen(),
                },
              ),
            )),
          ),
        ]),
        if (appState.isSyncing)
          Positioned(top: (!isDesktop && !isTablet) ? MediaQuery.paddingOf(context).top : 0, left: 0, right: 0, child: const ObservatorySyncHairline()),
      ]),
    );

    final inspectorPane = dockInspector
        ? ShellInspectorPane(
            width: width >= 1180 ? 360.0 : 320.0,
            assessment: liveSelected, change: liveSelected == null ? liveChange : null,
            idleCompanion: showCompanion
                ? ObservatoryCompanionPane(
                    appState: appState, onSelectDate: _openScheduleDate,
                    onSelectAssessment: (a) => _inspectAssessment(a, dockInspector),
                    onSelectChange: (ev) => _inspectChange(ev, dockInspector),
                    onMarkAllSeen: () => ref.read(radarNotifierProvider.notifier).markAllChangesSeen(),
                  )
                : null,
            onClose: () => setState(() { _selectedAssessment = null; _selectedChange = null; }),
          )
        : const SizedBox.shrink();

    return CallbackShortcuts(
      bindings: buildShellShortcuts(
        onOpenPalette: () => _openPalette(appState, dockInspector), onSync: _triggerManualSync,
        onNewAssessment: () => _openNewAssessment(appState), onSelectTab: (t) => setState(() => _tab = t),
        onEscape: () { if (_selectedAssessment != null || _selectedChange != null) setState(() { _selectedAssessment = null; _selectedChange = null; }); },
      ),
      child: Focus(autofocus: true, child: Scaffold(
        backgroundColor: c.canvas,
        body: isDesktop
            ? Row(children: [
                DesktopSidebar(
                  activeTab: _tab, appState: appState, expanded: isWideSidebar, onSelect: selectTab,
                  onOpenPalette: () => _openPalette(appState, dockInspector),
                  onSelectCourse: _openCourse,
                  onManageSemesters: () => setState(() => _tab = AppTab.settings),
                  onSync: _triggerManualSync, onToggleTheme: () => _toggleTheme(appState),
                ),
                VerticalDivider(width: 1, thickness: 1, color: c.hairline),
                Expanded(child: tabBody),
                inspectorPane,
              ])
            : isTablet
                ? SafeArea(child: Row(children: [
                    TabletCompactRail(
                      activeTab: _tab, appState: appState, onSelect: selectTab,
                      onOpenPalette: () => _openPalette(appState, dockInspector),
                      onSync: _triggerManualSync, onToggleTheme: () => _toggleTheme(appState),
                    ),
                    VerticalDivider(width: 1, thickness: 1, color: c.hairline),
                    Expanded(child: tabBody),
                    inspectorPane,
                  ]))
                : Stack(children: [
                    Positioned.fill(child: tabBody),
                    if (MediaQuery.viewInsetsOf(context).bottom < 100)
                      Positioned(left: 0, right: 0, bottom: 0, child: MobileFloatingDock(
                        activeTab: _tab, unseenCount: appState.unseenChangeCount, isReadOnly: appState.isViewingArchived,
                        onSelectTab: (t) => setState(() => _tab = t),
                        onTapFab: () => showMobileFabAddSheet(
                          context, activeTab: _tab,
                          onAddAssessment: () => _openNewAssessment(appState),
                          onAddCourse: () => showCourseEditorSheet(context),
                          onImportTimetable: () => showTimetableImport(context),
                          onAddPersonalEvent: () => showCustomEventSheet(context),
                        ),
                      )),
                  ]),
      )),
    );
  }
}
