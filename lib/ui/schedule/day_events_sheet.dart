import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../core/plan/schedule_resolver.dart';
import '../../core/util/external_url_guard.dart';
import '../../theme/tokens.dart';

/// Clean bottom sheet showing every assessment & resolved class session on a tapped day.
class DayEventsSheet extends StatelessWidget {
  const DayEventsSheet({
    super.key,
    required this.date,
    required this.assessments,
    required this.slots,
    required this.schedule,
    required this.onSelectAssessment,
    this.resolvedSessions,
    this.onSelectSlot,
  });

  final DateTime date;
  final List<Assessment> assessments;
  final List<ScheduleSlot> slots;
  final List<ResolvedClassSession>? resolvedSessions;
  final ScheduleData schedule;
  final ValueChanged<Assessment> onSelectAssessment;
  final ValueChanged<ScheduleSlot>? onSelectSlot;

  static const _weekdays = [
    'Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday',
  ];
  static const _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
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
                  tooltip: 'Close',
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
                if (assessments.isEmpty && (resolvedSessions ?? const []).isEmpty && slots.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Text('No classes or deadlines on this day.', style: TextStyle(fontSize: 13.5, color: c.inkMuted)),
                  ),
                if (assessments.isNotEmpty) ...[
                  Text('Deadlines & exams (${assessments.length})', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 10),
                  for (final a in assessments) ...[
                    _DayAssessmentTile(
                      assessment: a,
                      course: schedule.findCourse(a.courseId),
                      onTap: () { Navigator.of(context).pop(); onSelectAssessment(a); },
                    ),
                    const SizedBox(height: 8),
                  ],
                ],
                ...() {
                  final list = resolvedSessions != null
                      ? [
                          for (final ses in resolvedSessions!)
                            (
                              ScheduleSlot(
                                id: ses.id, courseId: ses.courseId, dayIndex: dayIdx,
                                startTime: ses.startTime, endTime: ses.endTime, room: ses.room,
                                slotType: ses.provenanceLabel ?? ses.slotType ?? (ses.isExtra ? 'Extra session' : null),
                              ),
                              ses.baseSlot,
                            ),
                        ]
                      : [for (final s in slots) (s, s)];
                  if (list.isEmpty) return const <Widget>[];
                  return <Widget>[
                    if (assessments.isNotEmpty) const SizedBox(height: 10),
                    Text('Weekly classes (${list.length})', style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 10),
                    for (final (displaySlot, editSlot) in list) ...[
                      _DaySlotTile(
                        slot: displaySlot,
                        course: schedule.findCourse(displaySlot.courseId),
                        onTap: (onSelectSlot == null || editSlot == null)
                            ? null
                            : () { Navigator.of(context).pop(); onSelectSlot!(editSlot); },
                      ),
                      const SizedBox(height: 8),
                    ],
                  ];
                }(),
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
    final color = parseHexColor(course?.colorHex ?? kDefaultCourseColorHex);
    final subject = (course != null && course!.name.trim().isNotEmpty)
        ? course!.name.trim()
        : (assessment.courseName?.trim().isNotEmpty ?? false)
            ? assessment.courseName!.trim()
            : assessment.courseId;

    return Material(
      color: c.surfaceElevated,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: c.hairline),
      ),
      clipBehavior: Clip.hardEdge,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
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
                        if (subject != null) subject,
                        assessment.type.label,
                        if (assessment.room?.trim().isNotEmpty ?? false)
                          formatRoomLabel(assessment.room),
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
  const _DaySlotTile({required this.slot, required this.course, this.onTap});

  final ScheduleSlot slot;
  final Course? course;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final color = parseHexColor(course?.colorHex ?? kDefaultCourseColorHex);
    final name = (course != null && course!.name.trim().isNotEmpty)
        ? course!.name.trim()
        : slot.courseId;
    final meta = [slot.slotType, slot.room].whereType<String>().join(' · ');

    return Semantics(
      button: onTap != null,
      label: '$name, ${slot.startTime}–${slot.endTime}'
          '${meta.isEmpty ? '' : ', $meta'}${onTap != null ? '. Tap to edit.' : ''}',
      child: Material(
        color: color.withValues(alpha: 0.10),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: color.withValues(alpha: 0.35)),
        ),
        clipBehavior: Clip.hardEdge,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        name,
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.ink),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        meta.isEmpty ? 'Room —' : meta,
                        style: TextStyle(fontSize: 12, color: c.inkMuted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text('${slot.startTime}–${slot.endTime}', style: ObservatoryType.mono(context, size: 12)),
                if (onTap != null) ...[
                  const SizedBox(width: 4),
                  Icon(Icons.chevron_right_rounded, size: 18, color: c.inkMuted),
                ],
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
