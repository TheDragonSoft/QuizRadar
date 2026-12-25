import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../core/plan/schedule_resolver.dart';
import '../../state/app_controller.dart';
import '../import/timetable_import_dialog.dart';
import '../shared/observatory_ui.dart';
import 'custom_event_sheet.dart';
import 'day_events_sheet.dart';
import 'mobile_schedule_view.dart';
import 'schedule_exception_sheet.dart';
import 'schedule_side_panel.dart';
import 'schedule_toolbar.dart';
import 'schedule_week_grid.dart';
import 'slot_editor_sheet.dart';

/// Adaptive weekly/3-day/day schedule workspace (`UC-03.1`–`03.9`).
class ScheduleScreen extends ConsumerStatefulWidget {
  const ScheduleScreen({
    super.key,
    required this.onSelectAssessment,
    this.initialDate,
    this.focusNonce = 0,
  });

  final ValueChanged<Assessment> onSelectAssessment;
  final DateTime? initialDate;
  final int focusNonce;

  @override
  ConsumerState<ScheduleScreen> createState() => _ScheduleScreenState();
}

class _ScheduleScreenState extends ConsumerState<ScheduleScreen> {
  static const _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  late DateTime _anchor = widget.initialDate ?? DateTime.now();
  bool _userPickedMode = false;
  bool _mobileForceGrid = false;

  @override
  void didUpdateWidget(covariant ScheduleScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialDate != null && widget.focusNonce != oldWidget.focusNonce) {
      _anchor = widget.initialDate!;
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
    final delta = switch (mode) {
      CalendarViewMode.day => 1,
      CalendarViewMode.threeDay => 3,
      CalendarViewMode.week => 7,
    };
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
        context,
        'Deleted $label slot',
        actionLabel: 'Undo',
        onAction: () => coursesNotifier.saveSlot(deleted),
      );
    },
  );

  void _openDaySheet(DateTime date, AppState appState) {
    final iso = ScheduleResolver.formatDateIso(date);
    final dayAssess = appState.assessments
        .where((a) => a.dateIso == iso && a.effectiveLifecycleState != AssessmentLifecycleState.dismissed)
        .toList();
    final resolvedSessions = ScheduleResolver.resolveForDate(
      date: date,
      courses: appState.courses,
      slots: appState.slots,
      exceptions: appState.scheduleExceptions,
      semester: appState.viewingSemester,
    );
    final daySlots = [for (final s in resolvedSessions) if (s.baseSlot != null) s.baseSlot!];
    showObservatorySheet<void>(
      context,
      builder: (_) => DayEventsSheet(
        date: date,
        assessments: dayAssess,
        slots: daySlots,
        resolvedSessions: resolvedSessions,
        schedule: appState.schedule,
        onSelectAssessment: widget.onSelectAssessment,
        onSelectSlot: appState.isViewingArchived ? null : (s) => _openSlotEditor(appState, existing: s),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appState = ref.watch(appControllerProvider).value ?? const AppState();
    final isCompact = MediaQuery.sizeOf(context).width < 600;
    final isReadOnly = appState.isViewingArchived;
    final mode = (!_userPickedMode && isCompact && appState.calendarViewMode == CalendarViewMode.week)
        ? CalendarViewMode.threeDay
        : appState.calendarViewMode;
    final days = _visibleDays(mode);
    final sem = appState.viewingSemester;
    final parity = sem != null ? sem.parityFor(days.first) : weekParityForSemesterDate(days.first);

    if (isCompact && !_mobileForceGrid) {
      return MobileScheduleView(
        appState: appState, selectedDate: _anchor,
        weekDays: _visibleDays(CalendarViewMode.week),
        weekParity: sem != null ? sem.parityFor(_anchor) : weekParityForSemesterDate(_anchor),
        isReadOnly: isReadOnly,
        onSelectDate: (d) => setState(() => _anchor = d),
        onStepWeek: (dir) => setState(() => _anchor = _anchor.add(Duration(days: 7 * dir))),
        onJumpToday: () => setState(() => _anchor = DateTime.now()),
        onTapSession: (session) {
          if (isReadOnly) return;
          showScheduleExceptionSheet(context, session: session,
            onEditRecurringSlot: session.baseSlot == null ? null : () => _openSlotEditor(appState, existing: session.baseSlot));
        },
        onTapAssessment: widget.onSelectAssessment,
        onTapCustomEvent: (ev) { if (!isReadOnly) showCustomEventSheet(context, existing: ev); },
        onImportTimetable: () => showTimetableImport(context),
        onAddSlot: () => _openSlotEditor(appState),
        onSync: () => ref.read(syncNotifierProvider.notifier).syncAllSources(),
        onSwitchToGrid: () => setState(() => _mobileForceGrid = true),
      );
    }

    final sessionsByDate = <String, List<ResolvedClassSession>>{};
    final assessByDate = <String, List<Assessment>>{};
    final eventsByDate = <String, List<CustomCalendarEvent>>{};

    for (final d in days) {
      final iso = ScheduleResolver.formatDateIso(d);
      sessionsByDate[iso] = ScheduleResolver.resolveForDate(
        date: d,
        courses: appState.courses,
        slots: appState.slots,
        exceptions: appState.scheduleExceptions,
        semester: sem,
      );
      assessByDate[iso] = appState.assessments
          .where((a) => a.dateIso == iso && a.effectiveLifecycleState != AssessmentLifecycleState.dismissed)
          .toList();
      eventsByDate[iso] = appState.customEvents.where((e) => e.dateIso == iso).toList();
    }

    final isEmptyTimetable = appState.slots.isEmpty && appState.customEvents.isEmpty && appState.scheduleExceptions.isEmpty;
    final showLoadingSkeleton = isEmptyTimetable && appState.assessments.isEmpty && appState.isSyncing;

    return Column(
      children: [
        ScheduleToolbar(
          rangeTitle: _rangeTitle(days), viewMode: mode, weekParity: parity,
          usesIsoParity: sem?.usesIsoParityFallback ?? true, isReadOnly: isReadOnly,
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
        if (showLoadingSkeleton)
          const Expanded(child: SingleChildScrollView(padding: EdgeInsets.all(20), child: ScheduleTimelineSkeleton()))
        else if (isEmptyTimetable)
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Card(
                  margin: const EdgeInsets.all(20),
                  child: Padding(
                    padding: const EdgeInsets.all(22),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('No weekly classes yet', style: Theme.of(context).textTheme.titleMedium),
                        const SizedBox(height: 6),
                        Text('Import a screenshot of your university timetable or add your first class slot manually.', style: Theme.of(context).textTheme.bodySmall),
                        if (!isReadOnly) ...[
                          const SizedBox(height: 16),
                          Wrap(spacing: 8, runSpacing: 8, children: [
                            FilledButton(onPressed: () => showTimetableImport(context), child: const Text('Import timetable')),
                            OutlinedButton(onPressed: () => _openSlotEditor(appState), child: const Text('Add class slot')),
                          ]),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          )
        else
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final grid = ScheduleWeekGrid(
                  days: days,
                  sessionsByDate: sessionsByDate,
                  assessmentsByDate: assessByDate,
                  eventsByDate: eventsByDate,
                  courseNameLookup: (a) =>
                      appState.schedule.findCourse(a.courseId)?.displayName ??
                      a.courseName ??
                      a.type.label,
                  onTapDayHeader: (d) => _openDaySheet(d, appState),
                  onTapSession: (session) {
                    if (isReadOnly) return;
                    showScheduleExceptionSheet(
                      context,
                      session: session,
                      onEditRecurringSlot: session.baseSlot == null
                          ? null
                          : () => _openSlotEditor(appState, existing: session.baseSlot),
                    );
                  },
                  onTapAssessment: widget.onSelectAssessment,
                  onTapCustomEvent: (ev) {
                    if (!isReadOnly) showCustomEventSheet(context, existing: ev);
                  },
                );
                if (constraints.maxWidth < 920) return grid;
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ScheduleSidePanel(
                      appState: appState,
                      onSelectDate: (d) => setState(() => _anchor = d),
                      onSelectAssessment: widget.onSelectAssessment,
                    ),
                    Expanded(child: grid),
                  ],
                );
              },
            ),
          ),
      ],
    );
  }
}

/// Strictly parses `HH:MM` (24-hour clock, 00:00..23:59, 2-digit minutes).
int? parseStrictMinutes(String hm) {
  final parts = hm.trim().split(':');
  if (parts.length != 2 || parts[1].length != 2) return null;
  final h = int.tryParse(parts[0]);
  final m = int.tryParse(parts[1]);
  if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) return null;
  return h * 60 + m;
}
