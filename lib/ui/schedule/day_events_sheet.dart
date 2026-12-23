import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../theme/tokens.dart';

/// Clean bottom sheet showing every assessment & class slot on a tapped day.
class DayEventsSheet extends StatelessWidget {
  const DayEventsSheet({
    super.key,
    required this.date,
    required this.assessments,
    required this.slots,
    required this.schedule,
    required this.onSelectAssessment,
  });

  final DateTime date;
  final List<Assessment> assessments;
  final List<ScheduleSlot> slots;
  final ScheduleData schedule;
  final ValueChanged<Assessment> onSelectAssessment;

  static const _weekdays = [
    'Sunday',
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
  ];
  static const _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final dayIdx = date.weekday == DateTime.sunday ? 0 : date.weekday;
    final title = '${_weekdays[dayIdx]}, ${_months[date.month - 1]} ${date.day}';

    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
        border: Border.all(color: c.hairline),
      ),
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.72,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 10),
          Container(
            width: 38,
            height: 4,
            decoration: BoxDecoration(
              color: c.hairlineStrong,
              borderRadius: BorderRadius.circular(99),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 12, 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: ObservatoryType.display(context, size: 19),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded, size: 20),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: c.hairline),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
              children: [
                if (assessments.isEmpty && slots.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Text(
                      'No classes or deadlines on this day.',
                      style: TextStyle(fontSize: 13.5, color: c.inkMuted),
                    ),
                  ),
                if (assessments.isNotEmpty) ...[
                  Text(
                    'Deadlines & exams (${assessments.length})',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 10),
                  for (final a in assessments) ...[
                    _DayAssessmentTile(
                      assessment: a,
                      course: schedule.findCourse(a.courseId),
                      onTap: () {
                        Navigator.of(context).pop();
                        onSelectAssessment(a);
                      },
                    ),
                    const SizedBox(height: 8),
                  ],
                ],
                if (slots.isNotEmpty) ...[
                  if (assessments.isNotEmpty) const SizedBox(height: 10),
                  Text(
                    'Weekly classes (${slots.length})',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 10),
                  for (final s in slots) ...[
                    _DaySlotTile(
                      slot: s,
                      course: schedule.findCourse(s.courseId),
                    ),
                    const SizedBox(height: 8),
                  ],
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DayAssessmentTile extends StatelessWidget {
  const _DayAssessmentTile({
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
    final color = parseHexColor(course?.colorHex ?? '#2563EB');

    return Material(
      color: c.surfaceElevated,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: c.hairline),
          ),
          child: Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      assessment.title,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: c.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        if (course != null && course!.name.trim().isNotEmpty)
                          course!.name.trim()
                        else if (assessment.courseName != null &&
                            assessment.courseName!.trim().isNotEmpty)
                          assessment.courseName!.trim()
                        else if (assessment.courseId != null)
                          assessment.courseId!,
                        assessment.type.label,
                        if (assessment.room != null &&
                            assessment.room!.trim().isNotEmpty)
                          'Room ${assessment.room!.trim()}',
                      ].join(' · '),
                      style: TextStyle(fontSize: 12, color: c.inkMuted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Text(
                assessment.startTime ?? '—',
                style: ObservatoryType.mono(context, size: 12),
              ),
              const SizedBox(width: 4),
              Icon(Icons.chevron_right_rounded, size: 18, color: c.inkMuted),
            ],
          ),
        ),
      ),
    );
  }
}

class _DaySlotTile extends StatelessWidget {
  const _DaySlotTile({required this.slot, required this.course});

  final ScheduleSlot slot;
  final Course? course;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final color = parseHexColor(course?.colorHex ?? '#2563EB');

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  (course != null && course!.name.trim().isNotEmpty)
                      ? course!.name.trim()
                      : slot.courseId,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: c.ink,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  [slot.slotType, slot.room].whereType<String>().join(' · '),
                  style: TextStyle(fontSize: 12, color: c.inkMuted),
                ),
              ],
            ),
          ),
          Text(
            '${slot.startTime}–${slot.endTime}',
            style: ObservatoryType.mono(context, size: 12),
          ),
        ],
      ),
    );
  }
}
