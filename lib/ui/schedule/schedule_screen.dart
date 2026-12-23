import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../core/plan/planner.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../import/timetable_import_dialog.dart';

/// Proportional hourly time-grid timetable with dynamic hour bounds,
/// side-by-side overlap lanes, sticky time axis on mobile horizontal scroll,
/// bounded pinned-exams header, and live "Now" horizon line.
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
  final _hHeaderCtrl = ScrollController();
  final _hBodyCtrl = ScrollController();
  bool _syncingScroll = false;

  @override
  void didUpdateWidget(covariant ScheduleScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialDate != null &&
        widget.focusNonce != oldWidget.focusNonce) {
      _anchor = widget.initialDate!;
    }
  }

  @override
  void initState() {
    super.initState();
    _hHeaderCtrl.addListener(() => _syncHorizontal(_hHeaderCtrl, _hBodyCtrl));
    _hBodyCtrl.addListener(() => _syncHorizontal(_hBodyCtrl, _hHeaderCtrl));
  }

  void _syncHorizontal(ScrollController source, ScrollController target) {
    if (_syncingScroll || !source.hasClients || !target.hasClients) return;
    _syncingScroll = true;
    final clamped = source.offset.clamp(
      target.position.minScrollExtent,
      target.position.maxScrollExtent,
    );
    if ((target.offset - clamped).abs() > 0.5) {
      target.jumpTo(clamped);
    }
    _syncingScroll = false;
  }

  @override
  void dispose() {
    _hHeaderCtrl.dispose();
    _hBodyCtrl.dispose();
    super.dispose();
  }

  DateTime get _weekStart {
    final sundayOffset = _anchor.weekday == DateTime.sunday ? 0 : _anchor.weekday;
    return DateTime(_anchor.year, _anchor.month, _anchor.day - sundayOffset);
  }

  @override
  Widget build(BuildContext context) {
    final appState = ref.watch(appControllerProvider).value ?? const AppState();
    final c = context.obs;
    final mode = appState.calendarViewMode;
    final parity = weekParityForDate(_anchor);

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

    // Expand grid bounds dynamically so early/evening classes are never clipped or moved.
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

    return LayoutBuilder(
      builder: (context, outerConstraints) {
        final isCompact = outerConstraints.maxWidth < 640;
        return Padding(
          padding: EdgeInsets.fromLTRB(
            isCompact ? 14 : 24,
            18,
            isCompact ? 14 : 24,
            14,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    Wrap(
                      spacing: 12,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          'Schedule',
                          style: ObservatoryType.display(context, size: 24),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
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
                          onPressed: () => setState(
                            () => _anchor = DateTime(
                              _anchor.year,
                              _anchor.month,
                              _anchor.day -
                                  (mode == CalendarViewMode.week ? 7 : 1),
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
                          onPressed: () => setState(
                            () => _anchor = DateTime(
                              _anchor.year,
                              _anchor.month,
                              _anchor.day +
                                  (mode == CalendarViewMode.week ? 7 : 1),
                            ),
                          ),
                          icon: const Icon(Icons.chevron_right_rounded),
                        ),
                        SegmentedButton<CalendarViewMode>(
                          showSelectedIcon: false,
                          segments: CalendarViewMode.values
                              .map(
                                (m) =>
                                    ButtonSegment(value: m, label: Text(m.label)),
                              )
                              .toList(),
                          selected: {mode},
                          onSelectionChanged: (s) => ref
                              .read(appControllerProvider.notifier)
                              .setCalendarMode(s.first),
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
                          onPressed: () => _showAddSlotDialog(context, appState),
                          icon: const Icon(Icons.add_rounded, size: 17),
                          label: const Text('Class'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // Proportional hourly timetable surface with pinned time axis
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
                      const axisWidth = 54.0;
                      final availForDays =
                          (constraints.maxWidth - axisWidth).clamp(120.0, 4000.0);
                      const minColWidth = 132.0;
                      final colWidth =
                          visibleDays.length * minColWidth > availForDays
                              ? minColWidth
                              : availForDays / visibleDays.length;
                      final daysWidth = colWidth * visibleDays.length;
                      final needsHScroll = daysWidth > availForDays + 0.5;
                      final gridHeight =
                          (endHour - startHour) * _hourHeight + 20.0;

                      final headerRow = IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final date in visibleDays)
                              SizedBox(
                                width: colWidth,
                                child: _DayHeaderWrapper(
                                  date: date,
                                  dayNames: _dayNames,
                                  appState: appState,
                                  onSelectAssessment: widget.onSelectAssessment,
                                ),
                              ),
                          ],
                        ),
                      );

                      final bodyColumns = Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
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
                      );

                      return Column(
                        children: [
                          // Bounded pinned day headers + assessments strip
                          Container(
                            color: c.rail,
                            constraints: BoxConstraints(
                              maxHeight:
                                  (constraints.maxHeight * 0.34).clamp(64.0, 156.0),
                            ),
                            child: SingleChildScrollView(
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const SizedBox(width: axisWidth),
                                  Expanded(
                                    child: needsHScroll
                                        ? SingleChildScrollView(
                                            controller: _hHeaderCtrl,
                                            scrollDirection: Axis.horizontal,
                                            child: SizedBox(
                                              width: daysWidth,
                                              child: headerRow,
                                            ),
                                          )
                                        : headerRow,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          Divider(height: 1, color: c.hairline),

                          // Scrollable hourly body with sticky left time axis
                          Expanded(
                            child: SingleChildScrollView(
                              child: SizedBox(
                                height: gridHeight,
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    SizedBox(
                                      width: axisWidth,
                                      child: Stack(
                                        children: [
                                          for (var h = startHour; h <= endHour; h++)
                                            Positioned(
                                              top: (h - startHour) * _hourHeight + 4,
                                              left: 8,
                                              child: Text(
                                                '${h.toString().padLeft(2, '0')}:00',
                                                style: ObservatoryType.mono(
                                                  context,
                                                  size: 11,
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    Expanded(
                                      child: needsHScroll
                                          ? SingleChildScrollView(
                                              controller: _hBodyCtrl,
                                              scrollDirection: Axis.horizontal,
                                              child: SizedBox(
                                                width: daysWidth,
                                                child: bodyColumns,
                                              ),
                                            )
                                          : bodyColumns,
                                    ),
                                  ],
                                ),
                              ),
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

class _DayHeaderWrapper extends StatelessWidget {
  const _DayHeaderWrapper({
    required this.date,
    required this.dayNames,
    required this.appState,
    required this.onSelectAssessment,
  });

  final DateTime date;
  final List<String> dayNames;
  final AppState appState;
  final ValueChanged<Assessment> onSelectAssessment;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final now = DateTime.now();
    final dayIdx = date.weekday == DateTime.sunday ? 0 : date.weekday;
    final parity = weekParityForDate(date);
    final isToday =
        date.year == now.year && date.month == now.month && date.day == now.day;

    final iso =
        '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    final dayExams =
        appState.assessments.where((a) => a.dateIso == iso).toList();
    // Unparseable or malformed class slots render honestly here instead of fake 08:00 blocks.
    final unplacedSlots = appState.slots
        .where(
          (s) =>
              s.dayIndex == dayIdx &&
              (s.weekParity == WeekParity.every || s.weekParity == parity) &&
              _validSlotMinutes(s) == null,
        )
        .toList();

    return Container(
      decoration: BoxDecoration(
        border: Border(left: BorderSide(color: c.hairline)),
      ),
      padding: const EdgeInsets.fromLTRB(8, 10, 8, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                dayNames[dayIdx],
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: isToday ? c.accent : c.inkMuted,
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: isToday ? c.accent : Colors.transparent,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  '${date.day}',
                  style: ObservatoryType.mono(
                    context,
                    size: 12,
                    weight: FontWeight.w600,
                    color: isToday
                        ? Theme.of(context).colorScheme.onPrimary
                        : c.ink,
                  ),
                ),
              ),
            ],
          ),
          if (dayExams.isNotEmpty) ...[
            const SizedBox(height: 6),
            for (final a in dayExams)
              GestureDetector(
                onTap: () => onSelectAssessment(a),
                child: Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 4),
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                  decoration: BoxDecoration(
                    color: c.critical.withValues(alpha: 0.13),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: c.critical.withValues(alpha: 0.42)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        a.title,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: c.ink,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        '${a.startTime ?? '—'} · ${a.room ?? '—'}',
                        style: ObservatoryType.mono(context, size: 10.5),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ),
          ],
          if (unplacedSlots.isNotEmpty) ...[
            const SizedBox(height: 4),
            for (final s in unplacedSlots)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 4),
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                decoration: BoxDecoration(
                  color: c.surfaceElevated,
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(color: c.hairlineStrong),
                ),
                child: Text(
                  '${s.courseId} · ${s.startTime.isEmpty ? '—' : s.startTime}',
                  style: ObservatoryType.mono(context, size: 10.5),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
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

    return Container(
      decoration: BoxDecoration(
        color: isToday ? c.accentSoft.withValues(alpha: 0.25) : null,
        border: Border(left: BorderSide(color: c.hairline)),
      ),
      child: Stack(
        children: [
          // Crisp hourly grid lines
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

          // Proportionally placed weekly class slots with overlap lanes
          for (final item in placed) _buildPositionedSlot(context, item),

          // Luminous "Now" horizon line on Today
          if (showNowLine)
            Positioned(
              top: math.max(0.0, nowTop - 3.5),
              left: 0,
              right: 0,
              child: Row(
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: c.accent,
                      shape: BoxShape.circle,
                    ),
                  ),
                  Expanded(
                    child: Container(height: 1.5, color: c.accent),
                  ),
                ],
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
    final color = parseHexColor(course?.colorHex ?? '#2563EB');
    final textScale = MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 2.0);
    final compactThreshold = 46.0 * textScale;
    final roomThreshold = 70.0 * textScale;

    return Positioned(
      top: top,
      left: left,
      width: width,
      height: height,
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: item.laneCount > 1 ? 5 : 8,
          vertical: height < compactThreshold ? 3 : 6,
        ),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: color.withValues(alpha: 0.42), width: 1),
        ),
        clipBehavior: Clip.hardEdge,
        child: height < compactThreshold
            ? Row(
                children: [
                  Container(
                    width: 5,
                    height: 5,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      '${slot.courseId} · ${slot.startTime}',
                      style: ObservatoryType.mono(
                        context,
                        size: 10.5,
                        weight: FontWeight.w600,
                        color: c.ink,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: color,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          slot.courseId,
                          style: ObservatoryType.mono(
                            context,
                            size: 11.5,
                            weight: FontWeight.w600,
                            color: c.ink,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${slot.startTime}–${slot.endTime}',
                    style: ObservatoryType.mono(context, size: 10.5),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (height >= roomThreshold &&
                      (slot.room != null || slot.slotType != null))
                    Text(
                      [slot.slotType, slot.room].whereType<String>().join(' · '),
                      style: TextStyle(fontSize: 11, color: c.inkMuted),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
      ),
    );
  }

  /// Groups overlapping intervals into clusters and assigns non-overlapping side-by-side lanes.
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
