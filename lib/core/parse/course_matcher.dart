import '../models/models.dart';

/// Pre-compiled lookup index for [CourseMatcher], built once per [ScheduleData]
/// to avoid per-email RegExp compilation and O(C) linear scans in batch parsing.
class CourseMatcherIndex {
  CourseMatcherIndex._({
    required this.byNormalizedCode,
    required this.aliasPatterns,
    required this.coursesByNameDesc,
    required this.byInstructorEmail,
    required this.slotsByCanonicalId,
  });

  factory CourseMatcherIndex.fromSchedule(ScheduleData schedule) {
    final byNormalizedCode = <String, Course>{};
    final aliasPatterns = <({Course course, RegExp pattern})>[];
    final coursesByNameDesc = <({Course course, String lowerName, int idx})>[];
    final byInstructorEmail = <String, Course?>{};
    final seenEmails = <String>{};

    for (var i = 0; i < schedule.courses.length; i++) {
      final c = schedule.courses[i];
      final normId = Course.normalizeCourseCode(c.id);
      if (normId.isNotEmpty) {
        byNormalizedCode.putIfAbsent(normId, () => c);
      }
      for (final alias in c.aliases) {
        final normAlias = Course.normalizeCourseCode(alias);
        if (normAlias.isNotEmpty) {
          byNormalizedCode.putIfAbsent(normAlias, () => c);
        }
        final trimmed = alias.trim();
        if (trimmed.length >= 2) {
          final escaped = RegExp.escape(trimmed);
          aliasPatterns.add((
            course: c,
            pattern: RegExp(
              '(?<![A-Za-z0-9])$escaped(?![A-Za-z0-9])',
              caseSensitive: false,
            ),
          ));
        }
      }
      final lowerName = c.name.trim().toLowerCase();
      if (lowerName.length >= 4) {
        coursesByNameDesc.add((course: c, lowerName: lowerName, idx: i));
      }
      final email = c.instructorEmail?.trim().toLowerCase();
      if (email != null && email.isNotEmpty) {
        if (seenEmails.add(email)) {
          byInstructorEmail[email] = c;
        } else {
          // Ambiguous instructor email shared by multiple courses.
          byInstructorEmail[email] = null;
        }
      }
    }

    coursesByNameDesc.sort((a, b) {
      final byLen = b.lowerName.length.compareTo(a.lowerName.length);
      return byLen != 0 ? byLen : a.idx.compareTo(b.idx);
    });

    final slotsByCanonicalId = <String, List<ScheduleSlot>>{};
    for (final slot in schedule.slots) {
      final resolved = _lookupCode(byNormalizedCode, slot.courseId);
      final canonicalKey = (resolved?.id ?? slot.courseId).toUpperCase();
      (slotsByCanonicalId[canonicalKey] ??= []).add(slot);
    }

    return CourseMatcherIndex._(
      byNormalizedCode: byNormalizedCode,
      aliasPatterns: aliasPatterns,
      coursesByNameDesc: coursesByNameDesc,
      byInstructorEmail: byInstructorEmail,
      slotsByCanonicalId: slotsByCanonicalId,
    );
  }

  final Map<String, Course> byNormalizedCode;
  final List<({Course course, RegExp pattern})> aliasPatterns;
  final List<({Course course, String lowerName, int idx})> coursesByNameDesc;
  final Map<String, Course?> byInstructorEmail;
  final Map<String, List<ScheduleSlot>> slotsByCanonicalId;

  Course? findCourse(String? code) => _lookupCode(byNormalizedCode, code);

  List<ScheduleSlot> slotsForCourse(String courseId) {
    final canonical = (findCourse(courseId)?.id ?? courseId).toUpperCase();
    return slotsByCanonicalId[canonical] ?? const [];
  }

  static Course? _lookupCode(Map<String, Course> map, String? code) {
    if (code == null || code.trim().isEmpty) return null;
    final norm = Course.normalizeCourseCode(code);
    if (norm.isEmpty) return null;
    return map[norm];
  }
}

/// Resolves the course referenced by an announcement or email (`UC-08.1`).
/// Priority: explicit Moodle/courseId hint -> course code/alias in text ->
/// full subject name match -> instructor email match -> raw extracted code.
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
    CourseMatcherIndex? index,
  }) {
    if (index != null) {
      return _matchIndexed(
        text: text,
        from: from,
        index: index,
        courseIdHint: courseIdHint,
      );
    }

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
        if (RegExp(
          '(?<![A-Za-z0-9])$escaped(?![A-Za-z0-9])',
          caseSensitive: false,
        ).hasMatch(text)) {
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
    final raw = extractRawCodeFromUpper(upper);
    return (course: null, rawCode: raw);
  }

  ({Course? course, String? rawCode}) _matchIndexed({
    required String text,
    required String from,
    required CourseMatcherIndex index,
    String? courseIdHint,
  }) {
    if (courseIdHint != null && courseIdHint.trim().isNotEmpty) {
      final hinted = index.findCourse(courseIdHint);
      if (hinted != null) return (course: hinted, rawCode: hinted.id);
    }

    final upper = text.toUpperCase();
    for (final m in _courseCodeRe.allMatches(upper)) {
      final code = '${m.group(1)}${m.group(2)}';
      final found = index.findCourse(code);
      if (found != null) return (course: found, rawCode: found.id);
    }

    for (final entry in index.aliasPatterns) {
      if (entry.pattern.hasMatch(text)) {
        return (course: entry.course, rawCode: entry.course.id);
      }
    }

    if (index.coursesByNameDesc.isNotEmpty) {
      final lowerText = text.toLowerCase();
      for (final entry in index.coursesByNameDesc) {
        if (lowerText.contains(entry.lowerName)) {
          return (course: entry.course, rawCode: entry.course.id);
        }
      }
    }

    final senderEmail = _emailAddrRe.firstMatch(from)?.group(1)?.toLowerCase();
    if (senderEmail != null) {
      final matched = index.byInstructorEmail[senderEmail];
      if (matched != null) return (course: matched, rawCode: matched.id);
    }

    return (course: null, rawCode: extractRawCodeFromUpper(upper));
  }

  static const nonCourseCodePrefixes = {
    'HALL', 'ROOM', 'LAB', 'BLDG', 'SEC', 'GROUP', 'WEEK', 'UNIT', 'PAGE',
    'QUIZ', 'EXAM', 'FALL', 'SPRING', 'SUMMER', 'WINTER', 'TERM', 'YEAR',
    'MOD', 'JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP',
    'SEPT', 'OCT', 'NOV', 'DEC',
  };

  String? extractRawCode(String text) =>
      extractRawCodeFromUpper(text.toUpperCase());

  static String? extractRawCodeFromUpper(String upper) {
    for (final m in _courseCodeRe.allMatches(upper)) {
      if (nonCourseCodePrefixes.contains(m.group(1))) continue;
      return '${m.group(1)}${m.group(2)}';
    }
    return null;
  }
}
