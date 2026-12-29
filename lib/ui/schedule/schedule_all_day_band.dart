import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../core/plan/day_agenda_builder.dart';
import '../../core/plan/event_time_classifier.dart';
import '../../core/plan/schedule_resolver.dart';
import '../../theme/tokens.dart';

/// Dynamic `All-day & deadlines` band rendered above the hourly Schedule grid.
/// Collapses completely to 0px when no visible day has untimed, all-day, or
/// end-of-day deadline items. Every visible chip is directly interactive.
class ScheduleAllDayBand extends StatelessWidget {
  const ScheduleAllDayBand({
    super.key,
    required this.days,
    required this.rulerWidth,
    required this.colWidth,
    required this.assessmentsByDate,
    required this.eventsByDate,
    required this.courseColorLookup,
    required this.onTapAssessment,
    required this.onTapCustomEvent,
    required this.onTapDayOverflow,
  });

  final List<DateTime> days;
  final double rulerWidth;
  final double colWidth;
  final Map<String, List<Assessment>> assessmentsByDate;
  final Map<String, List<CustomCalendarEvent>> eventsByDate;
  final Color Function(Assessment) courseColorLookup;
  final ValueChanged<Assessment> onTapAssessment;
  final ValueChanged<CustomCalendarEvent> onTapCustomEvent;
  final ValueChanged<DateTime> onTapDayOverflow;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final itemsByDay = <String, List<DayAgendaItem>>{};
    var anyVisible = false;

    for (final d in days) {
      final iso = ScheduleResolver.formatDateIso(d);
      final agenda = buildDayAgenda(
        sessions: const [],
        assessments: assessmentsByDate[iso] ?? const [],
        customEvents: eventsByDate[iso] ?? const [],
      );
      itemsByDay[iso] = agenda.allDayAndDeadlines;
      if (agenda.allDayAndDeadlines.isNotEmpty) anyVisible = true;
    }

    if (!anyVisible) return const SizedBox.shrink();

    return Container(
      decoration: BoxDecoration(
        color: c.surfaceElevated,
        border: Border(bottom: BorderSide(color: c.hairline)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: rulerWidth,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(6, 7, 4, 6),
              child: Text(
                'All-day',
                style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: c.inkMuted),
              ),
            ),
          ),
          for (final d in days)
            SizedBox(
              width: colWidth,
              child: _AllDayColumnCell(
                items: itemsByDay[ScheduleResolver.formatDateIso(d)] ?? const [],
                courseColorLookup: courseColorLookup,
                onTapAssessment: onTapAssessment,
                onTapCustomEvent: onTapCustomEvent,
                onTapOverflow: () => onTapDayOverflow(d),
              ),
            ),
        ],
      ),
    );
  }
}

class _AllDayColumnCell extends StatelessWidget {
  const _AllDayColumnCell({
    required this.items,
    required this.courseColorLookup,
    required this.onTapAssessment,
    required this.onTapCustomEvent,
    required this.onTapOverflow,
  });

  final List<DayAgendaItem> items;
  final Color Function(Assessment) courseColorLookup;
  final ValueChanged<Assessment> onTapAssessment;
  final ValueChanged<CustomCalendarEvent> onTapCustomEvent;
  final VoidCallback onTapOverflow;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    if (items.isEmpty) return const SizedBox.shrink();

    final visible = items.take(3).toList();
    final overflow = items.length - visible.length;

    return Container(
      decoration: BoxDecoration(border: Border(left: BorderSide(color: c.hairline))),
      padding: const EdgeInsets.fromLTRB(4, 5, 4, 5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final item in visible)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: _AllDayChip(
                item: item,
                courseColorLookup: courseColorLookup,
                onTapAssessment: onTapAssessment,
                onTapCustomEvent: onTapCustomEvent,
              ),
            ),
          if (overflow > 0)
            InkWell(
              onTap: onTapOverflow,
              borderRadius: ObservatoryRadius.chip,
              child: Container(
                constraints: const BoxConstraints(minHeight: 32),
                alignment: Alignment.centerLeft,
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: Text(
                  '+$overflow more',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: c.accent),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _AllDayChip extends StatelessWidget {
  const _AllDayChip({
    required this.item,
    required this.courseColorLookup,
    required this.onTapAssessment,
    required this.onTapCustomEvent,
  });

  final DayAgendaItem item;
  final Color Function(Assessment) courseColorLookup;
  final ValueChanged<Assessment> onTapAssessment;
  final ValueChanged<CustomCalendarEvent> onTapCustomEvent;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    late final Color dotColor;
    late final String title;
    late final String fullBadge;
    late final String? inlineBadge;
    late final VoidCallback onTap;

    switch (item) {
      case DayAgendaAssessment(:final assessment):
        dotColor = item.timeKind == EventTimeKind.dayDeadline
            ? courseColorLookup(assessment)
            : c.solarGold;
        title = assessment.title;
        fullBadge = formatAssessmentTimeBadge(assessment);
        inlineBadge = item.timeKind == EventTimeKind.timeTba
            ? 'Time TBA'
            : fullBadge;
        onTap = () => onTapAssessment(assessment);
      case DayAgendaCustomEvent(:final event):
        dotColor = c.eventAccent;
        title = event.title;
        fullBadge = formatCustomEventTimeBadge(event);
        inlineBadge = null; // Band itself is labeled All-day; maximize title width.
        onTap = () => onTapCustomEvent(event);
      case DayAgendaSession(:final session):
        dotColor = parseHexColor(session.colorHex);
        title = session.courseName;
        fullBadge = session.startTime;
        inlineBadge = session.startTime;
        onTap = () {};
    }

    return Semantics(
      button: true,
      label: '$title, $fullBadge',
      child: Tooltip(
        message: '$title — $fullBadge',
        child: Material(
          color: c.surface,
          borderRadius: ObservatoryRadius.chip,
          child: InkWell(
            onTap: onTap,
            borderRadius: ObservatoryRadius.chip,
            child: Container(
              constraints: const BoxConstraints(minHeight: 34),
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
              decoration: BoxDecoration(
                borderRadius: ObservatoryRadius.chip,
                border: Border.all(
                  color: dotColor.withValues(alpha: isDark ? 0.45 : 0.36),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 6.5,
                    height: 6.5,
                    decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: c.ink),
                    ),
                  ),
                  if (inlineBadge != null) ...[
                    const SizedBox(width: 4),
                    Text(
                      inlineBadge,
                      style: ObservatoryType.mono(
                        context,
                        size: 9.5,
                        weight: FontWeight.w700,
                        color: item.timeKind == EventTimeKind.timeTba ? c.solarGold : c.inkMuted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
