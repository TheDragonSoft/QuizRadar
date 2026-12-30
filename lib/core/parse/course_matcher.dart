import '../models/models.dart';

class _CourseMatcherIndex {
  _CourseMatcherIndex(List<Course> courses) : coursesLen = courses.length {
    for (final c in courses) {
      for (final alias in c.aliases) {
        final trimmed = alias.trim();
        if (trimmed.length < 2) continue;
        final escaped = RegExp.escape(trimmed);
        aliasMatchers.add((
          course: c,
          pattern: RegExp(
            '(?<![A-Za-z0-9])$escaped(?![A-Za-z0-9])',
            caseSensitive: false,
          ),
        ));
      }
      final lowerName = c.name.trim().toLowerCase();
      if (lowerName.length >= 4) {
        nameEntries.add((course: c, lowerName: lowerName));
      }
      final email = c.instructorEmail?.trim().toLowerCase();
      if (email != null && email.isNotEmpty) {
        if (instructorByEmail.containsKey(email)) {
          instructorByEmail[email] = null; // ambiguous across multiple courses
        } else {
          instructorByEmail[email] = c;
        }
      }
    }
  }

  final int coursesLen;
  final List<({Course course, RegExp pattern})> aliasMatchers = [];
  final List<({Course course, String lowerName})> nameEntries = [];
  final Map<String, Course?> instructorByEmail = {};
}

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
  static final Expando<_CourseMatcherIndex> _indexCache =
      Expando<_CourseMatcherIndex>('CourseMatcherIndex');

  static _CourseMatcherIndex _indexFor(ScheduleData schedule) {
    var cached = _indexCache[schedule];
    if (cached == null || cached.coursesLen != schedule.courses.length) {
      cached = _CourseMatcherIndex(schedule.courses);
      _indexCache[schedule] = cached;
    }
    return cached;
  }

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
    String? firstRawCode;
    for (final m in _courseCodeRe.allMatches(upper)) {
      final prefix = m.group(1)!;
      final code = '$prefix${m.group(2)}';
      final found = schedule.findCourse(code);
      if (found != null) return (course: found, rawCode: found.id);
      if (firstRawCode == null && !nonCourseCodePrefixes.contains(prefix)) {
        firstRawCode = code;
      }
    }

    if (schedule.courses.isNotEmpty) {
      final idx = _indexFor(schedule);

      // Check explicit non-standard aliases (e.g., "SE", "OS", "Linear Alg")
      for (final entry in idx.aliasMatchers) {
        if (entry.pattern.hasMatch(text)) {
          return (course: entry.course, rawCode: entry.course.id);
        }
      }

      // 2. Full subject name match (Subject-Names-First)
      if (idx.nameEntries.isNotEmpty) {
        final lowerText = text.toLowerCase();
        Course? bestNameMatch;
        for (final entry in idx.nameEntries) {
          if (lowerText.contains(entry.lowerName)) {
            if (bestNameMatch == null ||
                entry.lowerName.length > bestNameMatch.name.length) {
              bestNameMatch = entry.course;
            }
          }
        }
        if (bestNameMatch != null) {
          return (course: bestNameMatch, rawCode: bestNameMatch.id);
        }
      }

      // 3. Instructor email match
      if (idx.instructorByEmail.isNotEmpty) {
        final senderEmail = _emailAddrRe.firstMatch(from)?.group(1)?.toLowerCase();
        if (senderEmail != null) {
          final matched = idx.instructorByEmail[senderEmail];
          if (matched != null) return (course: matched, rawCode: matched.id);
        }
      }
    }

    // 4. Raw code fallback (preserves v5 fixture 05 behavior for unknown courses)
    return (course: null, rawCode: firstRawCode);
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
