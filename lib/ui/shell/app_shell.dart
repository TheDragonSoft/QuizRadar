import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../platform/android_share.dart';
import '../../platform/android_widget.dart';
import '../../platform/background_sync.dart';
import '../../platform/desktop_tray.dart';
import '../../state/app_controller.dart';
import '../../theme/celestial_sky.dart';
import '../../theme/tokens.dart';
import '../courses/courses_screen.dart';
import '../detail/detail_inspector.dart';
import '../import/timetable_import_dialog.dart';
import '../radar/radar_screen.dart';
import '../schedule/schedule_screen.dart';
import '../settings/settings_screen.dart';
import 'command_palette.dart';
import 'sidebar_widgets.dart';

enum AppTab { radar, schedule, courses, settings }

/// Adaptive 3-tier shell:
/// - `< 600px` (Phone): Bottom `NavigationBar` + modal bottom sheet inspector
/// - `600..959px` (Android Tablet): Compact `NavigationRail` + inline/side inspector
/// - `>= 960px` (Windows Desktop): Full Celestial Observatory sidebar + persistent
///   right-hand inspector + `Ctrl+K` command palette & keyboard shortcuts.
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell>
    with WidgetsBindingObserver {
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
  (bool, bool, int)? _lastTraySnapshot;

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
      onTriggerSync: () =>
          ref.read(appControllerProvider.notifier).syncAllSources(),
      isSyncing: () =>
          ref.read(appControllerProvider).value?.isSyncing ?? false,
      hasConnectedSources: () {
        final s = ref.read(appControllerProvider).value;
        if (s == null) return false;
        return s.moodleConnected ||
            s.gmailConnected ||
            s.icsFeedUrls.isNotEmpty;
      },
    );

    final initial = ref.read(appControllerProvider).value;
    if (initial != null) {
      _syncPlatformServices(initial);
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _shareService.consumeInitialShare();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      final current = ref.read(appControllerProvider).value;
      if (current != null) {
        _widgetService.sync(current);
      }
    }
  }

  void _syncPlatformServices(AppState s) {
    if (!_servicesSyncedOnce) {
      _servicesSyncedOnce = true;
      _bgSync.start(intervalMinutes: s.autoSyncMinutes);
    } else {
      _bgSync.updateInterval(s.autoSyncMinutes);
    }

    final snapshot = (s.minimizeToTray, s.isSyncing, s.unseenChangeCount);
    if (_lastTraySnapshot != snapshot) {
      _lastTraySnapshot = snapshot;
      _tray.configure(
        minimizeToTray: s.minimizeToTray,
        isSyncing: s.isSyncing,
        unseenChangeCount: s.unseenChangeCount,
      );
    }
    _widgetService.sync(s);
  }

  Future<void> _handleSharedImageEvent(SharedImageEvent event) async {
    if (!mounted) return;
    if (!event.hasImage) {
      final msg =
          event.error?.userMessage ?? SharedImageError.readFailed.userMessage;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(msg)));
      return;
    }
    if (isTimetableImportOpen) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Close the current timetable import before sharing another image.'),
          ),
        );
      return;
    }
    await showTimetableImport(
      context,
      initialBytes: event.bytes,
      initialMimeType: event.mimeType,
      initialFileName: event.filename,
    );
  }

  Future<void> _openTimetableImport() => showTimetableImport(context);

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _bgSync.dispose();
    _tray.detach();
    _shareService.detach();
    super.dispose();
  }

  void _triggerManualSync() {
    _bgSync.recordSyncAttempt();
    ref.read(appControllerProvider.notifier).syncAllSources();
  }

  void _openPalette(AppState appState, bool dockInspector) {
    showCommandPalette(
      context,
      appState: appState,
      onJumpTab: (t) => setState(() => _tab = t),
      onSelectAssessment: (a) => _inspectAssessment(a, dockInspector),
      onSelectCourse: (courseId) => setState(() {
        _focusedCourseId = courseId;
        _courseFocusSeq++;
        _tab = AppTab.courses;
      }),
      onSync: _triggerManualSync,
      onImportTimetable: _openTimetableImport,
      onSetTheme: (m) => ref.read(appControllerProvider.notifier).setTheme(m),
    );
  }

  void _inspectAssessment(Assessment a, bool dockInspector) {
    if (dockInspector) {
      setState(() {
        _selectedAssessment = a;
        _selectedChange = null;
      });
      return;
    }
    final isTablet = MediaQuery.sizeOf(context).width >= 600;
    if (isTablet) {
      _showTabletSideSheet(
        (ctx) => AssessmentInspector(
          assessment: a,
          onClose: () => Navigator.of(ctx).pop(),
        ),
      );
      return;
    }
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

  void _inspectChange(ChangeEvent c, bool dockInspector) {
    if (dockInspector) {
      setState(() {
        _selectedChange = c;
        _selectedAssessment = null;
      });
      return;
    }
    final isTablet = MediaQuery.sizeOf(context).width >= 600;
    if (isTablet) {
      _showTabletSideSheet(
        (ctx) => SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: ChangeInspector(
            event: c,
            onClose: () => Navigator.of(ctx).pop(),
          ),
        ),
      );
      return;
    }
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

  void _showTabletSideSheet(WidgetBuilder builder) {
    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close inspector',
      barrierColor: Colors.black.withValues(alpha: 0.36),
      transitionDuration: const Duration(milliseconds: 180),
      pageBuilder: (ctx, anim1, anim2) => Align(
        alignment: Alignment.centerRight,
        child: SafeArea(
          child: Material(
            color: ctx.obs.surface,
            elevation: 8,
            child: SizedBox(
              width: 380,
              height: double.infinity,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border(left: BorderSide(color: ctx.obs.hairline)),
                ),
                child: builder(ctx),
              ),
            ),
          ),
        ),
      ),
      transitionBuilder: (ctx, anim, _, page) {
        final offset = Tween<Offset>(
          begin: const Offset(1, 0),
          end: Offset.zero,
        ).animate(CurvedAnimation(parent: anim, curve: Curves.easeOutCubic));
        return SlideTransition(position: offset, child: page);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AsyncValue<AppState>>(appControllerProvider, (prev, next) {
      final s = next.value;
      if (s != null) _syncPlatformServices(s);
    });

    final appState = ref.watch(appControllerProvider).value ?? const AppState();
    final c = context.obs;
    final width = MediaQuery.sizeOf(context).width;
    final isDesktop = width >= 960;
    final isTablet = width >= 600 && !isDesktop;
    final dockInspector = width >= 820;

    // Keep selected assessment fresh after topic toggles, syncs, or deletion.
    final liveSelected = _selectedAssessment == null
        ? null
        : appState.assessments.cast<Assessment?>().firstWhere(
              (a) => a?.id == _selectedAssessment!.id,
              orElse: () => null,
            );

    final body = switch (_tab) {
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
    };

    final inspectorWidth = width >= 1180
        ? 390.0
        : isDesktop
            ? 340.0
            : 320.0;

    final inspectorPane = (dockInspector &&
            (liveSelected != null || _selectedChange != null))
        ? [
            VerticalDivider(width: 1, thickness: 1, color: c.hairline),
            SizedBox(
              width: inspectorWidth,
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
          ]
        : const <Widget>[];

    // Desktop shortcuts use Ctrl/Cmd modifiers so typing digits in TextFields
    // is NEVER hijacked.
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): () =>
            _openPalette(appState, dockInspector),
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true): () =>
            _openPalette(appState, dockInspector),
        const SingleActivator(LogicalKeyboardKey.keyR, control: true):
            _triggerManualSync,
        const SingleActivator(LogicalKeyboardKey.keyR, meta: true):
            _triggerManualSync,
        const SingleActivator(LogicalKeyboardKey.digit1, control: true): () =>
            setState(() => _tab = AppTab.radar),
        const SingleActivator(LogicalKeyboardKey.digit2, control: true): () =>
            setState(() => _tab = AppTab.schedule),
        const SingleActivator(LogicalKeyboardKey.digit3, control: true): () =>
            setState(() => _tab = AppTab.courses),
        const SingleActivator(LogicalKeyboardKey.digit4, control: true): () =>
            setState(() => _tab = AppTab.settings),
        const SingleActivator(LogicalKeyboardKey.digit1, meta: true): () =>
            setState(() => _tab = AppTab.radar),
        const SingleActivator(LogicalKeyboardKey.digit2, meta: true): () =>
            setState(() => _tab = AppTab.schedule),
        const SingleActivator(LogicalKeyboardKey.digit3, meta: true): () =>
            setState(() => _tab = AppTab.courses),
        const SingleActivator(LogicalKeyboardKey.digit4, meta: true): () =>
            setState(() => _tab = AppTab.settings),
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (_selectedAssessment != null || _selectedChange != null) {
            setState(() {
              _selectedAssessment = null;
              _selectedChange = null;
            });
          }
        },
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: c.canvas,
          body: isDesktop
              ? Row(
                  children: [
                    _DesktopRail(
                      activeTab: _tab,
                      appState: appState,
                      onSelect: (t) => setState(() {
                        if (t == AppTab.schedule) _scheduleFocusDate = null;
                        _tab = t;
                      }),
                      onOpenPalette: () =>
                          _openPalette(appState, dockInspector),
                      onSelectAssessment: (a) =>
                          _inspectAssessment(a, dockInspector),
                      onOpenScheduleDate: (d) => setState(() {
                        _scheduleFocusDate = d;
                        _scheduleFocusSeq++;
                        _tab = AppTab.schedule;
                      }),
                      onSync: _triggerManualSync,
                    ),
                    VerticalDivider(width: 1, thickness: 1, color: c.hairline),
                    Expanded(child: body),
                    ...inspectorPane,
                  ],
                )
              : isTablet
                  ? SafeArea(
                      child: Row(
                        children: [
                          _TabletCompactRail(
                            activeTab: _tab,
                            appState: appState,
                            onSelect: (t) => setState(() {
                              if (t == AppTab.schedule) {
                                _scheduleFocusDate = null;
                              }
                              _tab = t;
                            }),
                            onOpenPalette: () =>
                                _openPalette(appState, dockInspector),
                            onSync: _triggerManualSync,
                          ),
                          VerticalDivider(
                            width: 1,
                            thickness: 1,
                            color: c.hairline,
                          ),
                          Expanded(child: body),
                          ...inspectorPane,
                        ],
                      ),
                    )
                  : SafeArea(child: body),
          bottomNavigationBar: (isDesktop || isTablet)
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

class _TabletCompactRail extends StatelessWidget {
  const _TabletCompactRail({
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

    return NavigationRail(
      backgroundColor: c.rail,
      selectedIndex: activeTab.index,
      labelType: NavigationRailLabelType.all,
      minWidth: 74,
      groupAlignment: -0.92,
      indicatorColor: c.accentSoft,
      selectedIconTheme: IconThemeData(color: c.accent, size: 22),
      unselectedIconTheme: IconThemeData(color: c.inkMuted, size: 21),
      selectedLabelTextStyle: TextStyle(
        fontFamily: ObservatoryType.sansFamily,
        fontSize: 11.5,
        fontWeight: FontWeight.w600,
        color: c.ink,
      ),
      unselectedLabelTextStyle: TextStyle(
        fontFamily: ObservatoryType.sansFamily,
        fontSize: 11.5,
        fontWeight: FontWeight.w500,
        color: c.inkMuted,
      ),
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
                backgroundColor: c.surface,
                side: BorderSide(color: c.hairline),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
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
                    onPressed: appState.isSyncing ? null : onSync,
                    style: IconButton.styleFrom(
                      backgroundColor: c.surface,
                      side: BorderSide(color: c.hairline),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    icon: appState.isSyncing
                        ? SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: c.accent,
                            ),
                          )
                        : Icon(Icons.sync_rounded, size: 18, color: c.accent),
                  ),
                ),
              ),
            )
          : null,
      onDestinationSelected: (idx) => onSelect(AppTab.values[idx]),
      destinations: [
        NavigationRailDestination(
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
          label: const Text('Radar'),
        ),
        const NavigationRailDestination(
          icon: Icon(Icons.calendar_view_week_outlined),
          selectedIcon: Icon(Icons.calendar_view_week),
          label: Text('Schedule'),
        ),
        const NavigationRailDestination(
          icon: Icon(Icons.school_outlined),
          selectedIcon: Icon(Icons.school),
          label: Text('Courses'),
        ),
        const NavigationRailDestination(
          icon: Icon(Icons.tune_outlined),
          selectedIcon: Icon(Icons.tune),
          label: Text('Settings'),
        ),
      ],
    );
  }
}

class _DesktopRail extends StatelessWidget {
  const _DesktopRail({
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

    return Material(
      color: c.rail,
      child: SizedBox(
        width: 248,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 16, 14, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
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
              const SizedBox(height: 12),

              // Desktop Command Palette trigger (`Ctrl+K`)
              Material(
                color: c.surface,
                borderRadius: BorderRadius.circular(10),
                child: InkWell(
                  onTap: onOpenPalette,
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: c.hairline),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.search_rounded, size: 16, color: c.inkMuted),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Jump to…',
                            style: TextStyle(fontSize: 12.5, color: c.inkMuted),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: c.surfaceElevated,
                            borderRadius: BorderRadius.circular(5),
                            border: Border.all(color: c.hairline),
                          ),
                          child: Text(
                            'Ctrl+K',
                            style: ObservatoryType.mono(context, size: 10),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),

              _RailItem(
                icon: Icons.radar_rounded,
                label: 'Radar',
                shortcutHint: 'Ctrl+1',
                badgeCount: appState.unseenChangeCount,
                selected: activeTab == AppTab.radar,
                onTap: () => onSelect(AppTab.radar),
              ),
              const SizedBox(height: 3),
              _RailItem(
                icon: Icons.calendar_view_week_rounded,
                label: 'Schedule',
                shortcutHint: 'Ctrl+2',
                selected: activeTab == AppTab.schedule,
                onTap: () => onSelect(AppTab.schedule),
              ),
              const SizedBox(height: 3),
              _RailItem(
                icon: Icons.school_rounded,
                label: 'Courses',
                shortcutHint: 'Ctrl+3',
                selected: activeTab == AppTab.courses,
                onTap: () => onSelect(AppTab.courses),
              ),
              const SizedBox(height: 12),
              Divider(height: 1, color: c.hairline),
              const SizedBox(height: 12),
              Expanded(
                child: LayoutBuilder(
                  builder: (ctx, railConstraints) {
                    // On short landscape viewports (<360px scroll pane), keep
                    // Week's Assessments cleanly visible without squeezing it
                    // below the fold behind the month grid.
                    final showMiniCalendar = railConstraints.maxHeight >= 350;
                    return SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (showMiniCalendar) ...[
                            MiniMonthCalendar(
                              assessments: appState.assessments,
                              onSelectDate: (date) {
                                final iso =
                                    '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
                                final hit = appState.assessments
                                    .cast<Assessment?>()
                                    .firstWhere(
                                      (a) => a?.dateIso == iso,
                                      orElse: () => null,
                                    );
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
                          ],
                          WeekSidebarPreview(
                            appState: appState,
                            onSelectAssessment: onSelectAssessment,
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 10),
              if (hasSources)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      OutlinedButton.icon(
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
                        label: Text(
                          appState.isSyncing ? 'Syncing…' : 'Sync sources',
                        ),
                      ),
                      if (appState.lastSyncSummary != null &&
                          appState.lastSyncSummary!.isNotEmpty)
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
              _RailItem(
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
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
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
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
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
    return shortcutHint == null
        ? tile
        : Tooltip(
            message: '$label ($shortcutHint)',
            waitDuration: const Duration(milliseconds: 600),
            child: tile,
          );
  }
}
