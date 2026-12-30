import '../models/models.dart';
import '../util/iso_date_fast.dart';

/// Cell-level token parser for timetable OCR lines (`UC-07.1`, `UC-07.3`).
/// Normalizes obvious OCR digit/letter confusions strictly within validated
/// time/course/room contexts and reports when fuzzy repair occurred.
class OcrCellParser {
  static final _courseCodeRe = RegExp(r'\b([A-Za-z]{2,5}\s?\d{2,4}[A-Za-z]?)\b');
  static final _noisyCourseCodeRe = RegExp(r'\b([A-Za-z]{2,4}[0-9SOIl]{3,4})\b');
  static final _strictCourseRe = RegExp(r'^[A-Z]{2,5}\d{3,4}[A-Z]?$');
  static final _noisyCoursePartsRe = RegExp(r'^([A-Z]{2,4})([0-9SOIL]{3,4})$');

  static final _toFixRe = RegExp(r'(\d{1,2}[:.]\d{2})\s*[tT][0oO]\s*(\d{2,4})');
  static final _spacedTimeFixRe = RegExp(r'\b([012Il])\s+([0-9SO])([:.])([0-5O][0-9O])\b');
  static final _ocrTimeFixRe = RegExp(r'\b([012IlO])([0-9SO])([:.])([0-5O][0-9O])\b');
  static final _spaceTimeLeftRe = RegExp(r'\b([012]\d)\s([0-5]\d)(?=\s*(?:to|[-–—]))', caseSensitive: false);
  static final _spaceTimeRightRe = RegExp(r'(?:to|[-–—])\s*([012]\d)\s([0-5]\d)\b', caseSensitive: false);
  static final _hourMRe = RegExp(r'\b(0[7-9]|1[0-9]|2[0-3])m\b');
  static final _rangeRe = RegExp(
    r'\b(\d{1,2}[:.]\d{2}|\d{4})\s*(?:to|[-–—]|إلى|الى)\s*(\d{1,2}[:.]\d{2}|\d{4})\b',
    caseSensitive: false,
  );
  static final _pairRe = RegExp(r'\b(\d{1,2}[:.]\d{2})\s+(\d{1,2}[:.]\d{2}|\d{4})\b');

  static final _roomTimeRangeRe = RegExp(
    r'\b(\d{1,2}[:.]\d{2}|\d{4}|\d{2}\s\d{2})\s*(?:to|[-–—]|إلى|الى)\s*(\d{1,2}[:.]\d{2}|\d{4}|\d\s+[0-9SO][:.][0-5O][0-9O]|[012Il][0-9SO][:.][0-5O][0-9O])\b',
    caseSensitive: false,
  );
  static final _roomTimeToRe = RegExp(r'\b\d{1,2}[:.]\d{2}[tT][0oO]\d{4}\b');
  static final _roomTimePairRe = RegExp(r'\b\d{1,2}[:.]\d{2}\s+\d{4}\b');
  static final _roomSpacedRe = RegExp(r'\b([A-Z0]\d{3})\s+([OB0])\b');
  static final _roomMergedRe = RegExp(r'\b([A-Z0]\d{3})([OB0])\b');
  static final _roomSplitOneRe = RegExp(r'\b([A-Z])[Il1]\s+(\d{2})([OB0])\b');
  static final _roomPlainRe = RegExp(r'\b([A-Z]\d{3}[A-Z]?)\b');

  static final _labWordRe = RegExp(r'\blab\b');
  static final _weekARe = RegExp(r'\b(week\s*a|odd\s*weeks?)\b');
  static final _weekBRe = RegExp(r'\b(week\s*b|even\s*weeks?)\b');
  static final _weekTrailRe = RegExp(r'week\s+[ab]\s*$', caseSensitive: false);

  static String _fixClockMatch(Match m) =>
      '${_fixTimeDigit(m.group(1)!)}${_fixTimeDigit(m.group(2)!)}:'
      '${_fixTimeDigit(m.group(4)![0])}${_fixTimeDigit(m.group(4)![1])}';

  static ({String start, String end, bool normalized})? _matchRange(
    RegExp re,
    String text,
    bool normalized,
  ) {
    final m = re.firstMatch(text);
    if (m == null) return null;
    final a = _parseClockToken(m.group(1)!);
    final b = _parseClockToken(m.group(2)!);
    return (a != null && b != null && b.mins > a.mins)
        ? (start: a.text, end: b.text, normalized: normalized)
        : null;
  }

  /// Extracts a validated 24-hour `(start, end)` time range and whether OCR
  /// digit repair was required.
  static ({String start, String end, bool normalized})? extractTimeRange(String row) {
    final original = _convertArabicDigits(row);
    // Fast path for clean rows: skip the 6 fuzzy OCR repair passes.
    final direct = _matchRange(_rangeRe, original, false);
    if (direct != null) return direct;

    final s = original
        .replaceAllMapped(_toFixRe, (m) => '${m.group(1)} to ${m.group(2)}')
        .replaceAllMapped(_spacedTimeFixRe, _fixClockMatch)
        .replaceAllMapped(_ocrTimeFixRe, _fixClockMatch)
        .replaceAllMapped(_spaceTimeLeftRe, (m) => '${m.group(1)}:${m.group(2)}')
        .replaceAllMapped(_spaceTimeRightRe, (m) => 'to ${m.group(1)}:${m.group(2)}')
        .replaceAllMapped(_hourMRe, (m) => '${m.group(1)}:00');

    final fuzzyChanged = s != original;
    return _matchRange(_rangeRe, s, fuzzyChanged) ??
        _matchRange(_pairRe, s, fuzzyChanged);
  }

  /// Extracts a course code and whether 1-character OCR fuzzy matching was used.
  static ({String courseId, bool fuzzy})? extractCourseId(
    String row,
    Iterable<String> knownCourseIds,
  ) {
    final known = knownCourseIds is Set<String>
        ? knownCourseIds
        : knownCourseIds.toSet();
    final hasKnown = known.isNotEmpty;
    String? firstStrictFallback;
    for (final m in _courseCodeRe.allMatches(row)) {
      final norm = m.group(1)!.replaceAll(' ', '').toUpperCase();
      if (hasKnown && known.contains(norm)) return (courseId: norm, fuzzy: false);
      if (firstStrictFallback == null && _strictCourseRe.hasMatch(norm)) {
        if (!hasKnown) return (courseId: norm, fuzzy: false);
        firstStrictFallback = norm;
      }
    }
    if (hasKnown) {
      for (final m in _noisyCourseCodeRe.allMatches(row)) {
        final raw = m.group(1)!.toUpperCase();
        final fixed = _normalizeCourseDigits(raw);
        if (known.contains(fixed)) return (courseId: fixed, fuzzy: true);
        for (final k in known) {
          if (k.length == raw.length && _hamming(k, raw) <= 1) {
            return (courseId: k, fuzzy: true);
          }
        }
      }
    }
    if (firstStrictFallback != null) {
      return (courseId: firstStrictFallback, fuzzy: false);
    }
    return null;
  }

  static bool _mightContainRoomCode(String s) {
    final len = s.length;
    for (var i = 0; i + 3 < len; i++) {
      final c = s.codeUnitAt(i);
      final isUpper = c >= 0x41 && c <= 0x5A;
      if (!isUpper && c != 0x30) continue;
      final c1 = s.codeUnitAt(i + 1), c2 = s.codeUnitAt(i + 2), c3 = s.codeUnitAt(i + 3);
      if (c1 >= 0x30 && c1 <= 0x39 && c2 >= 0x30 && c2 <= 0x39 && c3 >= 0x30 && c3 <= 0x39) return true;
      if (isUpper && (c1 == 0x49 || c1 == 0x6C || c1 == 0x31) && c2 <= 0x20) return true;
    }
    return false;
  }

  static String? extractRoom(String row, String? courseId) {
    var withoutCourse = _convertArabicDigits(row);
    if (courseId != null && courseId.isNotEmpty) {
      withoutCourse = _stripIgnoreCase(withoutCourse, courseId);
    }
    if (!_mightContainRoomCode(withoutCourse)) return null;
    withoutCourse = withoutCourse.replaceAll(_roomTimeRangeRe, ' ');
    if (withoutCourse.contains('t') || withoutCourse.contains('T')) {
      withoutCourse = withoutCourse.replaceAll(_roomTimeToRe, ' ');
    }
    if (withoutCourse.contains(':') || withoutCourse.contains('.')) {
      withoutCourse = withoutCourse.replaceAll(_roomTimePairRe, ' ');
    }

    final codeMatch = _roomSpacedRe.firstMatch(withoutCourse) ??
        _roomMergedRe.firstMatch(withoutCourse);
    if (codeMatch != null) {
      var code = codeMatch.group(1)!;
      if (code.startsWith('0')) code = 'D${code.substring(1)}';
      final suffix = codeMatch.group(2) == '0' ? 'O' : codeMatch.group(2)!;
      return '$code $suffix';
    }
    final splitOne = _roomSplitOneRe.firstMatch(withoutCourse);
    if (splitOne != null) {
      final suffix = splitOne.group(3) == '0' ? 'O' : splitOne.group(3)!;
      return '${splitOne.group(1)!}1${splitOne.group(2)!} $suffix';
    }
    return _roomPlainRe.firstMatch(withoutCourse)?.group(1);
  }

  static String _stripIgnoreCase(String text, String needle) {
    final upperText = text.toUpperCase();
    final upperNeedle = needle.toUpperCase();
    var idx = upperText.indexOf(upperNeedle);
    if (idx < 0) return text;
    final buf = StringBuffer();
    var start = 0;
    final nLen = upperNeedle.length;
    while (idx >= 0) {
      buf
        ..write(text.substring(start, idx))
        ..write(' ');
      start = idx + nLen;
      idx = upperText.indexOf(upperNeedle, start);
    }
    buf.write(text.substring(start));
    return buf.toString();
  }

  static String? detectType(String row) {
    final lower = row.toLowerCase();
    if (lower.contains('tutorial') || lower.contains('tut') || row.contains('سكشن')) {
      return 'Tutorial';
    }
    if (_labWordRe.hasMatch(lower) || row.contains('معمل')) return 'Lab';
    if (lower.contains('lect') || lower.contains('lec') || row.contains('محاضرة')) {
      return 'Lecture';
    }
    if (lower.contains('section') || lower.contains('sec')) return 'Section';
    return null;
  }

  static WeekParity detectWeekParity(String row) {
    final lower = row.toLowerCase();
    if (!lower.contains('week')) return WeekParity.every;
    if (_weekARe.hasMatch(lower)) return WeekParity.weekA;
    if (_weekBRe.hasMatch(lower)) return WeekParity.weekB;
    return WeekParity.every;
  }

  static String? extractGroup(String row) {
    var end = row.length;
    while (end > 0 && row.codeUnitAt(end - 1) <= 0x20) {
      end--;
    }
    if (end < 2) return null;
    final last = row.codeUnitAt(end - 1);
    final isAlpha = (last >= 0x41 && last <= 0x5A) || (last >= 0x61 && last <= 0x7A);
    if (!isAlpha || row.codeUnitAt(end - 2) > 0x20) return null;
    final letter = String.fromCharCode(last >= 0x61 ? last - 32 : last);
    // Avoid capturing trailing `A`/`B` from `Week A` / `Week B` as a section group.
    if ((letter == 'A' || letter == 'B') && _weekTrailRe.hasMatch(row)) {
      return null;
    }
    return letter;
  }

  static String? pickBetterRoom(String? a, String? b) {
    if (a == null || a.isEmpty) return b;
    if (b == null || b.isEmpty) return a;
    if (!a.contains(' ') && b.contains(' ')) return b;
    return a;
  }

  static String _fixTimeDigit(String ch) => switch (ch) {
    'I' || 'l' => '1',
    'S' => '5',
    'O' => '0',
    _ => ch,
  };

  static String _convertArabicDigits(String input) {
    final len = input.length;
    var hasAr = false;
    for (var i = 0; i < len; i++) {
      final c = input.codeUnitAt(i);
      if (c >= 0x0660 && c <= 0x0669) { hasAr = true; break; }
    }
    if (!hasAr) return input;
    final out = List<int>.filled(len, 0);
    for (var i = 0; i < len; i++) {
      final c = input.codeUnitAt(i);
      out[i] = (c >= 0x0660 && c <= 0x0669) ? (0x30 + (c - 0x0660)) : c;
    }
    return String.fromCharCodes(out);
  }

  static ({String text, int mins})? _parseClockToken(String raw) {
    final clean = raw.trim();
    final len = clean.length;
    if (len == 4) {
      final c0 = clean.codeUnitAt(0) - 0x30;
      final c1 = clean.codeUnitAt(1);
      final m1 = clean.codeUnitAt(2) - 0x30;
      final m2 = clean.codeUnitAt(3) - 0x30;
      if (m1 < 0 || m1 > 5 || m2 < 0 || m2 > 9) return null;
      final min = m1 * 10 + m2;
      if (c1 == 0x3A || c1 == 0x2E) {
        return (c0 >= 0 && c0 <= 9) ? (text: formatClockHm(c0, min), mins: c0 * 60 + min) : null;
      }
      final h2 = c1 - 0x30;
      if (c0 < 0 || c0 > 9 || h2 < 0 || h2 > 9) return null;
      final h = c0 * 10 + h2;
      return (h >= 6 && h <= 23) ? (text: formatClockHm(h, min), mins: h * 60 + min) : null;
    }
    if (len == 5) {
      final sep = clean.codeUnitAt(2);
      if (sep != 0x3A && sep != 0x2E) return null;
      final h1 = clean.codeUnitAt(0) - 0x30, h2 = clean.codeUnitAt(1) - 0x30;
      final m1 = clean.codeUnitAt(3) - 0x30, m2 = clean.codeUnitAt(4) - 0x30;
      if (h1 < 0 || h1 > 2 || h2 < 0 || h2 > 9 || m1 < 0 || m1 > 5 || m2 < 0 || m2 > 9) return null;
      final h = h1 * 10 + h2;
      if (h > 23) return null;
      final min = m1 * 10 + m2;
      return (text: sep == 0x3A ? clean : formatClockHm(h, min), mins: h * 60 + min);
    }
    return null;
  }

  static String _normalizeCourseDigits(String raw) {
    final m = _noisyCoursePartsRe.firstMatch(raw);
    if (m == null) return raw;
    final digits = m.group(2)!
        .replaceAll('S', '5').replaceAll('O', '0')
        .replaceAll('I', '1').replaceAll('L', '1');
    return '${m.group(1)!}$digits';
  }

  static int _hamming(String a, String b) {
    var d = 0;
    for (var i = 0; i < a.length; i++) {
      if (a.codeUnitAt(i) != b.codeUnitAt(i)) d++;
    }
    return d;
  }
}
