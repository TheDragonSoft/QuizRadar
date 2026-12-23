import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../core/plan/planner.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../import/timetable_import_dialog.dart';
import 'day_events_sheet.dart';

/// Clean Google/Apple-Calendar-style weekly timetable:
/// - Always-visible pinned 1-row day header (NEVER scrolls out of sight)
/// - Compact max-2-pill Deadlines strip + "+N more" sheet (no weird nested scroll)
/// - Single unified horizontal scroll across header + deadlines + hourly grid
/// - Proportional hourly grid with dynamic hour bounds & overlap lane splitting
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
  static const _dayNames = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
  static const int _defaultStartHour = 8;
  static const int _defaultEndHour = 19;
  static const double _hourHeight = 56.0;

  late DateTime _anchor = widget.initialDate ?? DateTime.now();
  bool _userPickedMode = false;

  @override
  void didUpdateWidget(covariant ScheduleScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialDate != null &&
        widget.focusNonce != oldWidget.focusNonce) {
      _anchor = widget.initialDate!;
    }
  }

  DateTime get _weekStart {
    final sundayOffset = _anchor.weekday == DateTime.sunday ? 0 : _anchor.weekday;
    return DateTime(_anchor.year, _anchor.month, _anchor.day - sundayOffset);
  }

  void _openDaySheet(BuildContext context, DateTime date, AppState appState) {
    final iso = _iso(date);
    final dayIdx = date.weekday == DateTime.sunday ? 0 : date.weekday;
    final parity = weekParityForDate(date);
    final dayExams =
        appState.assessments.where((a) => a.dateIso == iso).toList();
    final daySlots = appState.slots
        .where(
          (s) =>
              s.dayIndex == dayIdx &&
              (s.weekParity == WeekParity.every || s.weekParity == parity),
        )
        .toList();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => DayEventsSheet(
        date: date,
        assessments: dayExams,
        slots: daySlots,
        schedule: appState.schedule,
        onSelectAssessment: widget.onSelectAssessment,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appState = ref.watch(appControllerProvider).value ?? const AppState();
    final c = context.obs;
    final parity = weekParityForDate(_anchor);

    return LayoutBuilder(
      builder: (context, outerConstraints) {
        final isCompact = outerConstraints.maxWidth < 580;
        // On narrow phones, start in 3-Day view (centered on Today) unless the user picks Week/Day.
        final mode = (isCompact && !_userPickedMode && appState.calendarViewMode == CalendarViewMode.week)
            ? CalendarViewMode.threeDay
            : appState.calendarViewMode;

        final visibleDays = switch (mode) {
          CalendarViewMode.day => [
            DateTime(_anchor.year, _anchor.month, _anchor.day),
          ],
          CalendarViewMode.threeDay => List.generate(
            3,
            (i) => DateTime(_anchor.year, _anchor.month, _anchor.day + i),
          ),
          CalendarViewMode.week => List.generate(
            7,
            (i) => DateTime(_weekStart.year, _weekStart.month, _weekStart.day + i),
          ),
        };

        var startHour = _defaultStartHour;
        var endHour = _defaultEndHour;
        for (final slot in appState.slots) {
          final range = _validSlotMinutes(slot);
          if (range == null) continue;
          startHour = math.min(startHour, range.$1 ~/ 60);
          endHour = math.max(endHour, (range.$2 + 59) ~/ 60);
        }
        startHour = startHour.clamp(0, 22);
        endHour = endHour.clamp(startHour + 1, 24);

        final anyVisibleAllDay = visibleDays.any((d) {
          final iso = _iso(d);
          final dayIdx = d.weekday == DateTime.sunday ? 0 : d.weekday;
          final p = weekParityForDate(d);
          return appState.assessments.any((a) => a.dateIso == iso) ||
              appState.slots.any(
                (s) =>
                    s.dayIndex == dayIdx &&
                    (s.weekParity == WeekParity.every || s.weekParity == p) &&
                    _validSlotMinutes(s) == null,
              );
        });

        return Padding(
          padding: EdgeInsets.fromLTRB(
            isCompact ? 14 : 24,
            14,
            isCompact ? 14 : 24,
            12,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Ultra-compact responsive toolbar (2 crisp rows on mobile, 1 row on desktop)
              if (isCompact) ...[
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        'Schedule',
                        style: ObservatoryType.display(context, size: 22),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2.5,
                      ),
                      decoration: BoxDecoration(
                        color: c.surfaceElevated,
                        borderRadius: BorderRadius.circular(99),
                        border: Border.all(color: c.hairlineStrong),
                      ),
                      child: Text(
                        parity == WeekParity.weekA ? 'Week A' : 'Week B',
                        style: ObservatoryType.mono(context, size: 11),
                      ),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: 'Import timetable',
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                      padding: EdgeInsets.zero,
                      onPressed: () => showDialog<void>(
                        context: context,
                        builder: (_) => const TimetableImportDialog(),
                      ),
                      icon: const Icon(Icons.auto_awesome_outlined, size: 19),
                    ),
                    const SizedBox(width: 2),
                    FilledButton.icon(
                      onPressed: () => _showAddSlotDialog(context, appState),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                      icon: const Icon(Icons.add_rounded, size: 16),
                      label: const Text('Class', style: TextStyle(fontSize: 12.5)),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    IconButton(
                      tooltip: 'Previous',
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 30, minHeight: 32),
                      onPressed: () => setState(
                        () => _anchor = DateTime(
                          _anchor.year,
                          _anchor.month,
                          _anchor.day -
                              (mode == CalendarViewMode.week
                                  ? 7
                                  : mode == CalendarViewMode.threeDay
                                      ? 3
                                      : 1),
                        ),
                      ),
                      icon: const Icon(Icons.chevron_left_rounded, size: 20),
                    ),
                    TextButton(
                      onPressed: () => setState(() => _anchor = DateTime.now()),
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        minimumSize: const Size(0, 32),
                      ),
                      child: const Text('Today', style: TextStyle(fontSize: 12.5)),
                    ),
                    IconButton(
                      tooltip: 'Next',
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 30, minHeight: 32),
                      onPressed: () => setState(
                        () => _anchor = DateTime(
                          _anchor.year,
                          _anchor.month,
                          _anchor.day +
                              (mode == CalendarViewMode.week
                                  ? 7
                                  : mode == CalendarViewMode.threeDay
                                      ? 3
                                      : 1),
                        ),
                      ),
                      icon: const Icon(Icons.chevron_right_rounded, size: 20),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: SegmentedButton<CalendarViewMode>(
                          showSelectedIcon: false,
                          style: const ButtonStyle(
                            visualDensity: VisualDensity(horizontal: -3, vertical: -2),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            padding: WidgetStatePropertyAll(
                              EdgeInsets.symmetric(horizontal: 8),
                            ),
                            textStyle: WidgetStatePropertyAll(
                              TextStyle(
                                fontFamily: ObservatoryType.sansFamily,
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          segments: CalendarViewMode.values
                              .map(
                                (m) => ButtonSegment(
                                  value: m,
                                  label: Text(
                                    m == CalendarViewMode.threeDay
                                        ? '3-Day'
                                        : m.label,
                                    maxLines: 1,
                                    softWrap: false,
                                  ),
                                ),
                              )
                              .toList(),
                          selected: {mode},
                          onSelectionChanged: (s) {
                            setState(() => _userPickedMode = true);
                            ref
                                .read(appControllerProvider.notifier)
                                .setCalendarMode(s.first);
                          },
                        ),
                      ),
                    ),
                  ],
                ),
              ] else
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    alignment: WrapAlignment.spaceBetween,
                    children: [
                      Wrap(
                        spacing: 10,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            'Schedule',
                            style: ObservatoryType.display(context, size: 24),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: c.surfaceElevated,
                              borderRadius: BorderRadius.circular(99),
                              border: Border.all(color: c.hairlineStrong),
                            ),
                            child: Text(
                              parity == WeekParity.weekA ? 'Week A' : 'Week B',
                              style: ObservatoryType.mono(context, size: 11.5),
                            ),
                          ),
                        ],
                      ),
                      Wrap(
                        spacing: 6,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          IconButton(
                            tooltip: 'Previous',
                            visualDensity: VisualDensity.compact,
                            onPressed: () => setState(
                              () => _anchor = DateTime(
                                _anchor.year,
                                _anchor.month,
                                _anchor.day -
                                    (mode == CalendarViewMode.week
                                        ? 7
                                        : mode == CalendarViewMode.threeDay
                                            ? 3
                                            : 1),
                              ),
                            ),
                            icon: const Icon(Icons.chevron_left_rounded),
                          ),
                          TextButton(
                            onPressed: () =>
                                setState(() => _anchor = DateTime.now()),
                            child: const Text('Today'),
                          ),
                          IconButton(
                            tooltip: 'Next',
                            visualDensity: VisualDensity.compact,
                            onPressed: () => setState(
                              () => _anchor = DateTime(
                                _anchor.year,
                                _anchor.month,
                                _anchor.day +
                                    (mode == CalendarViewMode.week
                                        ? 7
                                        : mode == CalendarViewMode.threeDay
                                            ? 3
                                            : 1),
                              ),
                            ),
                            icon: const Icon(Icons.chevron_right_rounded),
                          ),
                          SegmentedButton<CalendarViewMode>(
                            showSelectedIcon: false,
                            style: const ButtonStyle(
                              visualDensity: VisualDensity.compact,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            segments: CalendarViewMode.values
                                .map(
                                  (m) => ButtonSegment(
                                    value: m,
                                    label: Text(m.label),
                                  ),
                                )
                                .toList(),
                            selected: {mode},
                            onSelectionChanged: (s) {
                              setState(() => _userPickedMode = true);
                              ref
                                  .read(appControllerProvider.notifier)
                                  .setCalendarMode(s.first);
                            },
                          ),
                          OutlinedButton.icon(
                            onPressed: () => showDialog<void>(
                              context: context,
                              builder: (_) => const TimetableImportDialog(),
                            ),
                            icon: const Icon(Icons.auto_awesome_outlined, size: 16),
                            label: const Text('Import'),
                          ),
                          FilledButton.icon(
                            onPressed: () =>
                                _showAddSlotDialog(context, appState),
                            icon: const Icon(Icons.add_rounded, size: 17),
                            label: const Text('Class'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 10),

              // Unified calendar surface: pinned day header + compact max-2-row deadlines + hourly grid
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    color: c.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: c.hairline),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: LayoutBuilder(
                    builder: (ctx, constraints) {
                      const axisWidth = 48.0;
                      final availForDays =
                          (constraints.maxWidth - axisWidth).clamp(120.0, 4000.0);
                      final minColWidth =
                          mode == CalendarViewMode.threeDay ? 88.0 : 120.0;
                      final colWidth =
                          visibleDays.length * minColWidth > availForDays
                              ? minColWidth
                              : availForDays / visibleDays.length;
                      final totalWidth =
                          axisWidth + colWidth * visibleDays.length;
                      final gridHeight =
                          (endHour - startHour) * _hourHeight + 20.0;

                      final calendarWidget = SizedBox(
                        width: totalWidth,
                        child: Column(
                          children: [
                            // 1. Pinned 1-row Day Names Header (never scrolls away)
                            Container(
                              color: c.rail,
                              child: Row(
                                children: [
                                  const SizedBox(width: axisWidth),
                                  for (final date in visibleDays)
                                    SizedBox(
                                      width: colWidth,
                                      child: _DayTitleCell(
                                        date: date,
                                        dayNames: _dayNames,
                                        onTap: () =>
                                            _openDaySheet(context, date, appState),
                                      ),
                                    ),
                                ],
                              ),
                            ),

                            // 2. Compact Deadlines strip (max 2 pills + "+N more" tap)
                            if (anyVisibleAllDay) ...[
                              Divider(height: 1, color: c.hairline),
                              Container(
                                color: c.rail.withValues(alpha: 0.55),
                                child: IntrinsicHeight(
                                  child: Row(
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: [
                                      SizedBox(
                                        width: axisWidth,
                                        child: Padding(
                                          padding: const EdgeInsets.only(
                                            top: 7,
                                            left: 6,
                                          ),
                                          child: Text(
                                            'Due',
                                            style: ObservatoryType.mono(
                                              context,
                                              size: 10,
                                            ),
                                          ),
                                        ),
                                      ),
                                      for (final date in visibleDays)
                                        SizedBox(
                                          width: colWidth,
                                          child: _CompactDeadlinesCell(
                                            date: date,
                                            appState: appState,
                                            onSelectAssessment:
                                                widget.onSelectAssessment,
                                            onOpenMore: () => _openDaySheet(
                                              context,
                                              date,
                                              appState,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ],

                            Divider(height: 1, color: c.hairline),

                            // 3. Vertically scrollable hourly grid
                            Expanded(
                              child: SingleChildScrollView(
                                child: SizedBox(
                                  height: gridHeight,
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      SizedBox(
                                        width: axisWidth,
                                        child: Stack(
                                          children: [
                                            for (var h = startHour;
                                                h <= endHour;
                                                h++)
                                              Positioned(
                                                top: (h - startHour) *
                                                        _hourHeight +
                                                    4,
                                                left: 6,
                                                child: Text(
                                                  '${h.toString().padLeft(2, '0')}:00',
                                                  style: ObservatoryType.mono(
                                                    context,
                                                    size: 10.5,
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                      for (final date in visibleDays)
                                        SizedBox(
                                          width: colWidth,
                                          child: _HourlyDayColumn(
                                            date: date,
                                            appState: appState,
                                            startHour: startHour,
                                            endHour: endHour,
                                            hourHeight: _hourHeight,
                                            colWidth: colWidth,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      );

                      final scrollable = totalWidth <= constraints.maxWidth + 0.5
                          ? calendarWidget
                          : SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: calendarWidget,
                            );

                      if (appState.slots.isNotEmpty) return scrollable;

                      return Column(
                        children: [
                          Expanded(child: scrollable),
                          Divider(height: 1, color: c.hairline),
                          Container(
                            width: double.infinity,
                            color: c.rail,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            child: Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              alignment: WrapAlignment.center,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  'No weekly classes added yet',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w500,
                                    color: c.inkMuted,
                                  ),
                                ),
                                TextButton(
                                  onPressed: () =>
                                      _showAddSlotDialog(context, appState),
                                  style: TextButton.styleFrom(
                                    visualDensity: VisualDensity.compact,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                    ),
                                  ),
                                  child: const Text(
                                    '+ Add class',
                                    style: TextStyle(fontSize: 12.5),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _showAddSlotDialog(BuildContext context, AppState state) async {
    final courseCtrl = TextEditingController(
      text: state.courses.isNotEmpty ? state.courses.first.id : '',
    );
    final startCtrl = TextEditingController(text: '09:00');
    final endCtrl = TextEditingController(text: '10:30');
    final roomCtrl = TextEditingController();
    var dayIdx = 0;
    var slotType = 'Lecture';
    String? errorMsg;

    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setDialogState) => AlertDialog(
            title: const Text('Add weekly class slot'),
            content: SingleChildScrollView(
              child: SizedBox(
                width: 340,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: courseCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Course code (e.g. CSE241)',
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<int>(
                            initialValue: dayIdx,
                            decoration: const InputDecoration(labelText: 'Day'),
                            items: List.generate(
                              7,
                              (i) => DropdownMenuItem(
                                value: i,
                                child: Text(_dayNames[i]),
                              ),
                            ),
                            onChanged: (v) {
                              if (v != null) setDialogState(() => dayIdx = v);
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: slotType,
                            decoration: const InputDecoration(labelText: 'Type'),
                            items: const ['Lecture', 'Lab', 'Tutorial']
                                .map((t) => DropdownMenuItem(value: t, child: Text(t)))
                                .toList(),
                            onChanged: (v) {
                              if (v != null) setDialogState(() => slotType = v);
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: startCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Start (HH:MM)',
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: endCtrl,
                            decoration: const InputDecoration(
                              labelText: 'End (HH:MM)',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: roomCtrl,
                      decoration: const InputDecoration(labelText: 'Room (optional)'),
                    ),
                    if (errorMsg != null) ...[
                      const SizedBox(height: 10),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          errorMsg!,
                          style: TextStyle(fontSize: 12.5, color: ctx.obs.critical),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () async {
                  final code = courseCtrl.text.trim().toUpperCase();
                  final startMin = parseStrictMinutes(startCtrl.text.trim());
                  final endMin = parseStrictMinutes(endCtrl.text.trim());
                  if (code.isEmpty) {
                    setDialogState(() => errorMsg = 'Enter a course code.');
                    return;
                  }
                  if (startMin == null || endMin == null) {
                    setDialogState(
                      () => errorMsg = 'Use valid 24-hour HH:MM times (e.g. 09:00).',
                    );
                    return;
                  }
                  if (endMin <= startMin) {
                    setDialogState(
                      () => errorMsg = 'End time must be after start time.',
                    );
                    return;
                  }
                  final slot = ScheduleSlot(
                    id: 'slot:${DateTime.now().millisecondsSinceEpoch}',
                    courseId: code,
                    dayIndex: dayIdx,
                    startTime: _formatHm(startMin),
                    endTime: _formatHm(endMin),
                    room: roomCtrl.text.trim().isEmpty
                        ? null
                        : roomCtrl.text.trim(),
                    slotType: slotType,
                  );
                  await ref.read(appControllerProvider.notifier).saveSlot(slot);
                  if (ctx.mounted) Navigator.of(ctx).pop();
                },
                child: const Text('Save'),
              ),
            ],
          ),
        ),
      );
    } finally {
      courseCtrl.dispose();
      startCtrl.dispose();
      endCtrl.dispose();
      roomCtrl.dispose();
    }
  }
}

class _DayTitleCell extends StatelessWidget {
  const _DayTitleCell({
    required this.date,
    required this.dayNames,
    required this.onTap,
  });

  final DateTime date;
  final List<String> dayNames;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final now = DateTime.now();
    final dayIdx = date.weekday == DateTime.sunday ? 0 : date.weekday;
    final isToday =
        date.year == now.year && date.month == now.month && date.day == now.day;

    return InkWell(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          border: Border(left: BorderSide(color: c.hairline)),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        child: Row(
          children: [
            Expanded(
              child: Text(
                dayNames[dayIdx],
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: isToday ? c.accent : c.inkMuted,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 4),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: isToday ? c.accent : Colors.transparent,
                borderRadius: BorderRadius.circular(99),
              ),
              child: Text(
                '${date.day}',
                style: ObservatoryType.mono(
                  context,
                  size: 11.5,
                  weight: FontWeight.w600,
                  color: isToday
                      ? Theme.of(context).colorScheme.onPrimary
                      : c.ink,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CompactDeadlinesCell extends StatelessWidget {
  const _CompactDeadlinesCell({
    required this.date,
    required this.appState,
    required this.onSelectAssessment,
    required this.onOpenMore,
  });

  final DateTime date;
  final AppState appState;
  final ValueChanged<Assessment> onSelectAssessment;
  final VoidCallback onOpenMore;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final iso = _iso(date);
    final dayExams =
        appState.assessments.where((a) => a.dateIso == iso).toList();
    final visible = dayExams.take(2).toList();
    final extra = dayExams.length - visible.length;

    final now = DateTime.now();
    final isToday =
        date.year == now.year && date.month == now.month && date.day == now.day;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      decoration: BoxDecoration(
        color: isToday
            ? c.accent.withValues(alpha: isDark ? 0.065 : 0.04)
            : null,
        border: Border(left: BorderSide(color: c.hairline)),
      ),
      padding: const EdgeInsets.fromLTRB(5, 5, 5, 5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final a in visible)
            Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: InkWell(
                onTap: () => onSelectAssessment(a),
                borderRadius: BorderRadius.circular(6),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: c.critical.withValues(alpha: 0.13),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: c.critical.withValues(alpha: 0.36),
                    ),
                  ),
                  child: Text(
                    a.title,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: c.ink,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ),
          if (extra > 0)
            InkWell(
              onTap: onOpenMore,
              borderRadius: BorderRadius.circular(6),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                child: Text(
                  '+$extra more',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: c.accent,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _PlacedSlot {
  const _PlacedSlot({
    required this.slot,
    required this.startMin,
    required this.endMin,
    required this.lane,
    required this.laneCount,
  });

  final ScheduleSlot slot;
  final int startMin;
  final int endMin;
  final int lane;
  final int laneCount;
}

class _HourlyDayColumn extends StatelessWidget {
  const _HourlyDayColumn({
    required this.date,
    required this.appState,
    required this.startHour,
    required this.endHour,
    required this.hourHeight,
    required this.colWidth,
  });

  final DateTime date;
  final AppState appState;
  final int startHour;
  final int endHour;
  final double hourHeight;
  final double colWidth;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final now = DateTime.now();
    final isToday =
        date.year == now.year && date.month == now.month && date.day == now.day;
    final dayIdx = date.weekday == DateTime.sunday ? 0 : date.weekday;
    final parity = weekParityForDate(date);

    final validSlots = <(ScheduleSlot, int, int)>[];
    for (final s in appState.slots) {
      if (s.dayIndex != dayIdx) continue;
      if (s.weekParity != WeekParity.every && s.weekParity != parity) continue;
      final range = _validSlotMinutes(s);
      if (range != null) validSlots.add((s, range.$1, range.$2));
    }

    final placed = _assignOverlapLanes(validSlots);

    final nowMinutes = now.hour * 60 + now.minute;
    final showNowLine =
        isToday && nowMinutes >= startHour * 60 && nowMinutes <= endHour * 60;
    final nowTop = ((nowMinutes - startHour * 60) / 60.0) * hourHeight;

    final nowLabel =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      decoration: BoxDecoration(
        color: isToday
            ? c.accent.withValues(alpha: isDark ? 0.065 : 0.04)
            : null,
        border: Border(left: BorderSide(color: c.hairline)),
      ),
      child: Stack(
        children: [
          for (var h = startHour; h <= endHour; h++)
            Positioned(
              top: (h - startHour) * hourHeight,
              left: 0,
              right: 0,
              child: Divider(
                height: 1,
                thickness: 1,
                color: c.hairline.withValues(alpha: 0.65),
              ),
            ),
          for (final item in placed) _buildPositionedSlot(context, item),
          if (showNowLine)
            Positioned(
              top: math.max(0.0, nowTop - 8.0),
              left: 0,
              right: 0,
              child: IgnorePointer(
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: c.critical,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        nowLabel,
                        style: ObservatoryType.mono(
                          context,
                          size: 9,
                          weight: FontWeight.w700,
                          color: Theme.of(context).colorScheme.onError,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Container(
                        height: 1.5,
                        color: c.critical.withValues(alpha: 0.82),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildPositionedSlot(BuildContext context, _PlacedSlot item) {
    final c = context.obs;
    final slot = item.slot;
    final minGrid = startHour * 60;
    final maxGrid = endHour * 60;
    final clampedStart = item.startMin.clamp(minGrid, maxGrid - 15);
    final clampedEnd = item.endMin.clamp(clampedStart + 15, maxGrid);
    final top = ((clampedStart - minGrid) / 60.0) * hourHeight + 2;
    final height = math.max(
      24.0,
      ((clampedEnd - clampedStart) / 60.0) * hourHeight - 4,
    );

    final innerWidth = math.max(24.0, colWidth - 10);
    final laneWidth = innerWidth / item.laneCount;
    final left = 5.0 + item.lane * laneWidth;
    final width = math.max(20.0, laneWidth - (item.laneCount > 1 ? 3.0 : 0.0));

    final course = appState.schedule.findCourse(slot.courseId);
    final subjectName =
        (course != null && course.name.trim().isNotEmpty)
            ? course.name.trim()
            : slot.courseId;
    final color = parseHexColor(course?.colorHex ?? kDefaultCourseColorHex);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 2.0);
    final compactThreshold = 46.0 * textScale;
    final roomThreshold = 68.0 * textScale;
    final twoLineTitleThreshold = 76.0 * textScale;
    final metaLine =
        [slot.slotType, slot.room].whereType<String>().join(' · ');

    final tooltipMsg = [
      subjectName,
      '${slot.startTime}–${slot.endTime}',
      if (metaLine.isNotEmpty) metaLine,
    ].join(' · ');

    return Positioned(
      top: top,
      left: left,
      width: width,
      height: height,
      child: Tooltip(
        message: tooltipMsg,
        waitDuration: const Duration(milliseconds: 450),
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: item.laneCount > 1 ? 5 : 8,
            vertical: height < compactThreshold ? 3 : 5,
          ),
          decoration: BoxDecoration(
            color: color.withValues(alpha: isDark ? 0.22 : 0.14),
            borderRadius: BorderRadius.circular(9),
            border: Border.all(
              color: color.withValues(alpha: isDark ? 0.56 : 0.48),
              width: 1,
            ),
          ),
          clipBehavior: Clip.hardEdge,
          child: height < compactThreshold
              ? Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    subjectName,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: c.ink,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      subjectName,
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.2,
                        fontWeight: FontWeight.w600,
                        color: c.ink,
                      ),
                      maxLines: height >= twoLineTitleThreshold &&
                              metaLine.isEmpty
                          ? 2
                          : 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${slot.startTime}–${slot.endTime}',
                      style: ObservatoryType.mono(context, size: 10),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (height >= roomThreshold && metaLine.isNotEmpty)
                      Text(
                        metaLine,
                        style: TextStyle(fontSize: 10.5, color: c.inkMuted),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
        ),
      ),
    );
  }

  static List<_PlacedSlot> _assignOverlapLanes(
    List<(ScheduleSlot, int, int)> raw,
  ) {
    if (raw.isEmpty) return const [];
    final sorted = [...raw]..sort((a, b) {
      final c = a.$2.compareTo(b.$2);
      return c != 0 ? c : b.$3.compareTo(a.$3);
    });

    final result = <_PlacedSlot>[];
    var cluster = <(ScheduleSlot, int, int)>[];
    var clusterEnd = -1;

    void flushCluster() {
      if (cluster.isEmpty) return;
      final laneEnds = <int>[];
      final assigned = <(ScheduleSlot, int, int, int)>[];
      for (final item in cluster) {
        var lane = -1;
        for (var i = 0; i < laneEnds.length; i++) {
          if (laneEnds[i] <= item.$2) {
            lane = i;
            laneEnds[i] = item.$3;
            break;
          }
        }
        if (lane == -1) {
          lane = laneEnds.length;
          laneEnds.add(item.$3);
        }
        assigned.add((item.$1, item.$2, item.$3, lane));
      }
      final laneCount = laneEnds.length;
      for (final a in assigned) {
        result.add(
          _PlacedSlot(
            slot: a.$1,
            startMin: a.$2,
            endMin: a.$3,
            lane: a.$4,
            laneCount: laneCount,
          ),
        );
      }
      cluster = [];
      clusterEnd = -1;
    }

    for (final item in sorted) {
      if (cluster.isEmpty || item.$2 < clusterEnd) {
        cluster.add(item);
        clusterEnd = math.max(clusterEnd, item.$3);
      } else {
        flushCluster();
        cluster.add(item);
        clusterEnd = item.$3;
      }
    }
    flushCluster();
    return result;
  }
}

/// Strictly parses `HH:MM` (24-hour clock, 00:00..23:59). Returns null for malformed input.
int? parseStrictMinutes(String hm) {
  final parts = hm.trim().split(':');
  if (parts.length != 2) return null;
  final h = int.tryParse(parts[0]);
  final m = int.tryParse(parts[1]);
  if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) {
    return null;
  }
  return h * 60 + m;
}

(int, int)? _validSlotMinutes(ScheduleSlot s) {
  final start = parseStrictMinutes(s.startTime);
  final end = parseStrictMinutes(s.endTime);
  if (start == null || end == null || end <= start) return null;
  return (start, end);
}

String _formatHm(int minutes) {
  final h = (minutes ~/ 60).toString().padLeft(2, '0');
  final m = (minutes % 60).toString().padLeft(2, '0');
  return '$h:$m';
}

String _iso(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
