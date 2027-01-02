// Zero-dependency fast ASCII/ISO-8601 date, clock, and course-code helpers.
// Eliminates RegExp and `DateTime.tryParse` allocations on hot paths while
// strictly enforcing calendar validity (e.g., rejecting Feb 30).

final RegExp _normCourseCodeUnicodeRe = RegExp(r'[\s\-_]+');

/// Returns true iff ([y], [m], [d]) is a valid Gregorian calendar date.
bool isValidCivilDate(int y, int m, int d) {
  if (m < 1 || m > 12 || d < 1 || d > 31) return false;
  if (m == 2) {
    final leap = y % 4 == 0 && (y % 100 != 0 || y % 400 == 0);
    return d <= (leap ? 29 : 28);
  }
  if (m == 4 || m == 6 || m == 9 || m == 11) return d <= 30;
  return true;
}

/// Exact days since Unix epoch (`1970-01-01` == 0) via Howard Hinnant's
/// civil-from-days formula. Zero allocations, DST-free.
int daysFromCivil(int y, int m, int d) {
  if (m <= 2) y -= 1;
  final era = (y >= 0 ? y : y - 399) ~/ 400;
  final yoe = y - era * 400;
  final doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) ~/ 5 + d - 1;
  final doe = yoe * 365 + yoe ~/ 4 - yoe ~/ 100 + doy;
  return era * 146097 + doe - 719468;
}

int _twoDigits(String s, int offset) {
  final a = s.codeUnitAt(offset) - 0x30;
  final b = s.codeUnitAt(offset + 1) - 0x30;
  if (a < 0 || a > 9 || b < 0 || b > 9) return -1;
  return a * 10 + b;
}

int _fourDigits(String s, int offset) {
  final a = s.codeUnitAt(offset) - 0x30;
  final b = s.codeUnitAt(offset + 1) - 0x30;
  final c = s.codeUnitAt(offset + 2) - 0x30;
  final d = s.codeUnitAt(offset + 3) - 0x30;
  if (a < 0 || a > 9 || b < 0 || b > 9 || c < 0 || c > 9 || d < 0 || d > 9) {
    return -1;
  }
  return a * 1000 + b * 100 + c * 10 + d;
}

({int y, int m, int d})? _parseYmdAt(String s, int start) {
  if (s.codeUnitAt(start + 4) != 0x2D || s.codeUnitAt(start + 7) != 0x2D) {
    return null;
  }
  final y = _fourDigits(s, start);
  final m = _twoDigits(s, start + 5);
  final d = _twoDigits(s, start + 8);
  if (y < 0 || m < 0 || d < 0 || !isValidCivilDate(y, m, d)) return null;
  return (y: y, m: m, d: d);
}

({int start, int end}) _trimBounds(String s) {
  var start = 0;
  var end = s.length;
  while (start < end && s.codeUnitAt(start) <= 0x20) {
    start++;
  }
  while (end > start && s.codeUnitAt(end - 1) <= 0x20) {
    end--;
  }
  return (start: start, end: end);
}

/// Parses an exact `YYYY-MM-DD` string (ignoring surrounding ASCII whitespace)
/// into Unix epoch days with zero object allocations, or `null` if invalid.
int? parseIsoDateDays(String? raw) {
  if (raw == null) return null;
  final b = _trimBounds(raw);
  if (b.end - b.start != 10) return null;
  final parts = _parseYmdAt(raw, b.start);
  if (parts == null) return null;
  return daysFromCivil(parts.y, parts.m, parts.d);
}

/// Strictly validates an exact `YYYY-MM-DD` calendar date string.
bool isValidStrictIsoDate(String? raw) {
  if (raw == null) return false;
  final b = _trimBounds(raw);
  if (b.end - b.start != 10) return false;
  return _parseYmdAt(raw, b.start) != null;
}

/// Strictly parses an exact `YYYY-MM-DD` date string into UTC midnight.
DateTime? parseStrictIsoDateUtc(String raw) {
  final b = _trimBounds(raw);
  if (b.end - b.start != 10) return null;
  final parts = _parseYmdAt(raw, b.start);
  if (parts == null) return null;
  return DateTime.utc(parts.y, parts.m, parts.d);
}

/// Parses a leading `YYYY-MM-DD` prefix (after trimming) into local midnight.
DateTime? parseIsoDatePrefixLocal(String? raw) {
  if (raw == null) return null;
  final b = _trimBounds(raw);
  if (b.end - b.start < 10) return null;
  final parts = _parseYmdAt(raw, b.start);
  if (parts == null) return null;
  return DateTime(parts.y, parts.m, parts.d);
}

/// Strictly parses 24-hour `"H:MM"` or `"HH:MM"` (`00:00`..`23:59`, 2-digit
/// minutes) with zero allocations. Returns `null` if invalid.
int? parseClockMinutesStrict(String? hm) {
  if (hm == null) return null;
  final b = _trimBounds(hm);
  final len = b.end - b.start;
  if (len != 4 && len != 5) return null;
  final colon = b.end - 3;
  if (hm.codeUnitAt(colon) != 0x3A /* : */) return null;
  final m1 = hm.codeUnitAt(colon + 1) - 0x30;
  final m2 = hm.codeUnitAt(colon + 2) - 0x30;
  if (m1 < 0 || m1 > 5 || m2 < 0 || m2 > 9) return null;
  final int h;
  if (len == 5) {
    final h1 = hm.codeUnitAt(b.start) - 0x30;
    final h2 = hm.codeUnitAt(b.start + 1) - 0x30;
    if (h1 < 0 || h1 > 2 || h2 < 0 || h2 > 9) return null;
    h = h1 * 10 + h2;
    if (h > 23) return null;
  } else {
    h = hm.codeUnitAt(b.start) - 0x30;
    if (h < 0 || h > 9) return null;
  }
  return h * 60 + m1 * 10 + m2;
}

/// Fast `YYYY-MM-DD` formatter avoiding multiple `padLeft` calls.
String formatIsoDateYmd(int y, int m, int d) {
  final ms = m < 10 ? '0$m' : '$m';
  final ds = d < 10 ? '0$d' : '$d';
  if (y >= 1000 && y <= 9999) return '$y-$ms-$ds';
  return '${y.toString().padLeft(4, '0')}-$ms-$ds';
}

/// Fast `HH:MM` formatter avoiding `padLeft` allocations.
String formatClockHm(int h, int m) {
  final hs = h < 10 ? '0$h' : '$h';
  final ms = m < 10 ? '0$m' : '$m';
  return '$hs:$ms';
}

/// Zero-regex fast course code normalizer (`toUpperCase` + strip `[\s\-_]+`).
/// Returns [s] with zero allocations when already normalized ASCII.
String normalizeCourseCodeFast(String s) {
  final len = s.length;
  if (len == 0) return '';
  var needsChange = false;
  for (var i = 0; i < len; i++) {
    final c = s.codeUnitAt(i);
    if (c > 0x7F) {
      return s.toUpperCase().replaceAll(_normCourseCodeUnicodeRe, '');
    }
    if ((c >= 0x61 && c <= 0x7A) ||
        c <= 0x20 ||
        c == 0x2D /* - */ ||
        c == 0x5F /* _ */) {
      needsChange = true;
    }
  }
  if (!needsChange) return s;
  final out = List<int>.filled(len, 0);
  var j = 0;
  for (var i = 0; i < len; i++) {
    final c = s.codeUnitAt(i);
    if (c <= 0x20 || c == 0x2D || c == 0x5F) continue;
    out[j++] = (c >= 0x61 && c <= 0x7A) ? c - 32 : c;
  }
  return String.fromCharCodes(out, 0, j);
}
