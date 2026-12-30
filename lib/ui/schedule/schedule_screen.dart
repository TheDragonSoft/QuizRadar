import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../core/plan/event_time_classifier.dart';
import '../../core/plan/schedule_resolver.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../import/timetable_import_dialog.dart';
import '../radar/assessment_form_sheet.dart';
import '../shared/observatory_ui.dart';
import 'custom_event_sheet.dart';
import 'day_events_sheet.dart';
import 'mobile_schedule_header_bar.dart';
import 'mobile_schedule_parts.dart';
import 'mobile_schedule_view.dart';
import 'schedule_exception_sheet.dart';
import 'schedule_side_panel.dart';
import 'schedule_toolbar.dart';
import 'schedule_week_grid.dart';
import 'slot_editor_sheet.dart';

/// Adaptive weekly/3-day/day schedule workspace (`UC-03.1`–`03.9`).
class ScheduleScreen extends ConsumerStatefulWidget {
  const ScheduleScreen({
    super.key, required this.onSelectAssessment, this.initialDate,
    this.focusNonce = 0, this.scrollToTopNonce = 0,
  });

  final ValueChanged<Assessment> onSelectAssessment;
  final DateTime? initialDate;
  final int focusNonce;
  final int scrollToTopNonce;

  @override
  ConsumerState<ScheduleScreen> createState() => _ScheduleScreenState();
}

class _ScheduleScreenState extends ConsumerState<ScheduleScreen> {
  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  late DateTime _anchor = widget.initialDate ?? DateTime.now();
  final ScrollController _mobileScrollCtrl = ScrollController();
  bool _userPickedMode = false;
  bool _mobileForceGrid = false;
  bool? _sidePanelOverride;
  String? _courseFilterId;
  bool _dismissedNoClassesBanner = false;

  @override
  void dispose() {
    _mobileScrollCtrl.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant ScheduleScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialDate != null && widget.focusNonce != oldWidget.focusNonce) {
      _anchor = widget.initialDate!;
    }
    if (widget.scrollToTopNonce != oldWidget.scrollToTopNonce && _mobileScrollCtrl.hasClients) {
      if (ObservatoryMotion.isReduced(context)) {
        _mobileScrollCtrl.jumpTo(0);
      } else {
        _mobileScrollCtrl.animateTo(0, duration: ObservatoryMotion.standard, curve: ObservatoryMotion.springCurve);
      }
    }
  }

  List<DateTime> _visibleDays(CalendarViewMode mode) {
    final base = DateTime(_anchor.year, _anchor.month, _anchor.day);
    return switch (mode) {
      CalendarViewMode.day => [base],
      CalendarViewMode.threeDay => [for (var i = 0; i < 3; i++) base.add(Duration(days: i))],
      CalendarViewMode.week => () {
        final sundayOff = base.weekday == DateTime.sunday ? 0 : base.weekday;
        final start = base.subtract(Duration(days: sundayOff));
        return [for (var i = 0; i < 7; i++) start.add(Duration(days: i))];
      }(),
    };
  }

  String _rangeTitle(List<DateTime> days) {
    if (days.length == 1) return '${_months[days.first.month - 1]} ${days.first.day}, ${days.first.year}';
    final a = days.first;
    final b = days.last;
    return a.month == b.month
        ? '${_months[a.month - 1]} ${a.day}–${b.day}'
        : '${_months[a.month - 1]} ${a.day} – ${_months[b.month - 1]} ${b.day}';
  }

  void _step(CalendarViewMode mode, int dir) {
    final delta = switch (mode) { CalendarViewMode.day => 1, CalendarViewMode.threeDay => 3, CalendarViewMode.week => 7 };
    setState(() => _anchor = _anchor.add(Duration(days: delta * dir)));
  }

  Future<void> _openSlotEditor(AppState appState, {ScheduleSlot? existing}) => showSlotEditor(
    context, appState: appState, existing: existing,
    onSave: (slot, {newCourseName}) =>
        ref.read(coursesNotifierProvider.notifier).saveSlot(slot, newCourseName: newCourseName),
    onDelete: existing == null ? null : (deleted) async {
      final coursesNotifier = ref.read(coursesNotifierProvider.notifier);
      await coursesNotifier.deleteSlot(deleted.id);
      if (!mounted) return;
      final label = appState.schedule.findCourse(deleted.courseId)?.displayName ?? deleted.courseId;
      showObservatoryToast(
        context, 'Deleted $label slot',
        actionLabel: 'Undo', onAction: () => coursesNotifier.saveSlot(deleted),
      );
    },
  );

  void _openDaySheet(DateTime date, AppState appState) {
    final iso = ScheduleResolver.formatDateIso(date);
    final dayAssess = appState.assessments
        .where((a) => a.dateIso == iso && a.effectiveLifecycleState != AssessmentLifecycleState.dismissed)
        .toList();
    final dayEvents = appState.customEvents.where((e) => e.dateIso == iso).toList();
    final resolvedSessions = ScheduleResolver.resolveForDate(
      date: date, courses: appState.courses, slots: appState.slots,
      exceptions: appState.scheduleExceptions, semester: appState.viewingSemester,
    );
    final daySlots = [for (final s in resolvedSessions) if (s.baseSlot != null) s.baseSlot!];
    showObservatorySheet<void>(
      context,
      builder: (_) => DayEventsSheet(
        date: date, assessments: dayAssess, slots: daySlots,
        resolvedSessions: resolvedSessions, customEvents: dayEvents,
        schedule: appState.schedule, onSelectAssessment: widget.onSelectAssessment,
        onSelectSlot: appState.isViewingArchived ? null : (s) => _openSlotEditor(appState, existing: s),
        onSelectCustomEvent: appState.isViewingArchived ? null : (ev) => showCustomEventSheet(context, existing: ev),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appState = ref.watch(appControllerProvider).value ?? const AppState();
    final width = MediaQuery.sizeOf(context).width;
    final isCompact = width < 600;
    final isReadOnly = appState.isViewingArchived;
    final mode = (!_userPickedMode && isCompact && appState.calendarViewMode == CalendarViewMode.week)
        ? CalendarViewMode.threeDay
        : appState.calendarViewMode;
    final days = _visibleDays(mode);
    final sem = appState.viewingSemester;
    final parity = sem != null ? sem.parityFor(_anchor) : weekParityForSemesterDate(_anchor);

    if (isCompact && !_mobileForceGrid) {
      return MobileScheduleView(
        appState: appState, selectedDate: _anchor,
        weekDays: _visibleDays(CalendarViewMode.week),
        weekParity: parity,
        isReadOnly: isReadOnly,
        scrollController: _mobileScrollCtrl,
        showNoClassesBanner: appState.slots.isEmpty && !_dismissedNoClassesBanner,
        onDismissNoClassesBanner: () => setState(() => _dismissedNoClassesBanner = true),
        onSelectDate: (d) => setState(() => _anchor = d),
        onStepWeek: (dir) => setState(() => _anchor = _anchor.add(Duration(days: 7 * dir))),
        onJumpToday: () => setState(() => _anchor = DateTime.now()),
        onTapSession: (session) {
          if (isReadOnly) return;
          showScheduleExceptionSheet(context, session: session,
            onEditRecurringSlot: session.baseSlot == null ? null : () => _openSlotEditor(appState, existing: session.baseSlot));
        },
        onTapAssessment: widget.onSelectAssessment,
        onSetDate: (a) => showAssessmentFormSheet(context, existing: a),
        onTapCustomEvent: (ev) { if (!isReadOnly) showCustomEventSheet(context, existing: ev); },
        onImportTimetable: () => showTimetableImport(context),
        onAddSlot: () => _openSlotEditor(appState),
        onSync: () => ref.read(syncNotifierProvider.notifier).syncAllSources(),
        onRefresh: () => ref.read(syncNotifierProvider.notifier).syncAllSources(),
        onSwitchToGrid: () => setState(() => _mobileForceGrid = true),
      );
    }

    final activeAssessments = appState.assessments
        .where((a) => a.effectiveLifecycleState != AssessmentLifecycleState.dismissed)
        .toList();
    final undatedCount = activeAssessments.where((a) => classifyAssessmentTime(a) == EventTimeKind.undated).length;
    final validCourseFilter = appState.courses.any((x) => x.id == _courseFilterId) ? _courseFilterId : null;

    final sessionsByDate = <String, List<ResolvedClassSession>>{};
    final assessByDate = <String, List<Assessment>>{};
    final eventsByDate = <String, List<CustomCalendarEvent>>{};

    for (final d in days) {
      final iso = ScheduleResolver.formatDateIso(d);
      final rawSessions = ScheduleResolver.resolveForDate(
        date: d, courses: appState.courses, slots: appState.slots,
        exceptions: appState.scheduleExceptions, semester: sem,
      );
      sessionsByDate[iso] = validCourseFilter == null
          ? rawSessions
          : rawSessions.where((s) => s.courseId == validCourseFilter).toList();
      assessByDate[iso] = activeAssessments
          .where((a) => a.dateIso?.trim() == iso && (validCourseFilter == null || a.courseId == validCourseFilter))
          .toList();
      eventsByDate[iso] = appState.customEvents.where((e) => e.dateIso.trim() == iso).toList();
    }

    final isCompletelyEmpty = appState.slots.isEmpty &&
        appState.customEvents.isEmpty && appState.scheduleExceptions.isEmpty && activeAssessments.isEmpty;
    final showLoadingSkeleton = isCompletelyEmpty && appState.isSyncing;

    return LayoutBuilder(
      builder: (context, constraints) {
        final canShowSidePanel = constraints.maxWidth >= 920;
        final sidePanelOpen = canShowSidePanel && (_sidePanelOverride ?? (width >= 1400));

        return Column(children: [
          if (isCompact && _mobileForceGrid)
            MobileGridHeaderBar(
              themeMode: appState.themeMode, rangeTitle: _rangeTitle(days), weekParity: parity,
              onReturnToTimeline: () => setState(() => _mobileForceGrid = false),
              onPrev: () => _step(mode, -1), onToday: () => setState(() => _anchor = DateTime.now()), onNext: () => _step(mode, 1),
            )
          else
            ScheduleToolbar(
              rangeTitle: _rangeTitle(days), viewMode: mode, weekParity: parity,
              usesIsoParity: sem?.usesIsoParityFallback ?? true, isReadOnly: isReadOnly,
              showSidePanelToggle: canShowSidePanel && !isCompletelyEmpty,
              sidePanelOpen: sidePanelOpen, unscheduledCount: undatedCount,
              onToggleSidePanel: () => setState(() => _sidePanelOverride = !sidePanelOpen),
              onPrev: () => _step(mode, -1), onToday: () => setState(() => _anchor = DateTime.now()), onNext: () => _step(mode, 1),
              onViewModeChanged: (m) {
                setState(() => _userPickedMode = true);
                ref.read(settingsNotifierProvider.notifier).setCalendarMode(m);
              },
              onAddSlot: () => _openSlotEditor(appState),
              onAddExtraSession: () => showScheduleExceptionSheet(context, initialDateIso: ScheduleResolver.formatDateIso(_anchor)),
              onAddPersonalEvent: () => showCustomEventSheet(context, initialDateIso: ScheduleResolver.formatDateIso(_anchor)),
              onImportTimetable: () => showTimetableImport(context),
            ),
          if (!isCompletelyEmpty && appState.slots.isEmpty && !_dismissedNoClassesBanner && !isReadOnly)
            ScheduleNoClassesBanner(
              onImport: () => showTimetableImport(context),
              onDismiss: () => setState(() => _dismissedNoClassesBanner = true),
            ),
          if (showLoadingSkeleton)
            const Expanded(child: SingleChildScrollView(padding: EdgeInsets.all(20), child: ScheduleTimelineSkeleton()))
          else if (isCompletelyEmpty)
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: MobileScheduleEmptyCard(
                      title: 'No weekly classes yet',
                      body: 'Import a screenshot of your university timetable or add your first class slot manually.',
                      isReadOnly: isReadOnly,
                      onImport: () => showTimetableImport(context),
                      onAddSlot: () => _openSlotEditor(appState),
                    ),
                  ),
                ),
              ),
            )
          else
            Expanded(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (sidePanelOpen)
                  ScheduleSidePanel(
                    appState: appState, isReadOnly: isReadOnly, selectedCourseId: validCourseFilter,
                    onToggleCourseFilter: (id) => setState(() => _courseFilterId = _courseFilterId == id ? null : id),
                    onClearCourseFilter: () => setState(() => _courseFilterId = null),
                    onSelectDate: (d) => setState(() => _anchor = d),
                    onSelectAssessment: widget.onSelectAssessment,
                    onSetDate: (a) => showAssessmentFormSheet(context, existing: a),
                  ),
                Expanded(
                  child: ScheduleWeekGrid(
                    days: days, sessionsByDate: sessionsByDate, assessmentsByDate: assessByDate, eventsByDate: eventsByDate,
                    courseNameLookup: (a) => appState.schedule.findCourse(a.courseId)?.displayName ?? a.courseName ?? a.type.label,
                    courseColorLookup: (a) => parseHexColor(appState.schedule.findCourse(a.courseId)?.colorHex ?? kDefaultCourseColorHex),
                    onTapDayHeader: (d) => _openDaySheet(d, appState),
                    onTapSession: (session) {
                      if (isReadOnly) return;
                      showScheduleExceptionSheet(
                        context, session: session,
                        onEditRecurringSlot: session.baseSlot == null ? null : () => _openSlotEditor(appState, existing: session.baseSlot),
                      );
                    },
                    onTapAssessment: widget.onSelectAssessment,
                    onTapCustomEvent: (ev) { if (!isReadOnly) showCustomEventSheet(context, existing: ev); },
                  ),
                ),
              ]),
            ),
        ]);
      },
    );
  }
}

/// Strictly parses `HH:MM` (24-hour clock, 00:00..23:59, 2-digit minutes).
int? parseStrictMinutes(String hm) => parseStrictClockMinutes(hm);
