import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/ambient_starfield.dart';
import '../../theme/tokens.dart';
import '../courses/courses_screen.dart';
import '../radar/radar_screen.dart';
import '../schedule/schedule_screen.dart';
import '../settings/settings_screen.dart';
import '../shared/observatory_ui.dart';
import 'app_shell.dart';
import 'shell_status_banners.dart';

/// State-preserving tab host backed by [IndexedStack] + [TickerMode].
///
/// Tabs mount lazily on first visit so cold start stays fast and offscreen
/// animated widgets never initialize with muted tickers; once visited, each
/// tab stays mounted in [IndexedStack] with [TickerMode] paused offscreen.
class ShellTabHost extends StatefulWidget {
  const ShellTabHost({
    super.key,
    required this.activeTab,
    required this.appState,
    required this.isDesktop,
    required this.isTablet,
    required this.dockInspector,
    required this.selectedAssessmentId,
    required this.scheduleFocusDate,
    required this.scheduleFocusSeq,
    required this.focusedCourseId,
    required this.courseFocusSeq,
    required this.radarScrollNonce,
    required this.scheduleScrollNonce,
    required this.coursesScrollNonce,
    required this.settingsScrollNonce,
    required this.onSelectAssessment,
    required this.onSelectChange,
    required this.onOpenSettings,
    required this.onOpenSchedule,
    required this.onOpenScheduleDate,
    required this.onOpenPalette,
  });

  final AppTab activeTab;
  final AppState appState;
  final bool isDesktop;
  final bool isTablet;
  final bool dockInspector;
  final String? selectedAssessmentId;
  final DateTime? scheduleFocusDate;
  final int scheduleFocusSeq;
  final String? focusedCourseId;
  final int courseFocusSeq;
  final int radarScrollNonce;
  final int scheduleScrollNonce;
  final int coursesScrollNonce;
  final int settingsScrollNonce;
  final ValueChanged<Assessment> onSelectAssessment;
  final ValueChanged<ChangeEvent> onSelectChange;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenSchedule;
  final ValueChanged<DateTime> onOpenScheduleDate;
  final VoidCallback onOpenPalette;

  @override
  State<ShellTabHost> createState() => _ShellTabHostState();
}

class _ShellTabHostState extends State<ShellTabHost> {
  late final Set<AppTab> _mountedTabs = {widget.activeTab};

  @override
  void didUpdateWidget(covariant ShellTabHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    _mountedTabs.add(widget.activeTab);
  }

  Widget _slot(BuildContext context, AppTab tab, Widget Function() builder) {
    if (!_mountedTabs.contains(tab)) return const SizedBox.shrink();
    final active = widget.activeTab == tab;
    return AnimatedOpacity(
      opacity: active ? 1.0 : 0.0,
      duration: ObservatoryMotion.resolve(context, ObservatoryMotion.micro),
      curve: ObservatoryMotion.enterCurve,
      child: TickerMode(enabled: active, child: builder()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasMobileBanner = !widget.isDesktop &&
        !widget.isTablet &&
        ShellStatusBanners.hasVisibleBanner(widget.appState);

    return AmbientObservatoryBackdrop(
      mode: widget.appState.themeMode,
      child: Stack(
        children: [
          Column(
            children: [
              ShellStatusBanners(onOpenSettings: widget.onOpenSettings),
              Expanded(
                child: MediaQuery.removePadding(
                  context: context,
                  removeTop: hasMobileBanner,
                  child: IndexedStack(
                    index: widget.activeTab.index,
                    children: [
                      _slot(
                        context,
                        AppTab.radar,
                        () => RadarScreen(
                          selectedId: widget.selectedAssessmentId,
                          scrollToTopNonce: widget.radarScrollNonce,
                          onSelectAssessment: widget.onSelectAssessment,
                          onSelectChange: widget.onSelectChange,
                          onOpenSettings: widget.onOpenSettings,
                          onOpenSchedule: widget.onOpenSchedule,
                          onOpenScheduleDate: widget.onOpenScheduleDate,
                          onOpenPalette: widget.onOpenPalette,
                        ),
                      ),
                      _slot(
                        context,
                        AppTab.schedule,
                        () => ScheduleScreen(
                          initialDate: widget.scheduleFocusDate,
                          focusNonce: widget.scheduleFocusSeq,
                          scrollToTopNonce: widget.scheduleScrollNonce,
                          onSelectAssessment: widget.onSelectAssessment,
                        ),
                      ),
                      _slot(
                        context,
                        AppTab.courses,
                        () => CoursesScreen(
                          focusedCourseId: widget.focusedCourseId,
                          focusNonce: widget.courseFocusSeq,
                          scrollToTopNonce: widget.coursesScrollNonce,
                          onSelectAssessment: widget.onSelectAssessment,
                          onOpenPalette: widget.onOpenPalette,
                        ),
                      ),
                      _slot(
                        context,
                        AppTab.settings,
                        () => SettingsScreen(
                          scrollToTopNonce: widget.settingsScrollNonce,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          if (widget.appState.isSyncing)
            Positioned(
              top: (!widget.isDesktop && !widget.isTablet)
                  ? MediaQuery.paddingOf(context).top
                  : 0,
              left: 0,
              right: 0,
              child: const ObservatorySyncHairline(),
            ),
        ],
      ),
    );
  }
}
