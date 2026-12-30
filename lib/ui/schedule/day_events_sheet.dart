import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../core/plan/day_agenda_builder.dart';
import '../../core/plan/event_time_classifier.dart';
import '../../core/plan/schedule_resolver.dart';
import '../../core/util/date_formatters.dart';
import '../../core/util/external_url_guard.dart';
import '../../theme/tokens.dart';
import '../shared/observatory_ui.dart';

/// Clean bottom sheet showing every all-day/deadline item and chronologically
/// ordered class, exam, and personal event on a tapped day.
class DayEventsSheet extends StatelessWidget {
  const DayEventsSheet({
    super.key,
    required this.date,
    required this.assessments,
    required this.slots,
    required this.schedule,
    required this.onSelectAssessment,
    this.resolvedSessions,
    this.customEvents = const [],
    this.onSelectSlot,
    this.onSelectCustomEvent,
  });

  final DateTime date;
  final List<Assessment> assessments;
  final List<ScheduleSlot> slots;
  final List<ResolvedClassSession>? resolvedSessions;
  final List<CustomCalendarEvent> customEvents;
  final ScheduleData schedule;
  final ValueChanged<Assessment> onSelectAssessment;
  final ValueChanged<ScheduleSlot>? onSelectSlot;
  final ValueChanged<CustomCalendarEvent>? onSelectCustomEvent;

  static const _weekdays = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];
  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final dayIdx = date.weekday == DateTime.sunday ? 0 : date.weekday;
    final title = '${_weekdays[dayIdx]}, ${_months[date.month - 1]} ${date.day}';
    final dateIso = ScheduleResolver.formatDateIso(date);

    final sessions = resolvedSessions ?? [
      for (final s in slots)
        ResolvedClassSession(
          id: s.id, courseId: s.courseId,
          courseName: schedule.findCourse(s.courseId)?.displayName ?? s.courseId,
          colorHex: schedule.findCourse(s.courseId)?.colorHex ?? kDefaultCourseColorHex,
          dateIso: dateIso, startTime: s.startTime, endTime: s.endTime,
          room: s.room, slotType: s.slotType, baseSlot: s,
        ),
    ];

    final agenda = buildDayAgenda(sessions: sessions, assessments: assessments, customEvents: customEvents);

    Widget buildItem(DayAgendaItem item, int revealIndex) {
      final tile = switch (item) {
        DayAgendaAssessment(:final assessment) => _DayAssessmentTile(
            assessment: assessment, course: schedule.findCourse(assessment.courseId),
            onTap: () { Navigator.of(context).pop(); onSelectAssessment(assessment); },
          ),
        DayAgendaSession(:final session) => _DaySessionTile(
            session: session,
            onTap: (onSelectSlot == null || session.baseSlot == null)
                ? null
                : () { Navigator.of(context).pop(); onSelectSlot!(session.baseSlot!); },
          ),
        DayAgendaCustomEvent(:final event) => _DayCustomEventTile(
            event: event,
            onTap: onSelectCustomEvent == null
                ? null
                : () { Navigator.of(context).pop(); onSelectCustomEvent!(event); },
          ),
      };
      return revealIndex < 6
          ? ObservatoryStaggeredReveal(index: revealIndex, child: tile)
          : tile;
    }

    var revealIdx = 0;

    return ObservatorySheetFrame(
      title: title,
      showCloseButton: true,
      contentPadding: EdgeInsets.zero,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.68),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
          children: [
            if (agenda.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: ObservatoryEmptyState(
                  emblem: ObservatoryEmptyEmblemKind.scheduleClearDay,
                  title: 'Clear day',
                  body: 'No classes, deadlines, or events on this day.',
                  compact: true,
                ),
              ),
            if (agenda.allDayAndDeadlines.isNotEmpty) ...[
              Text(
                'All-day & deadlines (${agenda.allDayAndDeadlines.length})',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.inkMuted),
              ),
              const SizedBox(height: 10),
              for (final item in agenda.allDayAndDeadlines) ...[
                buildItem(item, revealIdx++),
                const SizedBox(height: 8),
              ],
            ],
            if (agenda.timedItems.isNotEmpty) ...[
              if (agenda.allDayAndDeadlines.isNotEmpty) const SizedBox(height: 10),
              Text(
                'Timeline (${agenda.timedItems.length})',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.inkMuted),
              ),
              const SizedBox(height: 10),
              for (final item in agenda.timedItems) ...[
                buildItem(item, revealIdx++),
                const SizedBox(height: 8),
              ],
            ],
          ],
        ),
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
    final subject = course?.displayName ?? assessment.courseName ?? assessment.courseId;
    final subtitle = formatInlineCardMeta([
      subject,
      assessment.type.label,
      formatRoomLabel(assessment.room),
    ]);
    final badge = formatAssessmentTimeBadge(assessment);

    return ObservatoryInteractiveCard(
      onTap: onTap,
      backgroundColor: c.surfaceElevated,
      borderRadius: ObservatoryRadius.card,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Row(
        children: [
          Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(assessment.title, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: c.ink)),
                if (subtitle.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(subtitle, style: TextStyle(fontSize: 12, color: c.inkMuted)),
                ],
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(badge, style: ObservatoryType.mono(context, size: 11.5, weight: FontWeight.w700, color: c.ink)),
          const SizedBox(width: 4),
          Icon(Icons.chevron_right_rounded, size: 18, color: c.inkMuted),
        ],
      ),
    );
  }
}

class _DaySessionTile extends StatelessWidget {
  const _DaySessionTile({required this.session, this.onTap});

  final ResolvedClassSession session;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final color = parseHexColor(session.colorHex);
    final meta = formatInlineCardMeta([
      session.provenanceLabel ?? session.slotType ?? (session.isExtra ? 'Extra session' : 'Class'),
      formatRoomLabel(session.room),
    ]);

    return ObservatoryInteractiveCard(
      onTap: onTap,
      backgroundColor: color.withValues(alpha: 0.10),
      borderColor: color.withValues(alpha: 0.35),
      borderRadius: ObservatoryRadius.card,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Row(
        children: [
          Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  session.courseName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: session.isCancelled ? c.inkMuted : c.ink,
                    decoration: session.isCancelled ? TextDecoration.lineThrough : null,
                  ),
                ),
                if (meta.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(meta, style: TextStyle(fontSize: 12, color: c.inkMuted)),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text('${session.startTime}–${session.endTime}', style: ObservatoryType.mono(context, size: 11.5)),
          if (onTap != null) ...[
            const SizedBox(width: 4),
            Icon(Icons.chevron_right_rounded, size: 18, color: c.inkMuted),
          ],
        ],
      ),
    );
  }
}

class _DayCustomEventTile extends StatelessWidget {
  const _DayCustomEventTile({required this.event, this.onTap});

  final CustomCalendarEvent event;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final meta = formatInlineCardMeta(['Personal', formatRoomLabel(event.room), event.notes]);
    final badge = formatCustomEventTimeBadge(event);

    return ObservatoryInteractiveCard(
      onTap: onTap,
      backgroundColor: c.surfaceElevated,
      borderColor: c.eventAccent.withValues(alpha: 0.40),
      borderRadius: ObservatoryRadius.card,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Row(
        children: [
          Container(width: 8, height: 8, decoration: BoxDecoration(color: c.eventAccent, shape: BoxShape.circle)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(event.title, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: c.ink)),
                if (meta.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: c.inkMuted)),
                ],
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(badge, style: ObservatoryType.mono(context, size: 11.5, weight: FontWeight.w700, color: c.eventAccent)),
          if (onTap != null) ...[
            const SizedBox(width: 4),
            Icon(Icons.chevron_right_rounded, size: 18, color: c.inkMuted),
          ],
        ],
      ),
    );
  }
}
