import 'package:timezone/data/latest_10y.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../util/iso_date_fast.dart';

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
  static final Map<String, tz.Location?> _locationCache = {};
  static final RegExp _byDayRe = RegExp(r'BYDAY=([^;]+)', caseSensitive: false);

  static const Map<String, String> _windowsTzAliases = {
    'egypt standard time': 'Africa/Cairo', 'eastern standard time': 'America/New_York',
    'central standard time': 'America/Chicago', 'mountain standard time': 'America/Denver',
    'pacific standard time': 'America/Los_Angeles', 'gmt standard time': 'Europe/London',
    'greenwich standard time': 'UTC', 'utc': 'UTC',
    'central european standard time': 'Europe/Berlin', 'w. europe standard time': 'Europe/Berlin',
    'romance standard time': 'Europe/Paris', 'arab standard time': 'Asia/Riyadh',
    'arabic standard time': 'Asia/Baghdad', 'arabian standard time': 'Asia/Dubai',
    'turkey standard time': 'Europe/Istanbul', 'india standard time': 'Asia/Kolkata',
    'aus eastern standard time': 'Australia/Sydney', 'e. europe standard time': 'Europe/Bucharest',
    'gtb standard time': 'Europe/Athens', 'jordan standard time': 'Asia/Amman',
    'middle east standard time': 'Asia/Beirut',
  };

  static const Map<String, int> _byDayToWeekday = {
    'MO': DateTime.monday, 'TU': DateTime.tuesday, 'WE': DateTime.wednesday,
    'TH': DateTime.thursday, 'FR': DateTime.friday, 'SA': DateTime.saturday,
    'SU': DateTime.sunday,
  };

  static void ensureTimeZonesInitialized() {
    if (_tzInitialized) return;
    tz_data.initializeTimeZones();
    _tzInitialized = true;
  }

  /// Resolves a `TZID` parameter (IANA or Windows name) into a `tz.Location`.
  static tz.Location? resolveLocation(String? rawTzid) {
    if (rawTzid == null || rawTzid.isEmpty) return null;
    if (_locationCache.containsKey(rawTzid)) return _locationCache[rawTzid];
    final cleaned = rawTzid.trim().replaceAll('"', '');
    if (cleaned.isEmpty) {
      _locationCache[rawTzid] = null;
      return null;
    }
    ensureTimeZonesInitialized();
    final target = _windowsTzAliases[cleaned.toLowerCase()] ?? cleaned;
    tz.Location? loc;
    try {
      loc = tz.getLocation(target);
    } catch (_) {
      loc = null;
    }
    _locationCache[rawTzid] = loc;
    return loc;
  }

  static int _digits2(String s, int i) {
    final a = s.codeUnitAt(i) - 0x30;
    final b = s.codeUnitAt(i + 1) - 0x30;
    return (a < 0 || a > 9 || b < 0 || b > 9) ? -1 : a * 10 + b;
  }

  static int _digits4(String s, int i) {
    final hi = _digits2(s, i);
    final lo = _digits2(s, i + 2);
    return (hi < 0 || lo < 0) ? -1 : hi * 100 + lo;
  }

  /// Parses an ICS property value plus optional parameters (`VALUE=DATE`, `TZID=...`).
  static ParsedIcsDateTime? parseDateTime(
    String? rawValue, {
    Map<String, String> params = const {},
  }) {
    if (rawValue == null || rawValue.isEmpty) return null;
    final clean = rawValue.trim();
    final len = clean.length;
    if (len < 8) return null;
    final year = _digits4(clean, 0);
    final month = _digits2(clean, 4);
    final day = _digits2(clean, 6);
    if (year < 0 || month < 0 || day < 0) return null;

    final valueType = params['VALUE']?.toUpperCase();
    final tzid = params['TZID'];

    if (len == 8 || valueType == 'DATE') {
      return ParsedIcsDateTime(
        localDt: DateTime(year, month, day),
        isDateOnly: true,
        tzid: tzid,
      );
    }

    if (len < 13 || len > 16 || clean.codeUnitAt(8) != 0x54 /* T */) return null;
    final isUtc = clean.codeUnitAt(len - 1) == 0x5A /* Z */;
    final bodyLen = isUtc ? len - 1 : len;
    if (bodyLen != 13 && bodyLen != 15) return null;
    final hour = _digits2(clean, 9);
    final minute = _digits2(clean, 11);
    final second = bodyLen == 15 ? _digits2(clean, 13) : 0;
    if (hour < 0 || minute < 0 || second < 0) return null;

    if (isUtc) {
      return ParsedIcsDateTime(
        localDt: DateTime.utc(year, month, day, hour, minute, second).toLocal(),
        isDateOnly: false,
        tzid: 'UTC',
      );
    }

    final loc = resolveLocation(tzid);
    if (loc != null) {
      final zoned = tz.TZDateTime(loc, year, month, day, hour, minute, second);
      return ParsedIcsDateTime(
        localDt: DateTime.fromMillisecondsSinceEpoch(
          zoned.millisecondsSinceEpoch,
          isUtc: true,
        ).toLocal(),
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

  static DateTime _asWallUtc(DateTime d) {
    final l = d.isUtc ? d.toLocal() : d;
    return DateTime.utc(l.year, l.month, l.day, l.hour, l.minute, l.second);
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
    bool wallClockUtc = false,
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
    final hasEx = excludedDateIsos.isNotEmpty;
    if (freq != 'WEEKLY' && freq != 'DAILY') {
      return (hasEx && _isExcluded(start, excludedDateIsos)) ? const [] : [start];
    }

    final rawInterval = int.tryParse(parts['INTERVAL'] ?? '1') ?? 1;
    final interval = rawInterval < 1 ? 1 : rawInterval;
    final countLimit = int.tryParse(parts['COUNT'] ?? '');
    final untilParsed = parseDateTime(parts['UNTIL']);
    final startW = _asWallUtc(start);
    final winStartW = windowStart == null ? null : _asWallUtc(windowStart);
    final winEndW = _asWallUtc(windowEnd);
    final untilBoundW = untilParsed == null
        ? null
        : (untilParsed.isDateOnly
              ? DateTime.utc(untilParsed.localDt.year, untilParsed.localDt.month, untilParsed.localDt.day, 23, 59, 59)
              : _asWallUtc(untilParsed.localDt));
    final effectiveEnd = (untilBoundW != null && untilBoundW.isBefore(winEndW)) ? untilBoundW : winEndW;

    final byDays = <int>[];
    if (parts['BYDAY'] != null && parts['BYDAY']!.isNotEmpty) {
      for (final d in parts['BYDAY']!.split(',')) {
        final code = d.length >= 2 ? d.substring(d.length - 2) : d;
        final wd = _byDayToWeekday[code];
        if (wd != null && !byDays.contains(wd)) byDays.add(wd);
      }
      byDays.sort();
    }
    if (byDays.isEmpty && freq == 'WEEKLY') byDays.add(startW.weekday);

    final out = <DateTime>[];
    var generatedTotal = 0;
    DateTime emit(DateTime w) => wallClockUtc
        ? w
        : DateTime(w.year, w.month, w.day, w.hour, w.minute, w.second);

    if (freq == 'DAILY') {
      var cursor = startW;
      if (countLimit == null && winStartW != null && cursor.isBefore(winStartW)) {
        final daysDiff = winStartW.difference(cursor).inDays;
        final stepsToSkip = (daysDiff ~/ interval) * interval;
        if (stepsToSkip > 0) {
          cursor = DateTime.utc(cursor.year, cursor.month, cursor.day + stepsToSkip, cursor.hour, cursor.minute, cursor.second);
        }
      }
      var safetySteps = 0;
      while (!cursor.isAfter(effectiveEnd) && out.length < maxOccurrences && safetySteps < 2000) {
        safetySteps++;
        if (countLimit != null && generatedTotal >= countLimit) break;
        generatedTotal++;
        if (!(hasEx && _isExcluded(cursor, excludedDateIsos)) &&
            (winStartW == null || !cursor.isBefore(winStartW))) {
          out.add(emit(cursor));
        }
        cursor = DateTime.utc(cursor.year, cursor.month, cursor.day + interval, cursor.hour, cursor.minute, cursor.second);
      }
      return out;
    }

    // WEEKLY expansion in DST-free UTC wall-clock arithmetic, fast-forwarding
    // past pre-window years when `COUNT` is absent.
    var weekAnchor = DateTime.utc(
      startW.year, startW.month, startW.day - (startW.weekday - DateTime.monday),
      startW.hour, startW.minute, startW.second,
    );
    if (countLimit == null && winStartW != null) {
      final daysDiff = winStartW.difference(weekAnchor).inDays - 7;
      if (daysDiff > 0) {
        final stepDays = 7 * interval;
        final weeksToSkip = daysDiff ~/ stepDays;
        if (weeksToSkip > 0) {
          weekAnchor = DateTime.utc(
            weekAnchor.year, weekAnchor.month, weekAnchor.day + weeksToSkip * stepDays,
            startW.hour, startW.minute, startW.second,
          );
        }
      }
    }
    var safetyWeeks = 0;
    while (!weekAnchor.isAfter(effectiveEnd) && out.length < maxOccurrences && safetyWeeks < maxOccurrences) {
      safetyWeeks++;
      for (final wd in byDays) {
        final cand = DateTime.utc(
          weekAnchor.year, weekAnchor.month, weekAnchor.day + (wd - DateTime.monday),
          startW.hour, startW.minute, startW.second,
        );
        if (cand.isBefore(startW)) continue;
        if (cand.isAfter(effectiveEnd)) break;
        if (countLimit != null && generatedTotal >= countLimit) return out;
        generatedTotal++;
        if (!(hasEx && _isExcluded(cand, excludedDateIsos)) &&
            (winStartW == null || !cand.isBefore(winStartW))) {
          out.add(emit(cand));
          if (out.length >= maxOccurrences) return out;
        }
      }
      weekAnchor = DateTime.utc(
        weekAnchor.year, weekAnchor.month, weekAnchor.day + (7 * interval),
        startW.hour, startW.minute, startW.second,
      );
    }
    return out;
  }

  /// Extracts QuizRadar day indices (`0=Sunday..6=Saturday`) from a weekly
  /// `RRULE` for optional recurring class slot import (`UC-06.5`).
  static List<int> extractWeeklyDayIndices(String rrule, int fallbackWeekday) {
    final m = _byDayRe.firstMatch(rrule);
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
      excludedDateIsos.contains(formatIsoDateYmd(dt.year, dt.month, dt.day));
}
