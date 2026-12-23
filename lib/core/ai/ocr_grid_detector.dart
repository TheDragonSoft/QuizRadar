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

  static Course? parseCourseLegendRow(String row) {
    final m = RegExp(
      r'^([A-Za-z]{2,5}\s?\d{2,4}[A-Za-z]?)\s+(.{3,})$',
    ).firstMatch(row);
    if (m == null) return null;
    final id = m.group(1)!.replaceAll(' ', '').toUpperCase();
    final name = m.group(2)!.trim();
    if (RegExp(r'\d{1,2}[:.]\d{2}').hasMatch(name)) return null;
    if (name.split(' ').length < 2 && name.length < 6) return null;
    return Course(id: id, name: name);
  }

  /// Detects a weekday index (`0=Sunday..6=Saturday`) in EN or AR at the start
  /// of an OCR row, handling common OCR garbles (`Mon&y`, `rsday`).
  static int? detectDay(String row) {
    final words = row.split(RegExp(r'[\s,|]+'));
    for (final raw in words.take(3)) {
      final normAr = _normalizeArabic(raw);
      if (_arabicDayMap.containsKey(normAr)) return _arabicDayMap[normAr];

      final clean = raw.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
      if (clean.isEmpty) continue;
      final exact = _dayMap[clean];
      if (exact != null) return exact;
      if (clean.startsWith('sun') && clean.length <= 7) return 0;
      if ((clean.startsWith('mon') && clean.length <= 7) ||
          clean == 'mony' ||
          clean == 'mnday') {
        return 1;
      }
      if (clean.startsWith('tue') && clean.length <= 8) return 2;
      if (clean.startsWith('wed') && clean.length <= 10) return 3;
      if ((clean.startsWith('thu') && clean.length <= 9) || clean == 'rsday') {
        return 4;
      }
      if (clean.startsWith('fri') && clean.length <= 7) return 5;
      if (clean.startsWith('sat') && clean.length <= 9) return 6;
    }
    return null;
  }

  /// Propagates day indices across grouped rows and marks `dayInferred = true`
  /// on any row whose day came from an adjacent block rather than explicit text.
  static void propagateDays(List<OcrRowCandidate> rows) {
    for (var i = 0; i < rows.length; i++) {
      if (rows[i].dayIndex != null) continue;
      final prevDay = i > 0 ? rows[i - 1].dayIndex : null;
      final prevStart = i > 0 ? rows[i - 1].startTime : null;
      final curStart = rows[i].startTime;

      final nextDay = _nextExplicitDay(rows, i + 1);
      final prevMin = prevStart != null ? OcrConfidenceScorer.toMinutes(prevStart) : null;
      final curMin = curStart != null ? OcrConfidenceScorer.toMinutes(curStart) : null;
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
  }

  static int? _nextExplicitDay(List<OcrRowCandidate> rows, int startIdx) {
    for (var i = startIdx; i < rows.length; i++) {
      if (rows[i].dayIndex != null) return rows[i].dayIndex;
    }
    return null;
  }

  static String _normalizeArabic(String raw) => raw
      .replaceAll(RegExp(r'[\u064B-\u065F\u0670]'), '')
      .replaceAll('أ', 'ا')
      .replaceAll('إ', 'ا')
      .replaceAll('آ', 'ا')
      .replaceAll(RegExp(r'[^\u0621-\u064A]'), '');
}
