import '../models/models.dart';
import 'event_time_classifier.dart';
import 'schedule_resolver.dart';

/// Unified agenda item for a single calendar date, shared across Desktop
/// Schedule all-day bands, `DayEventsSheet`, and `MobileScheduleView`.
sealed class DayAgendaItem {
  const DayAgendaItem({
    required this.timeKind,
    required this.startMinutes,
    required this.endMinutes,
    required this.sortTitle,
  });

  final EventTimeKind timeKind;
  final int? startMinutes;
  final int? endMinutes;
  final String sortTitle;
}

final class DayAgendaSession extends DayAgendaItem {
  DayAgendaSession(this.session)
      : super(
          timeKind: EventTimeKind.timedBlock,
          startMinutes: session.startMinutes,
          endMinutes: session.endMinutes,
          sortTitle: session.courseName.toLowerCase(),
        );

  final ResolvedClassSession session;
}

final class DayAgendaAssessment extends DayAgendaItem {
  DayAgendaAssessment(this.assessment, {required super.timeKind})
      : super(
          startMinutes: parseStrictClockMinutes(assessment.startTime),
          endMinutes: _validEndMinutes(assessment.startTime, assessment.endTime),
          sortTitle: assessment.title.toLowerCase(),
        );

  DayAgendaAssessment._parsed(
    this.assessment,
    ParsedEventTime parsed,
  ) : super(
          timeKind: parsed.kind,
          startMinutes: parsed.startMinutes,
          endMinutes: parsed.endMinutes,
          sortTitle: assessment.title.toLowerCase(),
        );

  final Assessment assessment;
}

final class DayAgendaCustomEvent extends DayAgendaItem {
  DayAgendaCustomEvent(this.event, {required super.timeKind})
      : super(
          startMinutes: parseStrictClockMinutes(event.startTime),
          endMinutes: _validEndMinutes(event.startTime, event.endTime),
          sortTitle: event.title.toLowerCase(),
        );

  DayAgendaCustomEvent._parsed(
    this.event,
    ParsedEventTime parsed,
  ) : super(
          timeKind: parsed.kind,
          startMinutes: parsed.startMinutes,
          endMinutes: parsed.endMinutes,
          sortTitle: event.title.toLowerCase(),
        );

  final CustomCalendarEvent event;
}

int? _validEndMinutes(String? startRaw, String? endRaw) {
  final s = parseStrictClockMinutes(startRaw);
  final e = parseStrictClockMinutes(endRaw);
  if (s != null && e != null && e > s) return e;
  return null;
}

/// Structured single-day agenda partitioned into:
/// - [allDayAndDeadlines]: ordered `dayDeadline` -> `timeTba` -> `allDay`
/// - [timedItems]: strictly chronological by `startMinutes`
class DayAgenda {
  const DayAgenda({
    this.allDayAndDeadlines = const [],
    this.timedItems = const [],
  });

  final List<DayAgendaItem> allDayAndDeadlines;
  final List<DayAgendaItem> timedItems;

  bool get isEmpty => allDayAndDeadlines.isEmpty && timedItems.isEmpty;
  int get totalCount => allDayAndDeadlines.length + timedItems.length;
}

/// Builds a deterministic [DayAgenda] for a date's resolved sessions,
/// dated assessments, and dated custom events. Undated items are omitted.
DayAgenda buildDayAgenda({
  required List<ResolvedClassSession> sessions,
  required List<Assessment> assessments,
  required List<CustomCalendarEvent> customEvents,
}) {
  final allDay = <DayAgendaItem>[];
  final timed = <DayAgendaItem>[];

  for (final s in sessions) {
    timed.add(DayAgendaSession(s));
  }

  for (final a in assessments) {
    final parsed = parseAssessmentTime(a);
    switch (parsed.kind) {
      case EventTimeKind.undated:
        continue;
      case EventTimeKind.dayDeadline:
      case EventTimeKind.timeTba:
      case EventTimeKind.allDay:
        allDay.add(DayAgendaAssessment._parsed(a, parsed));
      case EventTimeKind.timedBlock:
        timed.add(DayAgendaAssessment._parsed(a, parsed));
    }
  }

  for (final ev in customEvents) {
    final parsed = parseCustomEventTime(ev);
    switch (parsed.kind) {
      case EventTimeKind.undated:
        continue;
      case EventTimeKind.allDay:
      case EventTimeKind.timeTba:
      case EventTimeKind.dayDeadline:
        allDay.add(DayAgendaCustomEvent._parsed(ev, parsed));
      case EventTimeKind.timedBlock:
        timed.add(DayAgendaCustomEvent._parsed(ev, parsed));
    }
  }

  int allDayRank(EventTimeKind k) => switch (k) {
    EventTimeKind.dayDeadline => 0,
    EventTimeKind.timeTba => 1,
    EventTimeKind.allDay => 2,
    EventTimeKind.timedBlock => 3,
    EventTimeKind.undated => 4,
  };

  allDay.sort((a, b) {
    final rk = allDayRank(a.timeKind).compareTo(allDayRank(b.timeKind));
    if (rk != 0) return rk;
    final sa = a.startMinutes ?? 9999;
    final sb = b.startMinutes ?? 9999;
    if (sa != sb) return sa.compareTo(sb);
    return a.sortTitle.compareTo(b.sortTitle);
  });

  int timedKindRank(DayAgendaItem item) => switch (item) {
    DayAgendaAssessment() => 0,
    DayAgendaSession() => 1,
    DayAgendaCustomEvent() => 2,
  };

  timed.sort((a, b) {
    final sa = a.startMinutes ?? 0;
    final sb = b.startMinutes ?? 0;
    if (sa != sb) return sa.compareTo(sb);
    final ea = a.endMinutes ?? (sa + 60);
    final eb = b.endMinutes ?? (sb + 60);
    if (ea != eb) return ea.compareTo(eb);
    final kr = timedKindRank(a).compareTo(timedKindRank(b));
    if (kr != 0) return kr;
    return a.sortTitle.compareTo(b.sortTitle);
  });

  return DayAgenda(allDayAndDeadlines: allDay, timedItems: timed);
}
