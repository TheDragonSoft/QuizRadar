import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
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
import 'shell_inspector_pane.dart';
import 'shell_inspector_sheets.dart';
import 'shell_platform_coordinator.dart';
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
  final Set<AppTab> _mountedTabs = {AppTab.radar};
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
  late final ShellPlatformCoordinator _platformCoordinator;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _tray = ref.read(desktopTrayServiceProvider);
    _tray.attach(onSyncRequested: _triggerManualSync);
    _widgetService = AndroidWidgetService();
    _shareService = AndroidShareService();
    _shareService.attach(onEvent: _handleSharedImageEvent);
    _bgSync = BackgroundSyncController(
      onTriggerSync: () => ref.read(syncNotifierProvider.notifier).syncAllSources(manual: false),
      isSyncing: () => ref.read(syncNotifierProvider).valueOrNull?.isSyncing ?? false,
      hasConnectedSources: () {
        final s = ref.read(appControllerProvider).valueOrNull;
        if (s == null || s.isViewingArchived) return false;
        return s.moodleConnected || s.gmailConnected || s.icsFeedUrls.isNotEmpty;
      },
    );
    _platformCoordinator = ShellPlatformCoordinator(
      bgSync: _bgSync, tray: _tray, widgetService: _widgetService,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final initial = ref.read(appControllerProvider).valueOrNull;
      if (initial != null) _platformCoordinator.sync(initial);
      _shareService.consumeInitialShare();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || !AndroidWidgetService.isSupported) return;
    final current = ref.read(appControllerProvider).valueOrNull;
    if (current != null) _widgetService.sync(current);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _bgSync.dispose(); _tray.detach(); _shareService.detach();
    super.dispose();
  }

  void _selectTab(AppTab t) => setState(() { _mountedTabs.add(t); _tab = t; });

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

  void _openNewAssessment() {
    final isArchived = ref.read(semesterNotifierProvider).valueOrNull?.isViewingArchived ?? false;
    if (isArchived || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
    showAssessmentFormSheet(context);
  }

  void _openPalette(bool dockInspector) {
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
    final appState = ref.read(appControllerProvider).valueOrNull ?? const AppState();
    showCommandPalette(
      context, appState: appState, onJumpTab: _selectTab,
      onSelectAssessment: (a) => _inspectAssessment(a, dockInspector),
      onSelectCourse: (courseId) => setState(() {
        _focusedCourseId = courseId; _courseFocusSeq++; _mountedTabs.add(AppTab.courses); _tab = AppTab.courses;
      }),
      onSync: _triggerManualSync,
      onImportTimetable: () { if (!appState.isViewingArchived) showTimetableImport(context); },
      onAddAssessment: _openNewAssessment,
      onAddCourse: () { if (!appState.isViewingArchived) showCourseEditorSheet(context); },
      onJumpToday: () => setState(() {
        _scheduleFocusDate = DateTime.now(); _scheduleFocusSeq++; _mountedTabs.add(AppTab.schedule); _tab = AppTab.schedule;
      }),
      onSwitchSemester: (semId) {
        final sem = appState.semesters.firstWhere((s) => s.id == semId);
        final notifier = ref.read(semesterNotifierProvider.notifier);
        if (sem.isArchived) { notifier.inspectSemester(semId); } else { notifier.switchActiveSemester(semId); }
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

  void _toggleTheme(AppThemeMode current) => ref.read(settingsNotifierProvider.notifier).setTheme(
    current == AppThemeMode.solarDawn ? AppThemeMode.obsidianNight : AppThemeMode.solarDawn,
  );

  Widget _buildTab(AppTab tab, Assessment? liveSelected, bool dockInspector) => switch (tab) {
    AppTab.radar => RadarScreen(
      selectedId: liveSelected?.id,
      onSelectAssessment: (a) => _inspectAssessment(a, dockInspector),
      onSelectChange: (ev) => _inspectChange(ev, dockInspector),
      onOpenSettings: () => _selectTab(AppTab.settings),
      onOpenSchedule: () => _selectTab(AppTab.schedule),
      onOpenScheduleDate: (d) => setState(() {
        _scheduleFocusDate = d; _scheduleFocusSeq++; _mountedTabs.add(AppTab.schedule); _tab = AppTab.schedule;
      }),
      onOpenPalette: () => _openPalette(dockInspector),
    ),
    AppTab.schedule => ScheduleScreen(
      initialDate: _scheduleFocusDate, focusNonce: _scheduleFocusSeq,
      onSelectAssessment: (a) => _inspectAssessment(a, dockInspector),
    ),
    AppTab.courses => CoursesScreen(
      focusedCourseId: _focusedCourseId, focusNonce: _courseFocusSeq,
      onSelectAssessment: (a) => _inspectAssessment(a, dockInspector),
      onOpenPalette: () => _openPalette(dockInspector),
    ),
    AppTab.settings => const SettingsScreen(),
  };

  @override
  Widget build(BuildContext context) {
    ref.listen<AsyncValue<AppState>>(appControllerProvider, (_, next) {
      final s = next.valueOrNull;
      if (s != null) _platformCoordinator.sync(s);
    });
    final (themeMode, hasIcs, upgradedFromV6) = ref.watch(settingsNotifierProvider.select((s) => (
      s.valueOrNull?.themeMode ?? AppThemeMode.obsidianNight,
      s.valueOrNull?.icsSubscriptions.isNotEmpty ?? false, s.valueOrNull?.upgradedFromV6 ?? false,
    )));
    final (isSyncing, moodleExp, gmailExp) = ref.watch(syncNotifierProvider.select((s) => (
      s.valueOrNull?.isSyncing ?? false, s.valueOrNull?.moodleAuthExpired ?? false, s.valueOrNull?.gmailAuthExpired ?? false,
    )));
    final isViewingArchived = ref.watch(semesterNotifierProvider.select((s) => s.valueOrNull?.isViewingArchived ?? false));
    final hasAuthSources = ref.watch(authNotifierProvider.select((a) =>
      (a.valueOrNull?.moodleConnected ?? false) || (a.valueOrNull?.gmailConnected ?? false),
    ));
    final unseenChangeCount = ref.watch(radarNotifierProvider.select((r) => r.valueOrNull?.changes.where((e) => !e.seen).length ?? 0));
    final liveSelected = _selectedAssessment == null ? null : ref.watch(radarNotifierProvider.select(
      (r) => r.valueOrNull?.assessments.cast<Assessment?>().firstWhere((a) => a?.id == _selectedAssessment!.id, orElse: () => null),
    ));
    final hasSources = hasAuthSources || hasIcs;
    final c = context.obs;
    final width = MediaQuery.sizeOf(context).width;
    final isDesktop = width >= 960;
    final isTablet = width >= 600 && !isDesktop;
    final dockInspector = width >= 960;
    final hasMobileBanner = !isDesktop && !isTablet && (isViewingArchived || moodleExp || gmailExp || upgradedFromV6);
    final tabBody = AmbientObservatoryBackdrop(
      mode: themeMode,
      child: Stack(children: [
        Column(children: [
          ShellStatusBanners(onOpenSettings: () => _selectTab(AppTab.settings)),
          Expanded(
            child: MediaQuery.removePadding(
              context: context, removeTop: hasMobileBanner,
              child: IndexedStack(index: _tab.index, children: [
                for (final tab in AppTab.values)
                  _mountedTabs.contains(tab)
                      ? TickerMode(enabled: _tab == tab, child: _buildTab(tab, liveSelected, dockInspector))
                      : const SizedBox.shrink(),
              ]),
            ),
          ),
        ]),
        if (isSyncing)
          Positioned(top: (!isDesktop && !isTablet) ? MediaQuery.paddingOf(context).top : 0, left: 0, right: 0, child: const ObservatorySyncHairline()),
      ]),
    );

    final inspectorPane = dockInspector
        ? ShellInspectorPane(
            width: width >= 1180 ? 390.0 : (isDesktop ? 340.0 : 320.0),
            assessment: liveSelected, change: liveSelected == null ? _selectedChange : null,
            onClose: () => setState(() { _selectedAssessment = null; _selectedChange = null; }),
          )
        : const SizedBox.shrink();

    return CallbackShortcuts(
      bindings: buildShellShortcuts(
        onOpenPalette: () => _openPalette(dockInspector), onSync: _triggerManualSync,
        onNewAssessment: _openNewAssessment, onSelectTab: _selectTab,
        onEscape: () { if (_selectedAssessment != null || _selectedChange != null) setState(() { _selectedAssessment = null; _selectedChange = null; }); },
      ),
      child: Focus(autofocus: true, child: Scaffold(
        backgroundColor: c.canvas,
        body: isDesktop
            ? Row(children: [
                DesktopSidebar(
                  activeTab: _tab, themeMode: themeMode, isSyncing: isSyncing,
                  isViewingArchived: isViewingArchived, hasSources: hasSources, unseenChangeCount: unseenChangeCount,
                  onSelect: (t) => setState(() { if (t == AppTab.schedule) _scheduleFocusDate = null; _mountedTabs.add(t); _tab = t; }),
                  onOpenPalette: () => _openPalette(dockInspector),
                  onSelectAssessment: (a) => _inspectAssessment(a, dockInspector),
                  onOpenScheduleDate: (d) => setState(() { _scheduleFocusDate = d; _scheduleFocusSeq++; _mountedTabs.add(AppTab.schedule); _tab = AppTab.schedule; }),
                  onSync: _triggerManualSync, onToggleTheme: () => _toggleTheme(themeMode),
                ),
                VerticalDivider(width: 1, thickness: 1, color: c.hairline),
                Expanded(child: tabBody),
                inspectorPane,
              ])
            : isTablet
                ? SafeArea(child: Row(children: [
                    TabletCompactRail(
                      activeTab: _tab, themeMode: themeMode, isSyncing: isSyncing,
                      isViewingArchived: isViewingArchived, hasSources: hasSources, unseenChangeCount: unseenChangeCount,
                      onSelect: (t) => setState(() { if (t == AppTab.schedule) _scheduleFocusDate = null; _mountedTabs.add(t); _tab = t; }),
                      onOpenPalette: () => _openPalette(dockInspector),
                      onSync: _triggerManualSync, onToggleTheme: () => _toggleTheme(themeMode),
                    ),
                    VerticalDivider(width: 1, thickness: 1, color: c.hairline),
                    Expanded(child: tabBody),
                    inspectorPane,
                  ]))
                : Stack(children: [
                    Positioned.fill(child: tabBody),
                    if (MediaQuery.viewInsetsOf(context).bottom < 100)
                      Positioned(left: 0, right: 0, bottom: 0, child: MobileFloatingDock(
                        activeTab: _tab, unseenCount: unseenChangeCount, isReadOnly: isViewingArchived,
                        onSelectTab: _selectTab,
                        onTapFab: () => showMobileFabAddSheet(
                          context, activeTab: _tab,
                          onAddAssessment: _openNewAssessment,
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
