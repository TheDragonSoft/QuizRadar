import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
import '../detail/detail_inspector.dart';
import '../import/timetable_import_dialog.dart';
import '../radar/assessment_form_sheet.dart';
import '../radar/radar_screen.dart';
import '../schedule/schedule_screen.dart';
import '../settings/settings_screen.dart';
import 'command_palette.dart';
import 'desktop_sidebar.dart';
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
    final initial = ref.read(appControllerProvider).valueOrNull;
    if (initial != null) _syncPlatformServices(initial);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _shareService.consumeInitialShare();
    });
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
    _bgSync.dispose();
    _tray.detach();
    _shareService.detach();
    super.dispose();
  }

  void _syncPlatformServices(AppState s) {
    if (!_servicesSyncedOnce) {
      _servicesSyncedOnce = true;
      _bgSync.start(intervalMinutes: s.autoSyncMinutes);
    } else {
      _bgSync.updateInterval(s.autoSyncMinutes);
    }
    final conflictedCount = s.assessments.where((a) => a.effectiveLifecycleState == AssessmentLifecycleState.conflicted).length;
    final authExpired = s.moodleAuthExpired || s.gmailAuthExpired;
    final nextUp = buildTrayNextUpSummary(s);
    final snapshot = (s.minimizeToTray, s.isSyncing, s.unseenChangeCount, conflictedCount, authExpired, nextUp);
    if (_lastTraySnapshot != snapshot) {
      _lastTraySnapshot = snapshot;
      _tray.configure(
        minimizeToTray: s.minimizeToTray, isSyncing: s.isSyncing, unseenChangeCount: s.unseenChangeCount,
        conflictedCount: conflictedCount, authExpired: authExpired, nextUpSummary: nextUp,
      );
    }
    _widgetService.sync(s);
  }

  Future<void> _handleSharedImageEvent(SharedImageEvent event) async {
    if (!mounted) return;
    await handleSharedImageIntake(
      context,
      event: event,
      semState: ref.read(semesterNotifierProvider).valueOrNull,
      onReturnToActive: () => ref.read(semesterNotifierProvider.notifier).returnToActiveSemester(),
    );
  }

  void _triggerManualSync() {
    if (ref.read(semesterNotifierProvider).valueOrNull?.isViewingArchived ?? false) return;
    _bgSync.recordSyncAttempt();
    ref.read(syncNotifierProvider.notifier).syncAllSources(manual: true);
  }

  void _openNewAssessment(AppState appState) {
    if (appState.isViewingArchived) return;
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
    showAssessmentFormSheet(context);
  }

  void _openPalette(AppState appState, bool dockInspector) {
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
    showCommandPalette(
      context, appState: appState,
      onJumpTab: (t) => setState(() => _tab = t),
      onSelectAssessment: (a) => _inspectAssessment(a, dockInspector),
      onSelectCourse: (courseId) => setState(() {
        _focusedCourseId = courseId; _courseFocusSeq++; _tab = AppTab.courses;
      }),
      onSync: _triggerManualSync,
      onImportTimetable: () { if (!appState.isViewingArchived) showTimetableImport(context); },
      onAddAssessment: () => _openNewAssessment(appState),
      onAddCourse: () { if (!appState.isViewingArchived) showCourseEditorSheet(context); },
      onJumpToday: () => setState(() {
        _scheduleFocusDate = DateTime.now(); _scheduleFocusSeq++; _tab = AppTab.schedule;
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
    final isTablet = width >= 600 && !isDesktop;
    final dockInspector = width >= 820;

    final liveSelected = _selectedAssessment == null
        ? null
        : appState.assessments.cast<Assessment?>().firstWhere((a) => a?.id == _selectedAssessment!.id, orElse: () => null);

    final tabBody = AmbientObservatoryBackdrop(
      mode: appState.themeMode,
      child: Column(children: [
        ShellStatusBanners(onOpenSettings: () => setState(() => _tab = AppTab.settings)),
        Expanded(
          child: AnimatedSwitcher(
            duration: (MediaQuery.maybeDisableAnimationsOf(context) ?? false) ? Duration.zero : const Duration(milliseconds: 170),
            child: KeyedSubtree(
              key: ValueKey(_tab),
              child: switch (_tab) {
                AppTab.radar => RadarScreen(
                  selectedId: liveSelected?.id,
                  onSelectAssessment: (a) => _inspectAssessment(a, dockInspector),
                  onSelectChange: (ev) => _inspectChange(ev, dockInspector),
                  onOpenSettings: () => setState(() => _tab = AppTab.settings),
                  onOpenSchedule: () => setState(() => _tab = AppTab.schedule),
                ),
                AppTab.schedule => ScheduleScreen(
                  initialDate: _scheduleFocusDate,
                  focusNonce: _scheduleFocusSeq,
                  onSelectAssessment: (a) => _inspectAssessment(a, dockInspector),
                ),
                AppTab.courses => CoursesScreen(
                  focusedCourseId: _focusedCourseId,
                  focusNonce: _courseFocusSeq,
                  onSelectAssessment: (a) => _inspectAssessment(a, dockInspector),
                ),
                AppTab.settings => const SettingsScreen(),
              },
            ),
          ),
        ),
      ]),
    );

    final inspectorPane = (dockInspector && (liveSelected != null || _selectedChange != null))
        ? [
            VerticalDivider(width: 1, thickness: 1, color: c.hairline),
            SizedBox(
              width: width >= 1180 ? 390.0 : (isDesktop ? 340.0 : 320.0),
              child: Material(
                color: c.surface,
                child: liveSelected != null
                    ? AssessmentInspector(assessment: liveSelected, onClose: () => setState(() => _selectedAssessment = null))
                    : SingleChildScrollView(child: ChangeInspector(event: _selectedChange!, onClose: () => setState(() => _selectedChange = null))),
              ),
            ),
          ]
        : const <Widget>[];

    return CallbackShortcuts(
      bindings: buildShellShortcuts(
        onOpenPalette: () => _openPalette(appState, dockInspector),
        onSync: _triggerManualSync,
        onNewAssessment: () => _openNewAssessment(appState),
        onSelectTab: (t) => setState(() => _tab = t),
        onEscape: () { if (_selectedAssessment != null || _selectedChange != null) setState(() { _selectedAssessment = null; _selectedChange = null; }); },
      ),
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: c.canvas,
          body: isDesktop
              ? Row(children: [
                  DesktopSidebar(
                    activeTab: _tab, appState: appState,
                    onSelect: (t) => setState(() { if (t == AppTab.schedule) _scheduleFocusDate = null; _tab = t; }),
                    onOpenPalette: () => _openPalette(appState, dockInspector),
                    onSelectAssessment: (a) => _inspectAssessment(a, dockInspector),
                    onOpenScheduleDate: (d) => setState(() { _scheduleFocusDate = d; _scheduleFocusSeq++; _tab = AppTab.schedule; }),
                    onSync: _triggerManualSync,
                  ),
                  VerticalDivider(width: 1, thickness: 1, color: c.hairline),
                  Expanded(child: tabBody),
                  ...inspectorPane,
                ])
              : isTablet
                  ? SafeArea(child: Row(children: [
                      TabletCompactRail(
                        activeTab: _tab, appState: appState,
                        onSelect: (t) => setState(() { if (t == AppTab.schedule) _scheduleFocusDate = null; _tab = t; }),
                        onOpenPalette: () => _openPalette(appState, dockInspector),
                        onSync: _triggerManualSync,
                      ),
                      VerticalDivider(width: 1, thickness: 1, color: c.hairline),
                      Expanded(child: tabBody),
                      ...inspectorPane,
                    ]))
                  : SafeArea(child: tabBody),
          bottomNavigationBar: (isDesktop || isTablet) ? null : NavigationBar(
            selectedIndex: _tab.index, height: 64,
            onDestinationSelected: (idx) { HapticFeedback.selectionClick(); setState(() => _tab = AppTab.values[idx]); },
            destinations: [
              NavigationDestination(
                icon: Badge(isLabelVisible: appState.unseenChangeCount > 0, label: Text('${appState.unseenChangeCount}'), child: const Icon(Icons.radar_outlined)),
                selectedIcon: Badge(isLabelVisible: appState.unseenChangeCount > 0, label: Text('${appState.unseenChangeCount}'), child: const Icon(Icons.radar)),
                label: 'Radar',
              ),
              const NavigationDestination(icon: Icon(Icons.calendar_view_week_outlined), selectedIcon: Icon(Icons.calendar_view_week), label: 'Schedule'),
              const NavigationDestination(icon: Icon(Icons.school_outlined), selectedIcon: Icon(Icons.school), label: 'Courses'),
              const NavigationDestination(icon: Icon(Icons.tune_outlined), selectedIcon: Icon(Icons.tune), label: 'Settings'),
            ],
          ),
        ),
      ),
    );
  }
}
