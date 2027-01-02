import '../models/models.dart';
import 'ocr_confidence_scorer.dart';

class OcrRowCandidate {
  OcrRowCandidate({
    required this.raw,
    required this.dayIndex,
    required this.startTime,
    required this.endTime,
    required this.courseId,
    required this.room,
    required this.slotType,
    required this.group,
    required this.weekParity,
    this.dayInferred = false,
    this.timeNormalized = false,
    this.courseFuzzyMatched = false,
  });

  final String raw;
  int? dayIndex;
  final String? startTime;
  final String? endTime;
  final String? courseId;
  final String? room;
  final String? slotType;
  final String? group;
  final WeekParity weekParity;
  bool dayInferred;
  final bool timeNormalized;
  final bool courseFuzzyMatched;
}

/// Grid/row structure detector for bilingual (EN/AR) timetable OCR lines (`UC-07.1`).
class OcrGridDetector {
  static const Map<String, int> _dayMap = {
    'sun': 0,
    'sunday': 0,
    'mon': 1,
    'monday': 1,
    'tue': 2,
    'tues': 2,
    'tuesday': 2,
    'wed': 3,
    'wednesday': 3,
    'thu': 4,
    'thur': 4,
    'thurs': 4,
    'thursday': 4,
    'fri': 5,
    'friday': 5,
    'sat': 6,
    'saturday': 6,
  };

  static const Map<String, int> _arabicDayMap = {
    'الاحد': 0,
    'احد': 0,
    'الاثنين': 1,
    'اثنين': 1,
    'الثلاثاء': 2,
    'ثلاثاء': 2,
    'الاربعاء': 3,
    'اربعاء': 3,
    'الخميس': 4,
    'خميس': 4,
    'الجمعة': 5,
    'جمعة': 5,
    'الجمعه': 5,
    'جمعه': 5,
    'السبت': 6,
    'سبت': 6,
  };

  static bool isHeaderRow(String row) {
    final lower = row.toLowerCase();
    if (lower.contains('course id') && lower.contains('course name')) {
      return true;
    }
    if ((lower.contains('room') ||
            lower.contains('time slot') ||
            lower.contains('care')) &&
        (lower.contains('group') ||
            lower.contains('type') ||
            lower.contains('cane') ||
            lower.contains(' no'))) {
      return true;
    }
    if (row.contains('اليوم') &&
        (row.contains('القاعة') || row.contains('الوقت') || row.contains('المادة'))) {
      return true;
    }
    return false;
  }

  static final _legendRe = RegExp(r'^([A-Za-z]{2,5}\s?\d{2,4}[A-Za-z]?)\s+(.{3,})$');
  static final _timeInLegendRe = RegExp(r'\d{1,2}[:.]\d{2}');
  static final _arDiacriticsRe = RegExp(r'[\u064B-\u065F\u0670]');
  static final _nonArRe = RegExp(r'[^\u0621-\u064A]');

  static Course? parseCourseLegendRow(String row) {
    final m = _legendRe.firstMatch(row);
    if (m == null) return null;
    final id = m.group(1)!.replaceAll(' ', '').toUpperCase();
    final name = m.group(2)!.trim();
    if (_timeInLegendRe.hasMatch(name)) return null;
    if (name.split(' ').length < 2 && name.length < 6) return null;
    return Course(id: id, name: name);
  }

  static bool _isSep(int c) =>
      c <= 0x20 || c == 0x2C /* , */ || c == 0x7C /* | */;

  /// Detects a weekday index (`0=Sunday..6=Saturday`) in EN or AR at the start
  /// of an OCR row, handling common OCR garbles (`Mon&y`, `rsday`).
  static int? detectDay(String row) {
    final len = row.length;
    var pos = 0;
    var wordsChecked = 0;
    while (pos < len && wordsChecked < 3) {
      while (pos < len && _isSep(row.codeUnitAt(pos))) {
        pos++;
      }
      if (pos >= len) break;
      final start = pos;
      var hasNonAscii = false;
      while (pos < len && !_isSep(row.codeUnitAt(pos))) {
        if (row.codeUnitAt(pos) >= 0x0600) hasNonAscii = true;
        pos++;
      }
      wordsChecked++;

      if (hasNonAscii) {
        final normAr = _normalizeArabic(row.substring(start, pos));
        if (normAr.isNotEmpty) {
          final arDay = _arabicDayMap[normAr];
          if (arDay != null) return arDay;
        }
      }

      final wordLen = pos - start;
      final letters = List<int>.filled(wordLen, 0);
      var k = 0;
      for (var i = start; i < pos; i++) {
        final c = row.codeUnitAt(i);
        if (c >= 0x41 && c <= 0x5A) {
          letters[k++] = c + 32;
        } else if (c >= 0x61 && c <= 0x7A) {
          letters[k++] = c;
        }
      }
      if (k == 0) continue;
      final clean = String.fromCharCodes(letters, 0, k);
      final exact = _dayMap[clean];
      if (exact != null) return exact;
      if (clean.startsWith('sun') && k <= 7) return 0;
      if ((clean.startsWith('mon') && k <= 7) ||
          clean == 'mony' ||
          clean == 'mnday') {
        return 1;
      }
      if (clean.startsWith('tue') && k <= 8) return 2;
      if (clean.startsWith('wed') && k <= 10) return 3;
      if ((clean.startsWith('thu') && k <= 9) || clean == 'rsday') {
        return 4;
      }
      if (clean.startsWith('fri') && k <= 7) return 5;
      if (clean.startsWith('sat') && k <= 9) return 6;
    }
    return null;
  }

  /// Propagates day indices across grouped rows in O(R) via a single reverse
  /// pass and marks `dayInferred = true` on inferred rows.
  static void propagateDays(List<OcrRowCandidate> rows) {
    final n = rows.length;
    if (n == 0) return;

    // Single O(R) reverse pass to capture the next explicit day after each row.
    final nextExplicit = List<int?>.filled(n, null);
    int? upcoming;
    for (var i = n - 1; i >= 0; i--) {
      nextExplicit[i] = upcoming;
      if (rows[i].dayIndex != null) upcoming = rows[i].dayIndex;
    }

    int? prevMin;
    for (var i = 0; i < n; i++) {
      final curStart = rows[i].startTime;
      final curMin = curStart != null ? OcrConfidenceScorer.toMinutes(curStart) : null;
      if (rows[i].dayIndex == null) {
        final prevDay = i > 0 ? rows[i - 1].dayIndex : null;
        final nextDay = nextExplicit[i];
        final isClockReset = prevMin != null && curMin != null && curMin < prevMin;
        if (isClockReset && nextDay != null) {
          rows[i].dayIndex = nextDay;
          rows[i].dayInferred = true;
        } else if (prevDay != null) {
          rows[i].dayIndex = prevDay;
          rows[i].dayInferred = true;
        } else if (nextDay != null) {
          rows[i].dayIndex = nextDay;
          rows[i].dayInferred = true;
        }
      }
      prevMin = curMin;
    }
  }

  static String _normalizeArabic(String raw) {
    var hasNonAscii = false;
    for (var i = 0; i < raw.length; i++) {
      if (raw.codeUnitAt(i) >= 0x0600) {
        hasNonAscii = true;
        break;
      }
    }
    if (!hasNonAscii) return '';
    return raw
        .replaceAll(_arDiacriticsRe, '')
        .replaceAll('أ', 'ا')
        .replaceAll('إ', 'ا')
        .replaceAll('آ', 'ا')
        .replaceAll(_nonArRe, '');
  }
}
