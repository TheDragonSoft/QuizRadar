import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

/// Parsed RFC 5545 date/time value preserving all-day honesty (`VALUE=DATE`).
class ParsedIcsDateTime {
  const ParsedIcsDateTime({
    required this.localDt,
    required this.isDateOnly,
    this.tzid,
  });

  final DateTime localDt;
  final bool isDateOnly;
  final String? tzid;
}

/// RFC 5545 `TZID` / Windows-timezone DST resolver and bounded `RRULE` expander
/// (`UC-06.4`–`06.6`). Pure Dart — zero Flutter imports.
class IcsTimezoneRrule {
  static bool _tzInitialized = false;
  static const int maxOccurrences = 500;

  static const Map<String, String> _windowsTzAliases = {
    'egypt standard time': 'Africa/Cairo',
    'eastern standard time': 'America/New_York',
    'central standard time': 'America/Chicago',
    'mountain standard time': 'America/Denver',
    'pacific standard time': 'America/Los_Angeles',
    'gmt standard time': 'Europe/London',
    'greenwich standard time': 'UTC',
    'utc': 'UTC',
    'central european standard time': 'Europe/Berlin',
    'w. europe standard time': 'Europe/Berlin',
    'romance standard time': 'Europe/Paris',
    'arab standard time': 'Asia/Riyadh',
    'arabic standard time': 'Asia/Baghdad',
    'arabian standard time': 'Asia/Dubai',
    'turkey standard time': 'Europe/Istanbul',
    'india standard time': 'Asia/Kolkata',
    'aus eastern standard time': 'Australia/Sydney',
    'e. europe standard time': 'Europe/Bucharest',
    'gtb standard time': 'Europe/Athens',
    'jordan standard time': 'Asia/Amman',
    'middle east standard time': 'Asia/Beirut',
  };

  static const Map<String, int> _byDayToWeekday = {
    'MO': DateTime.monday,
    'TU': DateTime.tuesday,
    'WE': DateTime.wednesday,
    'TH': DateTime.thursday,
    'FR': DateTime.friday,
    'SA': DateTime.saturday,
    'SU': DateTime.sunday,
  };

  static void ensureTimeZonesInitialized() {
    if (_tzInitialized) return;
    tz_data.initializeTimeZones();
    _tzInitialized = true;
  }

  /// Resolves a `TZID` parameter (IANA or Windows name) into a `tz.Location`.
  static tz.Location? resolveLocation(String? rawTzid) {
    if (rawTzid == null || rawTzid.trim().isEmpty) return null;
    ensureTimeZonesInitialized();
    final cleaned = rawTzid.trim().replaceAll('"', '');
    final alias = _windowsTzAliases[cleaned.toLowerCase()];
    final target = alias ?? cleaned;
    try {
      return tz.getLocation(target);
    } catch (_) {
      return null;
    }
  }

  /// Parses an ICS property value plus optional parameters (`VALUE=DATE`, `TZID=...`).
  static ParsedIcsDateTime? parseDateTime(
    String? rawValue, {
    Map<String, String> params = const {},
  }) {
    if (rawValue == null || rawValue.trim().isEmpty) return null;
    final clean = rawValue.trim();
    final valueType = params['VALUE']?.toUpperCase();
    final tzid = params['TZID'];

    final dateOnly = RegExp(r'^(\d{4})(\d{2})(\d{2})$').firstMatch(clean);
    if (dateOnly != null || valueType == 'DATE') {
      final m = dateOnly ?? RegExp(r'^(\d{4})(\d{2})(\d{2})').firstMatch(clean);
      if (m == null) return null;
      return ParsedIcsDateTime(
        localDt: DateTime(
          int.parse(m.group(1)!),
          int.parse(m.group(2)!),
          int.parse(m.group(3)!),
        ),
        isDateOnly: true,
        tzid: tzid,
      );
    }

    final dtMatch = RegExp(
      r'^(\d{4})(\d{2})(\d{2})T(\d{2})(\d{2})(\d{2})?(Z)?$',
    ).firstMatch(clean);
    if (dtMatch == null) return null;

    final year = int.parse(dtMatch.group(1)!);
    final month = int.parse(dtMatch.group(2)!);
    final day = int.parse(dtMatch.group(3)!);
    final hour = int.parse(dtMatch.group(4)!);
    final minute = int.parse(dtMatch.group(5)!);
    final second = int.tryParse(dtMatch.group(6) ?? '') ?? 0;
    final isUtc = dtMatch.group(7) == 'Z';

    if (isUtc) {
      final local = DateTime.utc(
        year,
        month,
        day,
        hour,
        minute,
        second,
      ).toLocal();
      return ParsedIcsDateTime(localDt: local, isDateOnly: false, tzid: 'UTC');
    }

    final loc = resolveLocation(tzid);
    if (loc != null) {
      final zoned = tz.TZDateTime(loc, year, month, day, hour, minute, second);
      return ParsedIcsDateTime(
        localDt: DateTime.fromMillisecondsSinceEpoch(zoned.millisecondsSinceEpoch, isUtc: true).toLocal(),
        isDateOnly: false,
        tzid: loc.name,
      );
    }

    return ParsedIcsDateTime(
      localDt: DateTime(year, month, day, hour, minute, second),
      isDateOnly: false,
      tzid: tzid,
    );
  }

  /// Expands bounded `RRULE` occurrences (`FREQ=WEEKLY` or `DAILY`, `INTERVAL >= 1`,
  /// `BYDAY`, `COUNT`, `UNTIL`, and `EXDATE` exclusions) capped at [maxOccurrences]
  /// and [windowEnd] so malformed feeds can never loop infinitely.
  static List<DateTime> expandRrule({
    required DateTime start,
    required String rrule,
    required DateTime windowEnd,
    DateTime? windowStart,
    Set<String> excludedDateIsos = const {},
  }) {
    final parts = <String, String>{};
    for (final token in rrule.split(';')) {
      final eq = token.indexOf('=');
      if (eq <= 0) continue;
      parts[token.substring(0, eq).trim().toUpperCase()] = token
          .substring(eq + 1)
          .trim()
          .toUpperCase();
    }

    final freq = parts['FREQ'];
    if (freq != 'WEEKLY' && freq != 'DAILY') {
      return excludedDateIsos.contains(_isoDate(start)) ? const [] : [start];
    }

    final rawInterval = int.tryParse(parts['INTERVAL'] ?? '1') ?? 1;
    final interval = rawInterval < 1 ? 1 : rawInterval;
    final countLimit = int.tryParse(parts['COUNT'] ?? '');
    final untilParsed = parseDateTime(parts['UNTIL']);
    final untilBound = untilParsed == null ? null : (untilParsed.isDateOnly
        ? DateTime(untilParsed.localDt.year, untilParsed.localDt.month, untilParsed.localDt.day, 23, 59, 59)
        : untilParsed.localDt);
    final effectiveEnd = (untilBound != null && untilBound.isBefore(windowEnd)) ? untilBound : windowEnd;

    final byDays = <int>[];
    if (parts['BYDAY'] != null && parts['BYDAY']!.isNotEmpty) {
      for (final d in parts['BYDAY']!.split(',')) {
        final code = d.length >= 2 ? d.substring(d.length - 2) : d;
        final wd = _byDayToWeekday[code];
        if (wd != null && !byDays.contains(wd)) byDays.add(wd);
      }
      byDays.sort();
    }
    if (byDays.isEmpty && freq == 'WEEKLY') byDays.add(start.weekday);

    final out = <DateTime>[];
    var generatedTotal = 0;

    if (freq == 'DAILY') {
      var cursor = start;
      if (countLimit == null && windowStart != null && cursor.isBefore(windowStart)) {
        final daysDiff = windowStart.difference(cursor).inDays;
        final stepsToSkip = (daysDiff ~/ interval) * interval;
        if (stepsToSkip > 0) {
          cursor = DateTime(
            cursor.year,
            cursor.month,
            cursor.day + stepsToSkip,
            cursor.hour,
            cursor.minute,
            cursor.second,
          );
        }
      }
      var safetySteps = 0;
      while (!cursor.isAfter(effectiveEnd) &&
          out.length < maxOccurrences &&
          safetySteps < 2000) {
        safetySteps++;
        if (countLimit != null && generatedTotal >= countLimit) break;
        generatedTotal++;
        if (!_isExcluded(cursor, excludedDateIsos) &&
            (windowStart == null || !cursor.isBefore(windowStart))) {
          out.add(cursor);
        }
        cursor = DateTime(
          cursor.year,
          cursor.month,
          cursor.day + interval,
          cursor.hour,
          cursor.minute,
          cursor.second,
        );
      }
      return out;
    }

    // WEEKLY expansion: walk week-by-week by `interval`
    var weekAnchor = DateTime(
      start.year,
      start.month,
      start.day - (start.weekday - DateTime.monday),
      start.hour,
      start.minute,
      start.second,
    );
    var safetyWeeks = 0;
    while (!weekAnchor.isAfter(effectiveEnd) &&
        out.length < maxOccurrences &&
        safetyWeeks < maxOccurrences) {
      safetyWeeks++;
      for (final wd in byDays) {
        final cand = DateTime(
          weekAnchor.year,
          weekAnchor.month,
          weekAnchor.day + (wd - DateTime.monday),
          start.hour,
          start.minute,
          start.second,
        );
        if (cand.isBefore(start)) continue;
        if (cand.isAfter(effectiveEnd)) break;
        if (countLimit != null && generatedTotal >= countLimit) return out;
        generatedTotal++;
        if (!_isExcluded(cand, excludedDateIsos) &&
            (windowStart == null || !cand.isBefore(windowStart))) {
          out.add(cand);
          if (out.length >= maxOccurrences) return out;
        }
      }
      weekAnchor = DateTime(
        weekAnchor.year,
        weekAnchor.month,
        weekAnchor.day + (7 * interval),
        start.hour,
        start.minute,
        start.second,
      );
    }
    return out;
  }

  /// Extracts QuizRadar day indices (`0=Sunday..6=Saturday`) from a weekly
  /// `RRULE` for optional recurring class slot import (`UC-06.5`).
  static List<int> extractWeeklyDayIndices(String rrule, int fallbackWeekday) {
    final m = RegExp(r'BYDAY=([^;]+)', caseSensitive: false).firstMatch(rrule);
    if (m == null) return [fallbackWeekday % 7];
    final days = <int>[];
    for (final token in m.group(1)!.toUpperCase().split(',')) {
      final code = token.length >= 2 ? token.substring(token.length - 2) : token;
      final wd = _byDayToWeekday[code];
      if (wd != null) {
        final idx = wd % 7;
        if (!days.contains(idx)) days.add(idx);
      }
    }
    return days.isEmpty ? [fallbackWeekday % 7] : days;
  }

  static bool _isExcluded(DateTime dt, Set<String> excludedDateIsos) =>
      excludedDateIsos.contains(_isoDate(dt));

  static String _isoDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}
