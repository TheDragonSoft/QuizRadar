import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../core/plan/planner.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../import/timetable_import_dialog.dart';

class ScheduleScreen extends ConsumerStatefulWidget {
  const ScheduleScreen({super.key, required this.onSelectAssessment});

  final ValueChanged<Assessment> onSelectAssessment;

  @override
  ConsumerState<ScheduleScreen> createState() => _ScheduleScreenState();
}

class _ScheduleScreenState extends ConsumerState<ScheduleScreen> {
  static const _dayNames = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
  DateTime _anchor = DateTime.now();

  DateTime get _weekStart {
    final d = DateTime(_anchor.year, _anchor.month, _anchor.day);
    final sundayOffset = d.weekday == DateTime.sunday ? 0 : d.weekday;
    return d.subtract(Duration(days: sundayOffset));
  }

  @override
  Widget build(BuildContext context) {
    final appState = ref.watch(appControllerProvider).value ?? const AppState();
    final c = context.obs;
    final mode = appState.calendarViewMode;
    final parity = weekParityForDate(_anchor);

    final visibleDays = switch (mode) {
      CalendarViewMode.day => [DateTime(_anchor.year, _anchor.month, _anchor.day)],
      CalendarViewMode.threeDay => List.generate(
        3,
        (i) => DateTime(_anchor.year, _anchor.month, _anchor.day)
            .add(Duration(days: i)),
      ),
      CalendarViewMode.week => List.generate(
        7,
        (i) => _weekStart.add(Duration(days: i)),
      ),
    };

    final isCompact = MediaQuery.sizeOf(context).width < 680;
    return Padding(
      padding: EdgeInsets.fromLTRB(isCompact ? 16 : 24, 20, isCompact ? 16 : 24, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Schedule', style: Theme.of(context).textTheme.headlineSmall),
                  const SizedBox(width: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: c.surfaceElevated,
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(color: c.hairline),
                    ),
                    child: Text(
                      parity == WeekParity.weekA ? 'Week A' : 'Week B',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: c.inkMuted,
                      ),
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
                      () => _anchor = _anchor.subtract(
                        Duration(days: mode == CalendarViewMode.week ? 7 : 1),
                      ),
                    ),
                    icon: const Icon(Icons.chevron_left_rounded),
                  ),
                  TextButton(
                    onPressed: () => setState(() => _anchor = DateTime.now()),
                    child: const Text('Today'),
                  ),
                  IconButton(
                    tooltip: 'Next',
                    onPressed: () => setState(
                      () => _anchor = _anchor.add(
                        Duration(days: mode == CalendarViewMode.week ? 7 : 1),
                      ),
                    ),
                    icon: const Icon(Icons.chevron_right_rounded),
                  ),
                  SegmentedButton<CalendarViewMode>(
                    showSelectedIcon: false,
                    segments: CalendarViewMode.values
                        .map((m) => ButtonSegment(value: m, label: Text(m.label)))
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
          const SizedBox(height: 16),

          Expanded(
            child: LayoutBuilder(
              builder: (ctx, constraints) {
                final minColWidth = 132.0;
                final needsScroll = visibleDays.length * minColWidth > constraints.maxWidth;
                if (!needsScroll) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < visibleDays.length; i++) ...[
                        if (i > 0) const SizedBox(width: 10),
                        Expanded(
                          child: _DayColumn(
                            date: visibleDays[i],
                            dayLabel: _dayNames[
                                visibleDays[i].weekday == DateTime.sunday
                                    ? 0
                                    : visibleDays[i].weekday],
                            appState: appState,
                            onSelectAssessment: widget.onSelectAssessment,
                          ),
                        ),
                      ],
                    ],
                  );
                }
                return ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: visibleDays.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 10),
                  itemBuilder: (_, i) => SizedBox(
                    width: 152,
                    child: _DayColumn(
                      date: visibleDays[i],
                      dayLabel: _dayNames[
                          visibleDays[i].weekday == DateTime.sunday
                              ? 0
                              : visibleDays[i].weekday],
                      appState: appState,
                      onSelectAssessment: widget.onSelectAssessment,
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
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
                              (i) => DropdownMenuItem(value: i, child: Text(_dayNames[i])),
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
                            decoration: const InputDecoration(labelText: 'Start (HH:MM)'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: endCtrl,
                            decoration: const InputDecoration(labelText: 'End (HH:MM)'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: roomCtrl,
                      decoration: const InputDecoration(labelText: 'Room (optional)'),
                    ),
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
                  if (code.isEmpty) return;
                  final slot = ScheduleSlot(
                    id: 'slot:${DateTime.now().millisecondsSinceEpoch}',
                    courseId: code,
                    dayIndex: dayIdx,
                    startTime: startCtrl.text.trim(),
                    endTime: endCtrl.text.trim(),
                    room: roomCtrl.text.trim().isEmpty ? null : roomCtrl.text.trim(),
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

class _DayColumn extends StatelessWidget {
  const _DayColumn({
    required this.date,
    required this.dayLabel,
    required this.appState,
    required this.onSelectAssessment,
  });

  final DateTime date;
  final String dayLabel;
  final AppState appState;
  final ValueChanged<Assessment> onSelectAssessment;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final now = DateTime.now();
    final isToday =
        date.year == now.year && date.month == now.month && date.day == now.day;
    final iso =
        '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    final dayIdx = date.weekday == DateTime.sunday ? 0 : date.weekday;
    final parity = weekParityForDate(date);

    final daySlots = appState.slots
        .where(
          (s) =>
              s.dayIndex == dayIdx &&
              (s.weekParity == WeekParity.every || s.weekParity == parity),
        )
        .toList()
      ..sort((a, b) => a.startTime.compareTo(b.startTime));

    final dayExams = appState.assessments
        .where((a) => a.dateIso == iso)
        .toList();

    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isToday ? c.accent : c.hairline,
          width: isToday ? 1.4 : 1,
        ),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                Text(
                  dayLabel,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: isToday ? c.accent : c.inkMuted,
                  ),
                ),
                const Spacer(),
                Text(
                  '${date.day}',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: isToday ? c.accent : c.ink,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: c.hairline),
          Expanded(
            child: (daySlots.isEmpty && dayExams.isEmpty)
                ? Center(
                    child: Text(
                      '—',
                      style: TextStyle(fontSize: 14, color: c.inkMuted),
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.all(8),
                    children: [
                      for (final a in dayExams)
                        _ExamChip(
                          assessment: a,
                          course: appState.schedule.findCourse(a.courseId),
                          onTap: () => onSelectAssessment(a),
                        ),
                      for (final s in daySlots)
                        _SlotTile(
                          slot: s,
                          course: appState.schedule.findCourse(s.courseId),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _ExamChip extends StatelessWidget {
  const _ExamChip({
    required this.assessment,
    required this.course,
    required this.onTap,
  });

  final Assessment assessment;
  final Course? course;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: c.critical.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: c.critical.withValues(alpha: 0.4)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              assessment.title,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: c.ink,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 3),
            Text(
              '${assessment.startTime ?? '—'} · ${assessment.room ?? '—'}',
              style: TextStyle(
                fontSize: 11.5,
                color: c.inkMuted,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SlotTile extends StatelessWidget {
  const _SlotTile({required this.slot, required this.course});

  final ScheduleSlot slot;
  final Course? course;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final color = parseHexColor(course?.colorHex ?? '#2563EB');

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: c.surfaceElevated,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(width: 3.5, color: color),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      slot.courseId,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: c.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${slot.startTime}–${slot.endTime}',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: c.inkMuted,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    if (slot.room != null || slot.slotType != null)
                      Text(
                        [slot.slotType, slot.room].whereType<String>().join(' · '),
                        style: TextStyle(fontSize: 11.5, color: c.inkMuted),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
