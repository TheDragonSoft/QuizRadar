import '../../core/models/models.dart';
import '../../core/parse/parse_models.dart';
import 'moodle_grade_mapper.dart';

class MoodleSiteInfo {
  const MoodleSiteInfo({
    required this.siteName,
    required this.userId,
    required this.fullName,
    required this.username,
    required this.siteUrl,
  });

  final String siteName;
  final int userId;
  final String fullName;
  final String username;
  final String siteUrl;
}

/// Pure mappers for Moodle courses, assignments, quizzes, and forum discussions.
class MoodleMappers {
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
      final extractedCode = _extractCourseCode('$shortName $fullName') ??
          (_cleanFallbackShortName(shortName) ?? 'MOODLE-$mId');

      final existing = existingSchedule.courses.cast<Course?>().firstWhere(
        (c) => c != null && c.moodleId == mId,
        orElse: () => existingSchedule.courses.cast<Course?>().firstWhere(
          (c) => c != null && c.moodleId == null && c.matchesCode(extractedCode),
          orElse: () => null,
        ),
      );
      final course = existing != null
          ? existing.copyWith(
              moodleId: mId,
              name: existing.nameOverridden || existing.name.isNotEmpty
                  ? existing.name
                  : fullName,
              aliases: {
                ...existing.aliases,
                if (!existing.matchesCode(extractedCode)) extractedCode,
              }.toList(),
            )
          : Course(
              id: extractedCode,
              name: fullName.isNotEmpty ? fullName : extractedCode,
              moodleId: mId,
              colorHex: kCourseColorPalette[colorIdx++ % kCourseColorPalette.length],
            );
      courses.add(course);
      byId[mId] = course;
    }
    return (courses: courses, byMoodleId: byId);
  }

  static Assessment? mapAssignment({
    required Map<String, dynamic> raw,
    required Course course,
    required String cleanBase,
    required String nowIso,
  }) {
    final assignId = (raw['id'] as num?)?.toInt();
    if (assignId == null) return null;
    final cmid = (raw['cmid'] as num?)?.toInt();
    final name = MoodleGradeMapper.stripHtml(raw['name']?.toString() ?? 'Assignment');
    final dueEpoch = (raw['duedate'] as num?)?.toInt() ?? 0;
    final cutoffEpoch = (raw['cutoffdate'] as num?)?.toInt() ?? 0;
    final intro = MoodleGradeMapper.stripHtml(raw['intro']?.toString() ?? '');

    return Assessment(
      id: 'moodle:assign:$assignId',
      courseId: course.id,
      courseName: course.displayName,
      title: name,
      type: _inferMoodleType(name),
      source: AssessmentSource.moodle,
      confidence: ConfidenceTier.verified,
      lifecycleState: dueEpoch > 0
          ? AssessmentLifecycleState.scheduled
          : AssessmentLifecycleState.undated,
      dateIso: dueEpoch > 0 ? _epochToDateIso(dueEpoch) : null,
      cutoffIso: cutoffEpoch > 0 ? _epochToUtcIso(cutoffEpoch) : null,
      startTime: dueEpoch > 0 ? _epochToLocalHm(dueEpoch) : null,
      moodleAssignId: assignId,
      moodleCmid: cmid,
      sourceUrl: cmid != null ? '$cleanBase/mod/assign/view.php?id=$cmid' : null,
      sourceSnippet: intro.isNotEmpty ? MoodleGradeMapper.truncate(intro, 400) : null,
      provenanceNote: 'Synced directly from Moodle assignment.',
      updatedAtIso: nowIso,
    );
  }

  static List<Assessment> mapQuizzes({
    required Map<String, dynamic> rawQuizzes,
    required Map<int, Course> byMoodleId,
    required String cleanBase,
    required String nowIso,
  }) {
    final out = <Assessment>[];
    for (final q in (rawQuizzes['quizzes'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()) {
      final qid = (q['id'] as num?)?.toInt();
      final mCourseId = (q['course'] as num?)?.toInt();
      final course = byMoodleId[mCourseId];
      if (qid == null || course == null) continue;
      final cmid = (q['coursemodule'] as num?)?.toInt();
      final closeEpoch = (q['timeclose'] as num?)?.toInt() ?? 0;
      final openEpoch = (q['timeopen'] as num?)?.toInt() ?? 0;
      final refEpoch = closeEpoch > 0 ? closeEpoch : openEpoch;
      final openDateIso = openEpoch > 0 ? _epochToDateIso(openEpoch) : null;
      final closeDateIso = closeEpoch > 0 ? _epochToDateIso(closeEpoch) : null;
      final sameDayWindow = openDateIso != null &&
          closeDateIso != null &&
          openDateIso == closeDateIso;
      final startHm = sameDayWindow
          ? _epochToLocalHm(openEpoch)
          : (refEpoch > 0 ? _epochToLocalHm(refEpoch) : null);
      final endHm = sameDayWindow ? _epochToLocalHm(closeEpoch) : null;
      final note = (openEpoch > 0 && closeEpoch > 0 && !sameDayWindow)
          ? 'Synced directly from Moodle quiz (opens $openDateIso ${_epochToLocalHm(openEpoch)}, closes $closeDateIso ${_epochToLocalHm(closeEpoch)}).'
          : 'Synced directly from Moodle quiz.';
      out.add(
        Assessment(
          id: 'moodle:quiz:$qid',
          courseId: course.id,
          courseName: course.displayName,
          title: MoodleGradeMapper.stripHtml(q['name']?.toString() ?? 'Online Quiz'),
          type: AssessmentType.onlineQuiz,
          source: AssessmentSource.moodle,
          confidence: ConfidenceTier.verified,
          lifecycleState: refEpoch > 0
              ? AssessmentLifecycleState.scheduled
              : AssessmentLifecycleState.undated,
          dateIso: refEpoch > 0 ? _epochToDateIso(refEpoch) : null,
          startTime: startHm,
          endTime: endHm,
          moodleCmid: cmid,
          sourceUrl: cmid != null ? '$cleanBase/mod/quiz/view.php?id=$cmid' : null,
          provenanceNote: note,
          updatedAtIso: nowIso,
        ),
      );
    }
    return out;
  }

  static List<ForumPost> mapDiscussions({
    required Map<String, dynamic> rawDisc,
    required Course course,
    required String forumName,
    required String cleanBase,
  }) {
    final posts = <ForumPost>[];
    for (final d in (rawDisc['discussions'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()) {
      final discId = (d['discussion'] as num? ?? d['id'] as num?)?.toInt();
      if (discId == null) continue;
      posts.add(
        ForumPost(
          id: 'moodle:forum:$discId',
          courseId: course.id,
          forumName: forumName,
          subject: MoodleGradeMapper.stripHtml(
            d['subject']?.toString() ?? d['name']?.toString() ?? '',
          ),
          author: d['userfullname']?.toString(),
          message: MoodleGradeMapper.truncate(
            MoodleGradeMapper.stripHtml(d['message']?.toString() ?? ''),
            400,
          ),
          modifiedEpoch: (d['timemodified'] as num? ?? d['created'] as num?)?.toInt() ?? 0,
          replyCount: (d['numreplies'] as num?)?.toInt() ?? 0,
          url: '$cleanBase/mod/forum/discuss.php?d=$discId',
        ),
      );
    }
    return posts;
  }

  static Assessment applySubmissionStatus(
    Assessment assessment,
    Map<String, dynamic> raw,
  ) {
    final lastAttempt = raw['lastattempt'] as Map<String, dynamic>?;
    final submission = (lastAttempt?['submission'] as Map<String, dynamic>?) ??
        (lastAttempt?['teamsubmission'] as Map<String, dynamic>?);
    final subStatusRaw = submission?['status']?.toString();
    final gradingStatus = lastAttempt?['gradingstatus']?.toString();
    final extDue = (lastAttempt?['extensionduedate'] as num?)?.toInt() ?? 0;
    return assessment.copyWith(
      dateIso: extDue > 0 ? _epochToDateIso(extDue) : null,
      startTime: extDue > 0 ? _epochToLocalHm(extDue) : null,
      lifecycleState: (extDue > 0 && assessment.lifecycleState == AssessmentLifecycleState.undated)
          ? AssessmentLifecycleState.scheduled
          : null,
      submissionStatus: SubmissionStatus.fromMoodle(
        subStatusRaw,
        gradingStatus: gradingStatus,
        hasSubmissionBlock: submission != null,
      ),
      gradingStatus: gradingStatus,
    );
  }

  static List<RawEmail> forumPostsToRawEmails(List<ForumPost> posts) => [
    for (final p in posts)
      RawEmail(
        id: 'moodle:forum_ann:${p.id}',
        subject: p.subject,
        from: p.author ?? 'Moodle',
        date: DateTime.fromMillisecondsSinceEpoch(
          p.modifiedEpoch * 1000,
          isUtc: true,
        ).toIso8601String(),
        body: p.message,
        courseIdHint: p.courseId,
        source: AssessmentSource.moodle,
      ),
  ];

  static const _nonCourseCodePrefixes = {
    'FALL', 'SPRING', 'SUMMER', 'WINTER', 'TERM', 'YEAR', 'WEEK', 'MOD',
    'SEC', 'LAB', 'ROOM', 'HALL', 'BLDG', 'GROUP', 'UNIT', 'PAGE', 'QUIZ',
    'EXAM', 'JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP',
    'SEPT', 'OCT', 'NOV', 'DEC',
  };

  static String? _cleanFallbackShortName(String shortName) {
    final trimmed = shortName.trim();
    if (trimmed.isEmpty) return null;
    final m = RegExp(r'^([A-Z]{2,5})\s?-?\s?(\d{3,4}[A-Z]?)$')
        .firstMatch(trimmed.toUpperCase());
    if (m != null && _nonCourseCodePrefixes.contains(m.group(1))) return null;
    return trimmed;
  }

  static String? _extractCourseCode(String text) {
    final re = RegExp(r'\b([A-Z]{2,5})\s?-?\s?(\d{3,4}[A-Z]?)\b');
    for (final m in re.allMatches(text.toUpperCase())) {
      if (_nonCourseCodePrefixes.contains(m.group(1))) continue;
      return '${m.group(1)}${m.group(2)}';
    }
    return null;
  }

  static AssessmentType _inferMoodleType(String name) {
    final l = name.toLowerCase();
    if (l.contains('final')) return AssessmentType.finalExam;
    if (l.contains('midterm')) return AssessmentType.midtermExam;
    if (l.contains('quiz')) return AssessmentType.onlineQuiz;
    if (l.contains('lab') || l.contains('experiment')) {
      return AssessmentType.labAssessment;
    }
    return AssessmentType.assignment;
  }

  static String _epochToDateIso(int epoch) {
    final d = DateTime.fromMillisecondsSinceEpoch(epoch * 1000).toLocal();
    return '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }

  static String _epochToLocalHm(int epoch) {
    final d = DateTime.fromMillisecondsSinceEpoch(epoch * 1000).toLocal();
    return '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }

  static String _epochToUtcIso(int epoch) =>
      DateTime.fromMillisecondsSinceEpoch(epoch * 1000, isUtc: true).toIso8601String();
}
