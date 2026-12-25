import '../models/models.dart';

/// Resolves the course referenced by an announcement or email (`UC-08.1`).
/// Priority: explicit Moodle/courseId hint -> course code/alias in text ->
/// instructor email match -> full subject name match -> raw extracted code.
class CourseMatcher {
  const CourseMatcher();

  static final _courseCodeRe = RegExp(
    r'\b([A-Z]{2,5})\s?-?\s?(\d{3,4}[A-Z]?)\b',
  );
  static final _emailAddrRe = RegExp(
    r'([A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,})',
  );

  ({Course? course, String? rawCode}) match({
    required String text,
    required String from,
    required ScheduleData schedule,
    String? courseIdHint,
  }) {
    if (courseIdHint != null && courseIdHint.trim().isNotEmpty) {
      final hinted = schedule.findCourse(courseIdHint);
      if (hinted != null) return (course: hinted, rawCode: hinted.id);
    }

    // 1. Course code / alias scan in text (highest signal when student mentions code)
    final upper = text.toUpperCase();
    for (final m in _courseCodeRe.allMatches(upper)) {
      final code = '${m.group(1)}${m.group(2)}';
      final found = schedule.findCourse(code);
      if (found != null) return (course: found, rawCode: found.id);
    }

    // Check explicit non-standard aliases (e.g., "SE", "OS", "Linear Alg")
    for (final c in schedule.courses) {
      for (final alias in c.aliases) {
        final trimmed = alias.trim();
        if (trimmed.length < 2) continue;
        final escaped = RegExp.escape(trimmed);
        if (RegExp('(?<![A-Za-z0-9])$escaped(?![A-Za-z0-9])', caseSensitive: false)
            .hasMatch(text)) {
          return (course: c, rawCode: c.id);
        }
      }
    }

    // 2. Full subject name match (Subject-Names-First)
    final lowerText = text.toLowerCase();
    Course? bestNameMatch;
    for (final c in schedule.courses) {
      final name = c.name.trim().toLowerCase();
      if (name.length < 4) continue;
      if (lowerText.contains(name)) {
        if (bestNameMatch == null || name.length > bestNameMatch.name.length) {
          bestNameMatch = c;
        }
      }
    }
    if (bestNameMatch != null) {
      return (course: bestNameMatch, rawCode: bestNameMatch.id);
    }

    // 3. Instructor email match
    final senderEmail = _emailAddrRe.firstMatch(from)?.group(1)?.toLowerCase();
    if (senderEmail != null) {
      final matches = schedule.courses
          .where((c) => c.instructorEmail?.trim().toLowerCase() == senderEmail)
          .toList();
      if (matches.length == 1) {
        return (course: matches.single, rawCode: matches.single.id);
      }
    }

    // 4. Raw code fallback (preserves v5 fixture 05 behavior for unknown courses)
    final raw = extractRawCode(text);
    return (course: null, rawCode: raw);
  }

  static const nonCourseCodePrefixes = {
    'HALL', 'ROOM', 'LAB', 'BLDG', 'SEC', 'GROUP', 'WEEK', 'UNIT', 'PAGE',
    'QUIZ', 'EXAM', 'FALL', 'SPRING', 'SUMMER', 'WINTER', 'TERM', 'YEAR',
    'MOD', 'JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP',
    'SEPT', 'OCT', 'NOV', 'DEC',
  };

  String? extractRawCode(String text) {
    for (final m in _courseCodeRe.allMatches(text.toUpperCase())) {
      if (nonCourseCodePrefixes.contains(m.group(1))) continue;
      return '${m.group(1)}${m.group(2)}';
    }
    return null;
  }
}
