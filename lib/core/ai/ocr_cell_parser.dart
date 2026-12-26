import '../models/models.dart';
import 'ocr_confidence_scorer.dart';

/// Cell-level token parser for timetable OCR lines & 2D grid cells (`UC-07.1`).
/// Normalizes obvious OCR digit/letter confusions strictly within validated
/// time/course/room contexts and reports when fuzzy repair or name matching occurred.
class OcrCellParser {
  static final RegExp _courseCodeRe = RegExp(r'\b([A-Za-z]{2,5}[\s-]?\d{2,4}[A-Za-z]?)\b');
  static final RegExp _noisyCourseCodeRe = RegExp(r'\b([A-Za-z]{2,4}[0-9SOIl]{3,4})\b');
  static final RegExp _amPmRangeRe = RegExp(
    r'\b(\d{1,2}(?:[:.]\d{2})?)\s*([ap]\.?m\.?)?\s*(?:to|[-–—]|إلى|الى)\s*(\d{1,2}(?:[:.]\d{2})?)\s*([ap]\.?m\.?)\b',
    caseSensitive: false,
  );
  static final RegExp _singleClockRe = RegExp(r'\b(\d{1,2}[:.]\d{2})\s*([ap]\.?m\.?)?\b', caseSensitive: false);

  /// Extracts a validated 24-hour `(start, end)` time range (supporting both
  /// 24-hour and 12-hour AM/PM formats) and whether OCR digit repair occurred.
  static ({String start, String end, bool normalized})? extractTimeRange(String row) {
    var s = _convertArabicDigits(row);
    final original = s;

    // 12-hour AM/PM range check first (e.g. "8:30 AM - 10:00 AM", "11:30 - 1:00 PM")
    final amPm = _amPmRangeRe.firstMatch(s);
    if (amPm != null) {
      final endMer = _normMeridiem(amPm.group(4));
      final startMer = _normMeridiem(amPm.group(2));
      final b = _parseClockToken(amPm.group(3)!, meridiem: endMer);
      var a = _parseClockToken(amPm.group(1)!, meridiem: startMer ?? endMer);
      if (a != null && b != null && !_isIncreasing(a, b) && startMer == null && endMer == 'pm') {
        a = _parseClockToken(amPm.group(1)!, meridiem: 'am');
      }
      if (a != null && b != null && _isIncreasing(a, b)) {
        return (start: a, end: b, normalized: false);
      }
    }

    s = s.replaceAllMapped(RegExp(r'(\d{1,2}[:.]\d{2})\s*[tT][0oO]\s*(\d{2,4})'), (m) => '${m.group(1)} to ${m.group(2)}');
    s = s.replaceAllMapped(
      RegExp(r'\b([012Il])\s+([0-9SO])([:.])([0-5O][0-9O])\b'),
      (m) => '${_fixTimeDigit(m.group(1)!)}${_fixTimeDigit(m.group(2)!)}:${_fixTimeDigit(m.group(4)![0])}${_fixTimeDigit(m.group(4)![1])}',
    );
    s = s.replaceAllMapped(
      RegExp(r'\b([012IlO])([0-9SO])([:.])([0-5O][0-9O])\b'),
      (m) => '${_fixTimeDigit(m.group(1)!)}${_fixTimeDigit(m.group(2)!)}:${_fixTimeDigit(m.group(4)![0])}${_fixTimeDigit(m.group(4)![1])}',
    );
    s = s.replaceAllMapped(RegExp(r'\b([012]\d)\s([0-5]\d)(?=\s*(?:to|[-–—]))', caseSensitive: false), (m) => '${m.group(1)}:${m.group(2)}');
    s = s.replaceAllMapped(RegExp(r'(?:to|[-–—])\s*([012]\d)\s([0-5]\d)\b', caseSensitive: false), (m) => 'to ${m.group(1)}:${m.group(2)}');
    s = s.replaceAllMapped(RegExp(r'\b(0[7-9]|1[0-9]|2[0-3])m\b'), (m) => '${m.group(1)}:00');

    final fuzzyChanged = s != original;
    final rangeRe = RegExp(r'\b(\d{1,2}[:.]\d{2}|\d{4})\s*(?:to|[-–—]|إلى|الى)\s*(\d{1,2}[:.]\d{2}|\d{4})\b', caseSensitive: false);
    final match = rangeRe.firstMatch(s);
    if (match != null) {
      final a = _parseClockToken(match.group(1)!), b = _parseClockToken(match.group(2)!);
      if (a != null && b != null && _isIncreasing(a, b)) return (start: a, end: b, normalized: fuzzyChanged);
    }
    final pair = RegExp(r'\b(\d{1,2}[:.]\d{2})\s+(\d{1,2}[:.]\d{2}|\d{4})\b').firstMatch(s);
    if (pair != null) {
      final a = _parseClockToken(pair.group(1)!), b = _parseClockToken(pair.group(2)!);
      if (a != null && b != null && _isIncreasing(a, b)) return (start: a, end: b, normalized: fuzzyChanged);
    }
    return null;
  }

  /// Extracts a single validated 24-hour start time (used for 2D grid time axes).
  static String? extractSingleTime(String row) {
    final s = _convertArabicDigits(row);
    final m = _singleClockRe.firstMatch(s);
    if (m == null) return null;
    return _parseClockToken(m.group(1)!, meridiem: _normMeridiem(m.group(2)));
  }

  /// Extracts a course ID using (1) exact/alias match, (2) 1-char OCR fuzzy match,
  /// (3) Moodle/existing course subject-name token match, or (4) standalone code.
  static ({String courseId, bool fuzzy, bool matchedByName})? extractCourseId(
    String row,
    Iterable<String> knownCourseIds, {
    List<Course> knownCourses = const [],
  }) {
    final known = knownCourseIds.toSet();
    for (final m in _courseCodeRe.allMatches(row)) {
      final norm = Course.normalizeCourseCode(m.group(1)!);
      if (known.contains(norm)) return (courseId: norm, fuzzy: false, matchedByName: false);
      for (final c in knownCourses) {
        if (c.matchesCode(norm)) return (courseId: c.id, fuzzy: false, matchedByName: false);
      }
    }
    final allCodes = {...known, for (final c in knownCourses) Course.normalizeCourseCode(c.id)};
    if (allCodes.isNotEmpty) {
      for (final m in _noisyCourseCodeRe.allMatches(row)) {
        final raw = m.group(1)!.toUpperCase();
        final fixed = _normalizeCourseDigits(raw);
        if (known.contains(fixed)) return (courseId: fixed, fuzzy: true, matchedByName: false);
        for (final c in knownCourses) {
          if (c.matchesCode(fixed)) return (courseId: c.id, fuzzy: true, matchedByName: false);
        }
        for (final k in known) {
          if (k.length == raw.length && _hamming(k, raw) <= 1) {
            return (courseId: k, fuzzy: true, matchedByName: false);
          }
        }
      }
    }
    // Match against active-semester / Moodle course full names when codes are omitted.
    if (knownCourses.isNotEmpty) {
      final byName = _matchCourseByName(row, knownCourses);
      if (byName != null) return (courseId: byName, fuzzy: false, matchedByName: true);
    }
    for (final m in _courseCodeRe.allMatches(row)) {
      final norm = Course.normalizeCourseCode(m.group(1)!);
      if (RegExp(r'^[A-Z]{2,5}\d{3,4}[A-Z]?$').hasMatch(norm)) {
        return (courseId: norm, fuzzy: false, matchedByName: false);
      }
    }
    return null;
  }

  static String? _matchCourseByName(String row, List<Course> knownCourses) {
    final normRow = _normWords(row);
    if (normRow.length < 4) return null;
    Course? best;
    var bestScore = 0.0;
    for (final c in knownCourses) {
      final tokens = _significantTokens(c.name);
      if (tokens.isEmpty) continue;
      if (normRow.contains(_normWords(c.name))) return c.id;
      final hits = tokens.where((t) => normRow.contains(t)).length;
      final ratio = hits / tokens.length;
      if ((hits >= 2 && ratio >= 0.6) || (tokens.length == 1 && hits == 1 && tokens.first.length >= 6)) {
        if (ratio > bestScore) {
          bestScore = ratio;
          best = c;
        }
      }
    }
    return best?.id;
  }

  static String? extractRoom(String row, String? courseId) {
    var s = _convertArabicDigits(row);
    if (courseId != null) {
      s = s.replaceAll(RegExp(RegExp.escape(courseId), caseSensitive: false), ' ');
    }
    s = s.replaceAll(_amPmRangeRe, ' ');
    s = s.replaceAll(
      RegExp(
        r'\b(\d{1,2}[:.]\d{2}|\d{4}|\d{2}\s\d{2})\s*(?:to|[-–—]|إلى|الى)\s*(\d{1,2}[:.]\d{2}|\d{4}|\d\s+[0-9SO][:.][0-5O][0-9O]|[012Il][0-9SO][:.][0-5O][0-9O])\b',
        caseSensitive: false,
      ),
      ' ',
    );
    s = s.replaceAll(RegExp(r'\b\d{1,2}[:.]\d{2}[tT][0oO]\d{4}\b'), ' ');
    s = s.replaceAll(RegExp(r'\b\d{1,2}[:.]\d{2}\s+\d{4}\b'), ' ');

    final spaced = RegExp(r'\b([A-Z0]\d{3})\s+([OB0])\b').firstMatch(s);
    if (spaced != null) {
      var code = spaced.group(1)!;
      if (code.startsWith('0')) code = 'D${code.substring(1)}';
      return '$code ${spaced.group(2) == '0' ? 'O' : spaced.group(2)!}';
    }
    final merged = RegExp(r'\b([A-Z0]\d{3})([OB0])\b').firstMatch(s);
    if (merged != null) {
      var code = merged.group(1)!;
      if (code.startsWith('0')) code = 'D${code.substring(1)}';
      return '$code ${merged.group(2) == '0' ? 'O' : merged.group(2)!}';
    }
    final splitOne = RegExp(r'\b([A-Z])[Il1]\s+(\d{2})([OB0])\b').firstMatch(s);
    if (splitOne != null) {
      return '${splitOne.group(1)!}1${splitOne.group(2)!} ${splitOne.group(3) == '0' ? 'O' : splitOne.group(3)!}';
    }
    final labeled = RegExp(
      r'\b((?:Hall|Room|Rm|Lab|Bldg|Building|Auditorium)\s*[A-Za-z0-9][A-Za-z0-9\-]{0,7})\b',
      caseSensitive: false,
    ).firstMatch(s);
    if (labeled != null) return labeled.group(1)!.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (RegExp(r'\bOnline\b', caseSensitive: false).hasMatch(s)) return 'Online';
    final plain = RegExp(r'\b([A-Z]\d{3}[A-Z]?)\b').firstMatch(s);
    return plain?.group(1);
  }

  static String? detectType(String row) {
    final lower = row.toLowerCase();
    if (lower.contains('tutorial') || lower.contains('tut') || row.contains('سكشن')) return 'Tutorial';
    if (RegExp(r'\blab\b').hasMatch(lower) || row.contains('معمل')) return 'Lab';
    if (lower.contains('lect') || lower.contains('lec') || row.contains('محاضرة')) return 'Lecture';
    if (lower.contains('section') || lower.contains('sec')) return 'Section';
    return null;
  }

  static WeekParity detectWeekParity(String row) {
    final lower = row.toLowerCase();
    if (RegExp(r'\b(week\s*a|odd\s*weeks?)\b').hasMatch(lower)) return WeekParity.weekA;
    if (RegExp(r'\b(week\s*b|even\s*weeks?)\b').hasMatch(lower)) return WeekParity.weekB;
    return WeekParity.every;
  }

  static String? extractGroup(String row) {
    final m = RegExp(r'\s([A-Za-z])\s*$').firstMatch(row);
    if (m == null) return null;
    if (RegExp(r'(?:week|hall|room|lab|bldg)\s+[a-z]\s*$', caseSensitive: false).hasMatch(row)) {
      return null;
    }
    return m.group(1)!.toUpperCase();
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

  static String? _normMeridiem(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    final clean = raw.toLowerCase().replaceAll('.', '');
    return clean.startsWith('p') ? 'pm' : (clean.startsWith('a') ? 'am' : null);
  }

  static String _fixTimeDigit(String ch) => switch (ch) {
    'I' || 'l' => '1', 'S' => '5', 'O' => '0', _ => ch,
  };

  static String _convertArabicDigits(String input) {
    const ar = '٠١٢٣٤٥٦٧٨٩';
    var out = input;
    for (var i = 0; i < ar.length; i++) {
      out = out.replaceAll(ar[i], '$i');
    }
    return out;
  }

  static String? _parseClockToken(String raw, {String? meridiem}) {
    final clean = raw.trim();
    if (RegExp(r'^\d{4}$').hasMatch(clean)) {
      final h = int.parse(clean.substring(0, 2));
      final m = int.parse(clean.substring(2, 4));
      if (h >= 6 && h <= 23 && m >= 0 && m <= 59) {
        return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
      }
      return null;
    }
    final m = RegExp(r'^(\d{1,2})(?:[:.](\d{2}))?$').firstMatch(clean);
    if (m == null) return null;
    var h = int.parse(m.group(1)!);
    final min = m.group(2) != null ? int.parse(m.group(2)!) : 0;
    if (min < 0 || min > 59) return null;
    if (meridiem != null) {
      if (h < 1 || h > 12) return null;
      if (meridiem == 'pm' && h != 12) h += 12;
      if (meridiem == 'am' && h == 12) h = 0;
    } else if (m.group(2) == null || h < 0 || h > 23) {
      return null;
    }
    return '${h.toString().padLeft(2, '0')}:${min.toString().padLeft(2, '0')}';
  }

  static String _normalizeCourseDigits(String raw) {
    final m = RegExp(r'^([A-Z]{2,4})([0-9SOIL]{3,4})$').firstMatch(raw);
    if (m == null) return raw;
    final digits = m.group(2)!
        .replaceAll('S', '5').replaceAll('O', '0')
        .replaceAll('I', '1').replaceAll('L', '1');
    return '${m.group(1)!}$digits';
  }

  static int _hamming(String a, String b) {
    var d = 0;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) d++;
    }
    return d;
  }

  static const _stopWords = {'and', 'the', 'for', 'with', 'into', 'from', 'intro', 'introduction', 'to', 'of', 'in', 'ii', 'iii'};

  static String _normWords(String s) =>
      s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9\s]+'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();

  static List<String> _significantTokens(String name) => _normWords(name)
      .split(' ')
      .where((w) => w.length >= 4 && !_stopWords.contains(w))
      .toList();
}
