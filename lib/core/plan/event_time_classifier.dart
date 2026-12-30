import '../models/models.dart';
import '../util/iso_date_fast.dart';

/// Canonical temporal classification for every Assessment and CustomCalendarEvent.
/// Ensures untimed, undated, and end-of-day submission deadlines render honestly
/// across Radar, Schedule, Courses, and Inspector without fabricating times or
/// stretching hourly grids to midnight.
enum EventTimeKind {
  /// Missing or invalid `dateIso` (`Date TBA`, `Unscheduled (N)` shelf).
  undated,

  /// Dated `CustomCalendarEvent` without a valid `startTime` (`All day`).
  allDay,

  /// Dated `Assessment` without a valid `startTime` (`Time TBA`).
  timeTba,

  /// Dated `Assessment` submission cutoff (`23:55–23:59` any type, or `00:00`
  /// on assignment / online quiz / lab without a valid `endTime > startTime`).
  dayDeadline,

  /// Dated item with a valid clock start time (and optional `endTime > startTime`).
  timedBlock,
}

typedef ParsedEventTime = ({
  EventTimeKind kind,
  int? startMinutes,
  int? endMinutes,
});

const _midnightCutoffTypes = <AssessmentType>{
  AssessmentType.assignment,
  AssessmentType.onlineQuiz,
  AssessmentType.labAssessment,
};

/// Strictly validates a calendar `YYYY-MM-DD` date string (rejects Feb 30, etc.).
bool isValidIsoDate(String? dateIso) => isValidStrictIsoDate(dateIso);

/// Strictly parses 24-hour `"HH:MM"` (`00:00`..`23:59`, 2-digit minutes).
/// Returns `null` for null, blank, or malformed strings so times are never
/// fabricated (`INV-01`).
int? parseStrictClockMinutes(String? hm) => parseClockMinutesStrict(hm);

/// Formats minutes since midnight as zero-padded 24-hour `"HH:MM"`.
String formatClockMinutes(int minutes) {
  final clamped = minutes.clamp(0, 23 * 60 + 59);
  return formatClockHm(clamped ~/ 60, clamped % 60);
}

/// Single-pass temporal parse & classification for an [Assessment].
ParsedEventTime parseAssessmentTime(Assessment a) {
  if (!isValidIsoDate(a.dateIso)) {
    return (kind: EventTimeKind.undated, startMinutes: null, endMinutes: null);
  }
  final startMin = parseStrictClockMinutes(a.startTime);
  if (startMin == null) {
    return (kind: EventTimeKind.timeTba, startMinutes: null, endMinutes: null);
  }
  final rawEnd = parseStrictClockMinutes(a.endTime);
  final validEnd = (rawEnd != null && rawEnd > startMin) ? rawEnd : null;
  if (validEnd != null) {
    return (
      kind: EventTimeKind.timedBlock,
      startMinutes: startMin,
      endMinutes: validEnd,
    );
  }
  if (startMin >= 1435) {
    return (
      kind: EventTimeKind.dayDeadline,
      startMinutes: startMin,
      endMinutes: null,
    );
  }
  if (startMin == 0 && _midnightCutoffTypes.contains(a.type)) {
    return (
      kind: EventTimeKind.dayDeadline,
      startMinutes: startMin,
      endMinutes: null,
    );
  }
  return (
    kind: EventTimeKind.timedBlock,
    startMinutes: startMin,
    endMinutes: null,
  );
}

/// Single-pass temporal parse & classification for a [CustomCalendarEvent].
ParsedEventTime parseCustomEventTime(CustomCalendarEvent ev) {
  if (!isValidIsoDate(ev.dateIso)) {
    return (kind: EventTimeKind.undated, startMinutes: null, endMinutes: null);
  }
  final startMin = parseStrictClockMinutes(ev.startTime);
  if (startMin == null) {
    return (kind: EventTimeKind.allDay, startMinutes: null, endMinutes: null);
  }
  final rawEnd = parseStrictClockMinutes(ev.endTime);
  final validEnd = (rawEnd != null && rawEnd > startMin) ? rawEnd : null;
  return (
    kind: EventTimeKind.timedBlock,
    startMinutes: startMin,
    endMinutes: validEnd,
  );
}

/// Deterministically classifies an [Assessment]'s temporal semantics.
EventTimeKind classifyAssessmentTime(Assessment a) =>
    parseAssessmentTime(a).kind;

/// Deterministically classifies a [CustomCalendarEvent]'s temporal semantics.
EventTimeKind classifyCustomEventTime(CustomCalendarEvent ev) =>
    parseCustomEventTime(ev).kind;

/// Formats a canonical honest time badge for an [Assessment]:
/// `Date TBA`, `Time TBA`, `Due 23:59`, `10:00–11:30`, or `10:00`.
String formatAssessmentTimeBadge(Assessment a) {
  final parsed = parseAssessmentTime(a);
  return switch (parsed.kind) {
    EventTimeKind.undated => 'Date TBA',
    EventTimeKind.timeTba => 'Time TBA',
    EventTimeKind.allDay => 'All day',
    EventTimeKind.dayDeadline => 'Due ${formatClockMinutes(parsed.startMinutes!)}',
    EventTimeKind.timedBlock => _formatParsedRange(parsed, a.startTime!),
  };
}

/// Formats a canonical honest time badge for a [CustomCalendarEvent]:
/// `Date TBA`, `All day`, `14:00–16:00`, or `14:00`.
String formatCustomEventTimeBadge(CustomCalendarEvent ev) {
  final parsed = parseCustomEventTime(ev);
  return switch (parsed.kind) {
    EventTimeKind.undated => 'Date TBA',
    EventTimeKind.allDay || EventTimeKind.timeTba => 'All day',
    EventTimeKind.dayDeadline => 'Due ${formatClockMinutes(parsed.startMinutes!)}',
    EventTimeKind.timedBlock => _formatParsedRange(parsed, ev.startTime!),
  };
}

String _formatParsedRange(ParsedEventTime parsed, String startRaw) {
  final startMin = parsed.startMinutes;
  if (startMin == null) return startRaw.trim();
  final startStr = formatClockMinutes(startMin);
  final endMin = parsed.endMinutes;
  if (endMin != null && endMin > startMin) {
    return '$startStr–${formatClockMinutes(endMin)}';
  }
  return startStr;
}
