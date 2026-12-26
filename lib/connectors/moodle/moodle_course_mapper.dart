import '../../core/models/models.dart';
import 'moodle_grade_mapper.dart';

/// Pure Moodle course code/alias extraction, Subject-Names-First display name
/// cleanup (`INV-05`), and honest assignment type inference (`UC-05.4`).
class MoodleCourseMapper {
  static const _nonCourseCodePrefixes = {
    'FALL', 'SPRING', 'SUMMER', 'WINTER', 'TERM', 'YEAR', 'WEEK', 'MOD',
    'SEC', 'LAB', 'ROOM', 'HALL', 'BLDG', 'GROUP', 'UNIT', 'PAGE', 'QUIZ',
    'EXAM', 'JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP',
    'SEPT', 'OCT', 'NOV', 'DEC',
  };

  static final _codeTokenRe = RegExp(r'\b([A-Z]{2,5})\s?-?\s?(\d{3,4}[A-Z]?)\b');

  static ({List<Course> courses, Map<int, Course> byMoodleId}) mapCourses({
    required dynamic rawCourses,
    required ScheduleData existingSchedule,
  }) {
    final courses = <Course>[];
    final byId = <int, Course>{};
    if (rawCourses is! List) return (courses: courses, byMoodleId: byId);

    var colorIdx = 0;
    for (final item in rawCourses.whereType<Map<String, dynamic>>()) {
      final mId = (item['id'] as num?)?.toInt();
      if (mId == null) continue;
      final shortName = MoodleGradeMapper.stripHtml(item['shortname']?.toString() ?? '');
      final fullName = MoodleGradeMapper.stripHtml(item['fullname']?.toString() ?? '');

      final allCodes = extractAllCourseCodes('$shortName $fullName');
      final primaryCode = allCodes.isNotEmpty
          ? allCodes.first
          : (_cleanFallbackShortName(shortName) ?? 'MOODLE-$mId');
      final cleanName = cleanSubjectName(fullName, fallback: primaryCode);

      final existing = existingSchedule.courses.cast<Course?>().firstWhere(
        (c) => c != null && c.moodleId == mId,
        orElse: () => existingSchedule.courses.cast<Course?>().firstWhere(
          (c) =>
              c != null &&
              c.moodleId == null &&
              (allCodes.isNotEmpty
                  ? allCodes.any(c.matchesCode)
                  : c.matchesCode(primaryCode)),
          orElse: () => null,
        ),
      );

      final secondaryCodes = [
        for (final code in allCodes)
          if (Course.normalizeCourseCode(code) != Course.normalizeCourseCode(primaryCode))
            code,
      ];

      final Course course;
      if (existing != null) {
        final mergedAliases = <String>[...existing.aliases];
        for (final code in [primaryCode, ...secondaryCodes]) {
          final alreadyPresent = existing.matchesCode(code) ||
              mergedAliases.any((a) => Course.normalizeCourseCode(a) == Course.normalizeCourseCode(code));
          if (!alreadyPresent) mergedAliases.add(code);
        }
        course = existing.copyWith(
          moodleId: mId,
          name: existing.nameOverridden || existing.name.isNotEmpty
              ? existing.name
              : cleanName,
          aliases: mergedAliases,
        );
      } else {
        course = Course(
          id: primaryCode,
          name: cleanName,
          moodleId: mId,
          aliases: secondaryCodes,
          colorHex: kCourseColorPalette[colorIdx++ % kCourseColorPalette.length],
        );
      }
      courses.add(course);
      byId[mId] = course;
    }
    return (courses: courses, byMoodleId: byId);
  }

  /// Extracts all distinct valid course codes in appearance order, skipping
  /// semester/date/room tokens like `FALL 2026` or `ROOM 204`.
  static List<String> extractAllCourseCodes(String text) {
    final seen = <String>{};
    final out = <String>[];
    for (final m in _codeTokenRe.allMatches(text.toUpperCase())) {
      if (_nonCourseCodePrefixes.contains(m.group(1))) continue;
      final code = '${m.group(1)}${m.group(2)}';
      if (seen.add(code)) out.add(code);
    }
    return out;
  }

  /// Strips leading/trailing raw course-code lists from a Moodle fullname
  /// (`"GSE211/MAT351 - Mathematical Analysis"` → `"Mathematical Analysis"`,
  /// `"Data Structure (CSE334/CSE354/CSE261)"` → `"Data Structure"`), while
  /// never returning an empty string.
  static String cleanSubjectName(String rawFullName, {required String fallback}) {
    final trimmed = rawFullName.trim();
    if (trimmed.isEmpty) return fallback;

    var name = trimmed;
    // Strip trailing parenthesized code-only groups like "(CSE334/CSE354/CSE261)"
    name = name.replaceFirst(
      RegExp(
        r'\s*\(\s*[A-Za-z]{2,5}\s?-?\s?\d{3,4}[A-Za-z]?(?:\s*[/,&\-]\s*[A-Za-z]{2,5}\s?-?\s?\d{3,4}[A-Za-z]?)*\s*\)\s*$',
      ),
      '',
    );
    // Strip leading code list + separator like "GSE211/MAT351 - " or "CSE452: "
    name = name.replaceFirst(
      RegExp(
        r'^(?:[A-Za-z]{2,5}\s?-?\s?\d{3,4}[A-Za-z]?(?:\s*[/,&]\s*[A-Za-z]{2,5}\s?-?\s?\d{3,4}[A-Za-z]?)*)\s*(?:[-–—:]\s*|\s+)',
      ),
      '',
    );
    name = name.trim();
    return name.isNotEmpty ? name : trimmed;
  }

  /// Classifies a Moodle `mod_assign` activity honestly (e.g., E-Portfolio
  /// Quizzes upload folders are assignments; "Final Lab" is a lab assessment).
  static AssessmentType inferAssignmentType(String name) {
    final l = name.toLowerCase();
    if (l.contains('portfolio') || l.contains('profolio')) {
      return AssessmentType.assignment;
    }
    if (RegExp(r'\bfinal\s+(exam|test|assessment|written|practical|oral)\b').hasMatch(l)) {
      return AssessmentType.finalExam;
    }
    if (l.contains('midterm')) return AssessmentType.midtermExam;
    if (l.contains('lab') || l.contains('experiment')) {
      return AssessmentType.labAssessment;
    }
    if (l.contains('quiz')) return AssessmentType.onlineQuiz;
    return AssessmentType.assignment;
  }

  static String? _cleanFallbackShortName(String shortName) {
    final trimmed = shortName.trim();
    if (trimmed.isEmpty) return null;
    final m = RegExp(r'^([A-Z]{2,5})\s?-?\s?(\d{3,4}[A-Z]?)$')
        .firstMatch(trimmed.toUpperCase());
    if (m != null && _nonCourseCodePrefixes.contains(m.group(1))) return null;
    return trimmed;
  }
}
