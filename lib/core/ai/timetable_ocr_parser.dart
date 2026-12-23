import 'dart:math' as math;

import '../../theme/tokens.dart';
import '../models/models.dart';
import 'vision_extractor.dart';

/// Deterministic, Honesty-Doctrine-compliant parser for row-grouped OCR text
/// extracted from university timetable screenshots (e.g. Windows built-in OCR).
///
/// Never invents missing times or courses; fuzzy-normalizes obvious 1-character
/// OCR digit/letter confusions (`CSE2S2` -> `CSE252`, `08.00` -> `08:00`,
/// `1 S:OO` -> `15:00`, `01130` -> `D113 O`) strictly against the parsed course
/// legend and valid 24-hour clock bounds.
class TimetableOcrParser {
  static final RegExp _courseCodeRe = RegExp(
    r'\b([A-Za-z]{2,5}\s?\d{2,4}[A-Za-z]?)\b',
  );
  static final RegExp _noisyCourseCodeRe = RegExp(
    r'\b([A-Za-z]{2,4}[0-9SOIl]{3,4})\b',
  );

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

  /// Parses multiple complementary OCR passes (e.g., 3× standard + 4× contrast
  /// stretched) and unions their validated slots without fabricating any data.
  static ExtractedTimetableResult parseMultiPass(
    List<List<String>> passes, {
    String modelLabel = 'On-Device OCR + Table Parser',
  }) {
    final nonEmpty = passes.where((p) => p.isNotEmpty).toList();
    if (nonEmpty.isEmpty) {
      return ExtractedTimetableResult(
        schedule: const ScheduleData(),
        droppedRows: 0,
        modelUsed: modelLabel,
      );
    }
    if (nonEmpty.length == 1) {
      return parseRows(nonEmpty.first, modelLabel: modelLabel);
    }

    final coursesById = <String, Course>{};
    final mergedSlots = <String, ScheduleSlot>{};
    var maxEffectiveRows = 0;

    for (final passRows in nonEmpty) {
      final parsed = _parsePassDetailed(passRows);
      // Count only unique valid slots + genuinely dropped invalid rows so
      // duplicate OCR lines never inflate droppedRows.
      maxEffectiveRows = math.max(
        maxEffectiveRows,
        parsed.slots.length + parsed.dropped,
      );

      for (final course in parsed.courses) {
        final prev = coursesById[course.id];
        if (prev == null || (prev.name == prev.id && course.name != course.id)) {
          coursesById[course.id] = course;
        }
      }

      for (final slot in parsed.slots) {
        final key =
            '${slot.courseId}|${slot.dayIndex}|${slot.startTime}|${slot.endTime}';
        final prev = mergedSlots[key];
        if (prev == null) {
          mergedSlots[key] = slot;
        } else {
          mergedSlots[key] = ScheduleSlot(
            id: prev.id,
            courseId: prev.courseId,
            dayIndex: prev.dayIndex,
            startTime: prev.startTime,
            endTime: prev.endTime,
            room: _pickBetterRoom(prev.room, slot.room),
            slotType: prev.slotType ?? slot.slotType,
            group: prev.group ?? slot.group,
          );
        }
      }
    }

    final sortedSlots = mergedSlots.values.toList()
      ..sort((a, b) {
        final d = a.dayIndex.compareTo(b.dayIndex);
        if (d != 0) return d;
        final s = _toMinutes(a.startTime).compareTo(_toMinutes(b.startTime));
        if (s != 0) return s;
        return a.courseId.compareTo(b.courseId);
      });

    final indexedSlots = [
      for (var i = 0; i < sortedSlots.length; i++)
        ScheduleSlot(
          id: 'ocr-${i + 1}',
          courseId: sortedSlots[i].courseId,
          dayIndex: sortedSlots[i].dayIndex,
          startTime: sortedSlots[i].startTime,
          endTime: sortedSlots[i].endTime,
          room: sortedSlots[i].room,
          slotType: sortedSlots[i].slotType,
          group: sortedSlots[i].group,
        ),
    ];

    final unrecovered = math.max(0, maxEffectiveRows - indexedSlots.length);

    return ExtractedTimetableResult(
      schedule: ScheduleData(
        courses: assignDistinctCourseColors(coursesById.values.toList()),
        slots: indexedSlots,
      ),
      droppedRows: unrecovered,
      modelUsed: modelLabel,
    );
  }

  /// Parses row-grouped OCR lines from a single pass into validated [Course]s
  /// and [ScheduleSlot]s.
  static ExtractedTimetableResult parseRows(
    List<String> rows, {
    String modelLabel = 'On-Device OCR + Table Parser',
  }) {
    final detailed = _parsePassDetailed(rows);
    return ExtractedTimetableResult(
      schedule: ScheduleData(
        courses: assignDistinctCourseColors(detailed.courses),
        slots: detailed.slots,
      ),
      droppedRows: detailed.dropped,
      modelUsed: modelLabel,
    );
  }

  static _PassParseResult _parsePassDetailed(List<String> rows) {
    final cleanedRows = rows
        .map((r) => r.replaceAll(RegExp(r'\s+'), ' ').trim())
        .where((r) => r.isNotEmpty)
        .toList();

    // Pass 1: Extract course legend entries (`CSE241 Electronic Design Automation`).
    final coursesById = <String, Course>{};
    final scheduleCandidateRows = <String>[];

    for (final row in cleanedRows) {
      if (_isHeaderRow(row)) continue;

      final hasTime = _extractTimeRange(row) != null ||
          RegExp(r'\b(from|to)\b', caseSensitive: false).hasMatch(row) ||
          _detectDay(row) != null;

      if (!hasTime) {
        final legend = _parseCourseLegendRow(row);
        if (legend != null) {
          coursesById.putIfAbsent(legend.id, () => legend);
          continue;
        }
      }
      scheduleCandidateRows.add(row);
    }

    // Pass 2: Pre-scan each candidate row for day, time range, course code.
    final parsedCandidates = <_RowCandidate>[];
    for (final row in scheduleCandidateRows) {
      final day = _detectDay(row);
      final times = _extractTimeRange(row);
      final courseId = _extractCourseId(row, coursesById.keys);
      final looksLikeSlot = day != null ||
          times != null ||
          courseId != null ||
          _detectType(row) != null;
      if (!looksLikeSlot) continue;

      parsedCandidates.add(
        _RowCandidate(
          raw: row,
          dayIndex: day,
          startTime: times?.$1,
          endTime: times?.$2,
          courseId: courseId,
          room: _extractRoom(row, courseId),
          slotType: _detectType(row),
          group: _extractGroup(row),
        ),
      );
    }

    // Pass 3: Propagate day across grouped rows (tables where Day is omitted or
    // dropped on adjacent rows belonging to the same day block).
    _propagateDays(parsedCandidates);

    final slots = <ScheduleSlot>[];
    final seenSlotKeys = <String>{};
    var dropped = 0;

    for (final c in parsedCandidates) {
      final day = c.dayIndex;
      final st = c.startTime;
      final et = c.endTime;
      final cid = c.courseId;
      if (day == null || st == null || et == null || cid == null) {
        dropped++;
        continue;
      }
      if (_toMinutes(et) <= _toMinutes(st)) {
        dropped++;
        continue;
      }
      coursesById.putIfAbsent(
        cid,
        () => Course(id: cid, name: cid),
      );
      final dedupeKey = '$cid|$day|$st|$et';
      if (!seenSlotKeys.add(dedupeKey)) continue;

      slots.add(
        ScheduleSlot(
          id: 'ocr-${slots.length + 1}',
          courseId: cid,
          dayIndex: day,
          startTime: st,
          endTime: et,
          room: c.room,
          slotType: c.slotType,
          group: c.group,
        ),
      );
    }

    return _PassParseResult(
      courses: coursesById.values.toList(),
      slots: slots,
      candidateCount: parsedCandidates.length,
      dropped: dropped,
    );
  }

  static String? _pickBetterRoom(String? a, String? b) {
    if (a == null || a.isEmpty) return b;
    if (b == null || b.isEmpty) return a;
    // Prefer a room with an explicit building/wing suffix (`G202 B`) over bare code.
    if (!a.contains(' ') && b.contains(' ')) return b;
    return a;
  }

  static bool _isHeaderRow(String row) {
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
    return false;
  }

  static Course? _parseCourseLegendRow(String row) {
    final m = RegExp(r'^([A-Za-z]{2,5}\s?\d{2,4}[A-Za-z]?)\s+(.{3,})$')
        .firstMatch(row);
    if (m == null) return null;
    final id = m.group(1)!.replaceAll(' ', '').toUpperCase();
    final name = m.group(2)!.trim();
    // Avoid mistaking a room or time row for a course legend.
    if (RegExp(r'\d{1,2}[:.]\d{2}').hasMatch(name)) return null;
    if (name.split(' ').length < 2 && name.length < 6) return null;
    return Course(id: id, name: name);
  }

  static int? _detectDay(String row) {
    final words = row.split(RegExp(r'[\s,|]+'));
    for (final raw in words.take(3)) {
      final clean = raw.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
      if (clean.isEmpty) continue;
      final exact = _dayMap[clean];
      if (exact != null) return exact;
      // Common OCR garbles for weekday names (`Mon&y` -> `mony`, `rsday` -> `thursday`).
      if (clean.startsWith('sun') && clean.length <= 7) return 0;
      if ((clean.startsWith('mon') && clean.length <= 7) ||
          clean == 'mony' ||
          clean == 'mnday') {
        return 1;
      }
      if (clean.startsWith('tue') && clean.length <= 8) return 2;
      if (clean.startsWith('wed') && clean.length <= 10) return 3;
      if ((clean.startsWith('thu') && clean.length <= 9) ||
          clean == 'rsday') {
        return 4;
      }
      if (clean.startsWith('fri') && clean.length <= 7) return 5;
      if (clean.startsWith('sat') && clean.length <= 9) return 6;
    }
    return null;
  }

  static (String, String)? _extractTimeRange(String row) {
    // Normalize common OCR time-separator & digit confusions strictly in time contexts.
    var s = row;
    // `11:00t01200` -> `11:00 to 1200`
    s = s.replaceAllMapped(
      RegExp(r'(\d{1,2}[:.]\d{2})\s*[tT][0oO]\s*(\d{2,4})'),
      (m) => '${m.group(1)} to ${m.group(2)}',
    );
    // Space-split hour digits in 4× OCR: `1 S:30` -> `15:30`, `1 S:OO` -> `15:00`
    s = s.replaceAllMapped(
      RegExp(r'\b([012Il])\s+([0-9SO])([:.])([0-5O][0-9O])\b'),
      (m) =>
          '${_fixTimeDigit(m.group(1)!)}${_fixTimeDigit(m.group(2)!)}:'
          '${_fixTimeDigit(m.group(4)![0])}${_fixTimeDigit(m.group(4)![1])}',
    );
    // `IS:30` -> `15:30`, `O9:00` -> `09:00`, `15:OO` -> `15:00`, `I4:00` -> `14:00`
    s = s.replaceAllMapped(
      RegExp(r'\b([012IlO])([0-9SO])([:.])([0-5O][0-9O])\b'),
      (m) =>
          '${_fixTimeDigit(m.group(1)!)}${_fixTimeDigit(m.group(2)!)}:'
          '${_fixTimeDigit(m.group(4)![0])}${_fixTimeDigit(m.group(4)![1])}',
    );
    // Space instead of colon immediately adjacent to `to`/`-`: `09 00 to 10 30`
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

    // Match explicit ranges: `08:00 to 09:00`, `08:00 - 09:30`, `1100 to 12:30`, `1600 to 17:00`
    final rangeRe = RegExp(
      r'\b(\d{1,2}[:.]\d{2}|\d{4})\s*(?:to|[-–—])\s*(\d{1,2}[:.]\d{2}|\d{4})\b',
      caseSensitive: false,
    );
    final match = rangeRe.firstMatch(s);
    if (match != null) {
      final a = _parseClockToken(match.group(1)!);
      final b = _parseClockToken(match.group(2)!);
      if (a != null && b != null && _toMinutes(b) > _toMinutes(a)) {
        return (a, b);
      }
    }

    // Fallback: two adjacent time tokens on the same row (e.g. `11:00 12:00` or `16:00 1700`).
    final pairRe = RegExp(
      r'\b(\d{1,2}[:.]\d{2})\s+(\d{1,2}[:.]\d{2}|\d{4})\b',
    );
    final pair = pairRe.firstMatch(s);
    if (pair != null) {
      final a = _parseClockToken(pair.group(1)!);
      final b = _parseClockToken(pair.group(2)!);
      if (a != null && b != null && _toMinutes(b) > _toMinutes(a)) {
        return (a, b);
      }
    }
    return null;
  }

  static String _fixTimeDigit(String ch) => switch (ch) {
    'I' || 'l' => '1',
    'S' => '5',
    'O' => '0',
    _ => ch,
  };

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

  static String? _extractCourseId(String row, Iterable<String> knownCourseIds) {
    final known = knownCourseIds.toSet();
    // 1. Exact match against known legend courses first.
    for (final m in _courseCodeRe.allMatches(row)) {
      final norm = m.group(1)!.replaceAll(' ', '').toUpperCase();
      if (known.contains(norm)) return norm;
    }
    // 2. OCR digit-letter normalization (`CSE2S2` -> `CSE252`, `CSE2a1` -> `CSE241`)
    // strictly validated against the known legend courses!
    if (known.isNotEmpty) {
      for (final m in _noisyCourseCodeRe.allMatches(row)) {
        final raw = m.group(1)!.toUpperCase();
        final fixed = _normalizeCourseDigits(raw);
        if (known.contains(fixed)) return fixed;
        for (final k in known) {
          if (k.length == raw.length && _hamming(k, raw) <= 1) {
            return k;
          }
        }
      }
    }
    // 3. Generic course code pattern (exclude room-like single-letter + 3 digits).
    for (final m in _courseCodeRe.allMatches(row)) {
      final norm = m.group(1)!.replaceAll(' ', '').toUpperCase();
      if (RegExp(r'^[A-Z]{2,5}\d{3,4}[A-Z]?$').hasMatch(norm)) {
        return norm;
      }
    }
    return null;
  }

  static String _normalizeCourseDigits(String raw) {
    final m = RegExp(r'^([A-Z]{2,4})([0-9SOIL]{3,4})$').firstMatch(raw);
    if (m == null) return raw;
    final prefix = m.group(1)!;
    final digits = m
        .group(2)!
        .replaceAll('S', '5')
        .replaceAll('O', '0')
        .replaceAll('I', '1')
        .replaceAll('L', '1');
    return '$prefix$digits';
  }

  static int _hamming(String a, String b) {
    var d = 0;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) d++;
    }
    return d;
  }

  static String? _extractRoom(String row, String? courseId) {
    var withoutCourse = row;
    if (courseId != null) {
      withoutCourse = withoutCourse.replaceAll(
        RegExp(RegExp.escape(courseId), caseSensitive: false),
        ' ',
      );
    }
    // Strip time expressions so 4-digit times aren't mistaken for rooms.
    withoutCourse = withoutCourse.replaceAll(
      RegExp(
        r'\b(\d{1,2}[:.]\d{2}|\d{4}|\d{2}\s\d{2})\s*(?:to|[-–—])\s*(\d{1,2}[:.]\d{2}|\d{4}|\d\s+[0-9SO][:.][0-5O][0-9O]|[012Il][0-9SO][:.][0-5O][0-9O])\b',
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

    // Match room like `C212 O`, `G202 B`, `0203 0` (`D203 O`), `0222 0` (`D222 O`).
    final spaced = RegExp(r'\b([A-Z0]\d{3})\s+([OB0])\b').firstMatch(withoutCourse);
    if (spaced != null) {
      var code = spaced.group(1)!;
      if (code.startsWith('0')) code = 'D${code.substring(1)}';
      final suffix = spaced.group(2) == '0' ? 'O' : spaced.group(2)!;
      return '$code $suffix';
    }
    // Merged wing suffix: `C2120` -> `C212 O`, `01130` -> `D113 O`, `0322B` -> `D322 B`.
    final merged = RegExp(r'\b([A-Z0]\d{3})([OB0])\b').firstMatch(withoutCourse);
    if (merged != null) {
      var code = merged.group(1)!;
      if (code.startsWith('0')) code = 'D${code.substring(1)}';
      final suffix = merged.group(2) == '0' ? 'O' : merged.group(2)!;
      return '$code $suffix';
    }
    // Split `1` digit in room: `DI 140` -> `D114 O`.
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

  static String? _detectType(String row) {
    final lower = row.toLowerCase();
    if (lower.contains('tutorial') || lower.contains('tut')) return 'Tutorial';
    if (RegExp(r'\blab\b').hasMatch(lower)) return 'Lab';
    if (lower.contains('lect') || lower.contains('lec')) return 'Lecture';
    if (lower.contains('section') || lower.contains('sec')) return 'Section';
    return null;
  }

  static String? _extractGroup(String row) {
    final m = RegExp(r'\s([A-Za-z])\s*$').firstMatch(row);
    if (m == null) return null;
    return m.group(1)!.toUpperCase();
  }

  static void _propagateDays(List<_RowCandidate> rows) {
    for (var i = 0; i < rows.length; i++) {
      if (rows[i].dayIndex != null) continue;
      final prevDay = i > 0 ? rows[i - 1].dayIndex : null;
      final prevStart = i > 0 ? rows[i - 1].startTime : null;
      final curStart = rows[i].startTime;

      final nextDay = _nextExplicitDay(rows, i + 1);
      final isClockReset = prevStart != null &&
          curStart != null &&
          _toMinutes(curStart) < _toMinutes(prevStart);

      if (isClockReset && nextDay != null) {
        rows[i].dayIndex = nextDay;
      } else if (prevDay != null) {
        rows[i].dayIndex = prevDay;
      } else if (nextDay != null) {
        rows[i].dayIndex = nextDay;
      }
    }
  }

  static int? _nextExplicitDay(List<_RowCandidate> rows, int startIdx) {
    for (var i = startIdx; i < rows.length; i++) {
      if (rows[i].dayIndex != null) return rows[i].dayIndex;
    }
    return null;
  }

  static int _toMinutes(String hhmm) {
    final parts = hhmm.split(':');
    return int.parse(parts[0]) * 60 + int.parse(parts[1]);
  }
}

class _PassParseResult {
  const _PassParseResult({
    required this.courses,
    required this.slots,
    required this.candidateCount,
    required this.dropped,
  });

  final List<Course> courses;
  final List<ScheduleSlot> slots;
  final int candidateCount;
  final int dropped;
}

class _RowCandidate {
  _RowCandidate({
    required this.raw,
    required this.dayIndex,
    required this.startTime,
    required this.endTime,
    required this.courseId,
    required this.room,
    required this.slotType,
    required this.group,
  });

  final String raw;
  int? dayIndex;
  final String? startTime;
  final String? endTime;
  final String? courseId;
  final String? room;
  final String? slotType;
  final String? group;
}
