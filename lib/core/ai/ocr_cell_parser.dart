import '../models/models.dart';
import 'ocr_confidence_scorer.dart';

/// Cell-level token parser for timetable OCR lines (`UC-07.1`, `UC-07.3`).
/// Normalizes obvious OCR digit/letter confusions strictly within validated
/// time/course/room contexts and reports when fuzzy repair occurred.
class OcrCellParser {
  static final RegExp _courseCodeRe = RegExp(
    r'\b([A-Za-z]{2,5}\s?\d{2,4}[A-Za-z]?)\b',
  );
  static final RegExp _noisyCourseCodeRe = RegExp(
    r'\b([A-Za-z]{2,4}[0-9SOIl]{3,4})\b',
  );

  /// Extracts a validated 24-hour `(start, end)` time range and whether OCR
  /// digit repair was required.
  static ({String start, String end, bool normalized})? extractTimeRange(
    String row,
  ) {
    var s = _convertArabicDigits(row);
    final original = s;

    s = s.replaceAllMapped(
      RegExp(r'(\d{1,2}[:.]\d{2})\s*[tT][0oO]\s*(\d{2,4})'),
      (m) => '${m.group(1)} to ${m.group(2)}',
    );
    s = s.replaceAllMapped(
      RegExp(r'\b([012Il])\s+([0-9SO])([:.])([0-5O][0-9O])\b'),
      (m) =>
          '${_fixTimeDigit(m.group(1)!)}${_fixTimeDigit(m.group(2)!)}:'
          '${_fixTimeDigit(m.group(4)![0])}${_fixTimeDigit(m.group(4)![1])}',
    );
    s = s.replaceAllMapped(
      RegExp(r'\b([012IlO])([0-9SO])([:.])([0-5O][0-9O])\b'),
      (m) =>
          '${_fixTimeDigit(m.group(1)!)}${_fixTimeDigit(m.group(2)!)}:'
          '${_fixTimeDigit(m.group(4)![0])}${_fixTimeDigit(m.group(4)![1])}',
    );
    s = s.replaceAllMapped(
      RegExp(r'\b([012]\d)\s([0-5]\d)(?=\s*(?:to|[-–—]))', caseSensitive: false),
      (m) => '${m.group(1)}:${m.group(2)}',
    );
    s = s.replaceAllMapped(
      RegExp(r'(?:to|[-–—])\s*([012]\d)\s([0-5]\d)\b', caseSensitive: false),
      (m) => 'to ${m.group(1)}:${m.group(2)}',
    );
    s = s.replaceAllMapped(
      RegExp(r'\b(0[7-9]|1[0-9]|2[0-3])m\b'),
      (m) => '${m.group(1)}:00',
    );

    final fuzzyChanged = s != original;

    final rangeRe = RegExp(
      r'\b(\d{1,2}[:.]\d{2}|\d{4})\s*(?:to|[-–—]|إلى|الى)\s*(\d{1,2}[:.]\d{2}|\d{4})\b',
      caseSensitive: false,
    );
    final match = rangeRe.firstMatch(s);
    if (match != null) {
      final a = _parseClockToken(match.group(1)!);
      final b = _parseClockToken(match.group(2)!);
      if (a != null && b != null && _isIncreasing(a, b)) {
        return (start: a, end: b, normalized: fuzzyChanged);
      }
    }

    final pairRe = RegExp(
      r'\b(\d{1,2}[:.]\d{2})\s+(\d{1,2}[:.]\d{2}|\d{4})\b',
    );
    final pair = pairRe.firstMatch(s);
    if (pair != null) {
      final a = _parseClockToken(pair.group(1)!);
      final b = _parseClockToken(pair.group(2)!);
      if (a != null && b != null && _isIncreasing(a, b)) {
        return (start: a, end: b, normalized: fuzzyChanged);
      }
    }
    return null;
  }

  /// Extracts a course code and whether 1-character OCR fuzzy matching was used.
  static ({String courseId, bool fuzzy})? extractCourseId(
    String row,
    Iterable<String> knownCourseIds,
  ) {
    final known = knownCourseIds.toSet();
    for (final m in _courseCodeRe.allMatches(row)) {
      final norm = m.group(1)!.replaceAll(' ', '').toUpperCase();
      if (known.contains(norm)) return (courseId: norm, fuzzy: false);
    }
    if (known.isNotEmpty) {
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
    for (final m in _courseCodeRe.allMatches(row)) {
      final norm = m.group(1)!.replaceAll(' ', '').toUpperCase();
      if (RegExp(r'^[A-Z]{2,5}\d{3,4}[A-Z]?$').hasMatch(norm)) {
        return (courseId: norm, fuzzy: false);
      }
    }
    return null;
  }

  static String? extractRoom(String row, String? courseId) {
    var withoutCourse = _convertArabicDigits(row);
    if (courseId != null) {
      withoutCourse = withoutCourse.replaceAll(
        RegExp(RegExp.escape(courseId), caseSensitive: false),
        ' ',
      );
    }
    withoutCourse = withoutCourse.replaceAll(
      RegExp(
        r'\b(\d{1,2}[:.]\d{2}|\d{4}|\d{2}\s\d{2})\s*(?:to|[-–—]|إلى|الى)\s*(\d{1,2}[:.]\d{2}|\d{4}|\d\s+[0-9SO][:.][0-5O][0-9O]|[012Il][0-9SO][:.][0-5O][0-9O])\b',
        caseSensitive: false,
      ),
      ' ',
    );
    withoutCourse = withoutCourse.replaceAll(
      RegExp(r'\b\d{1,2}[:.]\d{2}[tT][0oO]\d{4}\b'),
      ' ',
    );
    withoutCourse = withoutCourse.replaceAll(
      RegExp(r'\b\d{1,2}[:.]\d{2}\s+\d{4}\b'),
      ' ',
    );

    final spaced = RegExp(r'\b([A-Z0]\d{3})\s+([OB0])\b').firstMatch(withoutCourse);
    if (spaced != null) {
      var code = spaced.group(1)!;
      if (code.startsWith('0')) code = 'D${code.substring(1)}';
      final suffix = spaced.group(2) == '0' ? 'O' : spaced.group(2)!;
      return '$code $suffix';
    }
    final merged = RegExp(r'\b([A-Z0]\d{3})([OB0])\b').firstMatch(withoutCourse);
    if (merged != null) {
      var code = merged.group(1)!;
      if (code.startsWith('0')) code = 'D${code.substring(1)}';
      final suffix = merged.group(2) == '0' ? 'O' : merged.group(2)!;
      return '$code $suffix';
    }
    final splitOne = RegExp(r'\b([A-Z])[Il1]\s+(\d{2})([OB0])\b')
        .firstMatch(withoutCourse);
    if (splitOne != null) {
      final suffix = splitOne.group(3) == '0' ? 'O' : splitOne.group(3)!;
      return '${splitOne.group(1)!}1${splitOne.group(2)!} $suffix';
    }
    final plain = RegExp(r'\b([A-Z]\d{3}[A-Z]?)\b').firstMatch(withoutCourse);
    if (plain != null) return plain.group(1)!;
    return null;
  }

  static String? detectType(String row) {
    final lower = row.toLowerCase();
    if (lower.contains('tutorial') || lower.contains('tut') || row.contains('سكشن')) {
      return 'Tutorial';
    }
    if (RegExp(r'\blab\b').hasMatch(lower) || row.contains('معمل')) return 'Lab';
    if (lower.contains('lect') || lower.contains('lec') || row.contains('محاضرة')) {
      return 'Lecture';
    }
    if (lower.contains('section') || lower.contains('sec')) return 'Section';
    return null;
  }

  static WeekParity detectWeekParity(String row) {
    final lower = row.toLowerCase();
    if (RegExp(r'\b(week\s*a|odd\s*weeks?)\b').hasMatch(lower)) {
      return WeekParity.weekA;
    }
    if (RegExp(r'\b(week\s*b|even\s*weeks?)\b').hasMatch(lower)) {
      return WeekParity.weekB;
    }
    return WeekParity.every;
  }

  static String? extractGroup(String row) {
    final m = RegExp(r'\s([A-Za-z])\s*$').firstMatch(row);
    if (m == null) return null;
    final letter = m.group(1)!.toUpperCase();
    // Avoid capturing trailing `A`/`B` from `Week A` / `Week B` as a section group.
    if (RegExp(r'week\s+[ab]\s*$', caseSensitive: false).hasMatch(row)) {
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

  static bool _isIncreasing(String a, String b) {
    final ma = OcrConfidenceScorer.toMinutes(a);
    final mb = OcrConfidenceScorer.toMinutes(b);
    return ma != null && mb != null && mb > ma;
  }

  static String _fixTimeDigit(String ch) => switch (ch) {
    'I' || 'l' => '1',
    'S' => '5',
    'O' => '0',
    _ => ch,
  };

  static String _convertArabicDigits(String input) {
    const ar = '٠١٢٣٤٥٦٧٨٩';
    var out = input;
    for (var i = 0; i < ar.length; i++) {
      out = out.replaceAll(ar[i], '$i');
    }
    return out;
  }

  static String? _parseClockToken(String raw) {
    final clean = raw.trim();
    if (RegExp(r'^\d{4}$').hasMatch(clean)) {
      final h = int.parse(clean.substring(0, 2));
      final m = int.parse(clean.substring(2, 4));
      if (h >= 6 && h <= 23 && m >= 0 && m <= 59) {
        return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
      }
      return null;
    }
    final m = RegExp(r'^(\d{1,2})[:.](\d{2})$').firstMatch(clean);
    if (m == null) return null;
    final h = int.parse(m.group(1)!);
    final min = int.parse(m.group(2)!);
    if (h < 0 || h > 23 || min < 0 || min > 59) return null;
    return '${h.toString().padLeft(2, '0')}:${min.toString().padLeft(2, '0')}';
  }

  static String _normalizeCourseDigits(String raw) {
    final m = RegExp(r'^([A-Z]{2,4})([0-9SOIL]{3,4})$').firstMatch(raw);
    if (m == null) return raw;
    final digits = m
        .group(2)!
        .replaceAll('S', '5')
        .replaceAll('O', '0')
        .replaceAll('I', '1')
        .replaceAll('L', '1');
    return '${m.group(1)!}$digits';
  }

  static int _hamming(String a, String b) {
    var d = 0;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) d++;
    }
    return d;
  }
}
