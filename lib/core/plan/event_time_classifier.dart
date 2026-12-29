import '../models/models.dart';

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

const _midnightCutoffTypes = <AssessmentType>{
  AssessmentType.assignment,
  AssessmentType.onlineQuiz,
  AssessmentType.labAssessment,
};

final _isoDateRe = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

/// Strictly validates a calendar `YYYY-MM-DD` date string (rejects Feb 30, etc.).
bool isValidIsoDate(String? dateIso) {
  if (dateIso == null) return false;
  final match = _isoDateRe.firstMatch(dateIso.trim());
  if (match == null) return false;
  final y = int.tryParse(match.group(1)!);
  final m = int.tryParse(match.group(2)!);
  final d = int.tryParse(match.group(3)!);
  if (y == null || m == null || d == null || m < 1 || m > 12 || d < 1 || d > 31) {
    return false;
  }
  final dt = DateTime(y, m, d);
  return dt.year == y && dt.month == m && dt.day == d;
}

/// Strictly parses 24-hour `"HH:MM"` (`00:00`..`23:59`, 2-digit minutes).
/// Returns `null` for null, blank, or malformed strings so times are never
/// fabricated (`INV-01`).
int? parseStrictClockMinutes(String? hm) {
  if (hm == null) return null;
  final parts = hm.trim().split(':');
  if (parts.length != 2 || parts[1].length != 2) return null;
  final h = int.tryParse(parts[0]);
  final m = int.tryParse(parts[1]);
  if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) return null;
  return h * 60 + m;
}

/// Formats minutes since midnight as zero-padded 24-hour `"HH:MM"`.
String formatClockMinutes(int minutes) {
  final clamped = minutes.clamp(0, 23 * 60 + 59);
  final h = (clamped ~/ 60).toString().padLeft(2, '0');
  final m = (clamped % 60).toString().padLeft(2, '0');
  return '$h:$m';
}

/// Deterministically classifies an [Assessment]'s temporal semantics.
EventTimeKind classifyAssessmentTime(Assessment a) {
  if (!isValidIsoDate(a.dateIso)) return EventTimeKind.undated;
  final startMin = parseStrictClockMinutes(a.startTime);
  if (startMin == null) return EventTimeKind.timeTba;
  final endMin = parseStrictClockMinutes(a.endTime);
  if (endMin != null && endMin > startMin) return EventTimeKind.timedBlock;
  if (startMin >= 1435) return EventTimeKind.dayDeadline; // 23:55–23:59
  if (startMin == 0 && _midnightCutoffTypes.contains(a.type)) {
    return EventTimeKind.dayDeadline;
  }
  return EventTimeKind.timedBlock;
}

/// Deterministically classifies a [CustomCalendarEvent]'s temporal semantics.
EventTimeKind classifyCustomEventTime(CustomCalendarEvent ev) {
  if (!isValidIsoDate(ev.dateIso)) return EventTimeKind.undated;
  final startMin = parseStrictClockMinutes(ev.startTime);
  if (startMin == null) return EventTimeKind.allDay;
  return EventTimeKind.timedBlock;
}

/// Formats a canonical honest time badge for an [Assessment]:
/// `Date TBA`, `Time TBA`, `Due 23:59`, `10:00–11:30`, or `10:00`.
String formatAssessmentTimeBadge(Assessment a) {
  final kind = classifyAssessmentTime(a);
  return switch (kind) {
    EventTimeKind.undated => 'Date TBA',
    EventTimeKind.timeTba => 'Time TBA',
    EventTimeKind.allDay => 'All day',
    EventTimeKind.dayDeadline =>
      'Due ${formatClockMinutes(parseStrictClockMinutes(a.startTime)!)}',
    EventTimeKind.timedBlock => _formatTimedRange(a.startTime!, a.endTime),
  };
}

/// Formats a canonical honest time badge for a [CustomCalendarEvent]:
/// `Date TBA`, `All day`, `14:00–16:00`, or `14:00`.
String formatCustomEventTimeBadge(CustomCalendarEvent ev) {
  final kind = classifyCustomEventTime(ev);
  return switch (kind) {
    EventTimeKind.undated => 'Date TBA',
    EventTimeKind.allDay || EventTimeKind.timeTba => 'All day',
    EventTimeKind.dayDeadline =>
      'Due ${formatClockMinutes(parseStrictClockMinutes(ev.startTime)!)}',
    EventTimeKind.timedBlock => _formatTimedRange(ev.startTime!, ev.endTime),
  };
}

String _formatTimedRange(String startRaw, String? endRaw) {
  final startMin = parseStrictClockMinutes(startRaw);
  if (startMin == null) return startRaw.trim();
  final startStr = formatClockMinutes(startMin);
  final endMin = parseStrictClockMinutes(endRaw);
  if (endMin != null && endMin > startMin) {
    return '$startStr–${formatClockMinutes(endMin)}';
  }
  return startStr;
}
