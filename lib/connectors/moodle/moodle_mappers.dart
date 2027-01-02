import '../../core/models/models.dart';
import '../../core/parse/parse_models.dart';
import 'moodle_course_mapper.dart';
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
  }) => MoodleCourseMapper.mapCourses(
    rawCourses: rawCourses,
    existingSchedule: existingSchedule,
  );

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
      type: MoodleCourseMapper.inferAssignmentType(name),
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
            2000,
          ),
          modifiedEpoch: (d['timemodified'] as num? ?? d['created'] as num?)?.toInt() ?? 0,
          replyCount: (d['numreplies'] as num?)?.toInt() ?? 0,
          url: '$cleanBase/mod/forum/discuss.php?d=$discId',
        ),
      );
    }
    return posts;
  }

  static Assessment applyExtensionEpoch(Assessment assessment, int extDue) {
    if (extDue <= 0) return assessment;
    var clearStaleCutoff = false;
    if (assessment.cutoffIso != null) {
      final existingCutoff = DateTime.tryParse(assessment.cutoffIso!);
      final extUtc =
          DateTime.fromMillisecondsSinceEpoch(extDue * 1000, isUtc: true);
      if (existingCutoff != null && !existingCutoff.toUtc().isAfter(extUtc)) {
        clearStaleCutoff = true;
      }
    }
    return assessment.copyWith(
      dateIso: _epochToDateIso(extDue),
      startTime: _epochToLocalHm(extDue),
      clearCutoffIso: clearStaleCutoff,
      provenanceNote: 'Synced directly from Moodle assignment (deadline extended).',
      lifecycleState:
          assessment.lifecycleState == AssessmentLifecycleState.undated
              ? AssessmentLifecycleState.scheduled
              : null,
    );
  }

  static int extractExtensionEpoch(Map<String, dynamic> raw) {
    final lastAttempt = raw['lastattempt'] as Map<String, dynamic>?;
    return (lastAttempt?['extensionduedate'] as num?)?.toInt() ?? 0;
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
    final extDue = extractExtensionEpoch(raw);

    return applyExtensionEpoch(assessment, extDue).copyWith(
      submissionStatus: SubmissionStatus.fromMoodle(
        subStatusRaw,
        gradingStatus: gradingStatus,
        hasSubmissionBlock: submission != null,
      ),
      gradingStatus: gradingStatus,
    );
  }

  static List<RawEmail> forumPostsToRawEmails(
    List<ForumPost> posts, {
    DateTime? fallbackNowUtc,
  }) => [
    for (final p in posts)
      RawEmail(
        id: 'moodle:forum_ann:${_stripForumPrefix(p.id)}',
        subject: p.subject,
        from: p.author ?? 'Moodle',
        date: p.modifiedEpoch > 0
            ? DateTime.fromMillisecondsSinceEpoch(
                p.modifiedEpoch * 1000,
                isUtc: true,
              ).toIso8601String()
            : (fallbackNowUtc ?? DateTime.now()).toUtc().toIso8601String(),
        body: p.message,
        courseIdHint: p.courseId,
        sourceUrl: p.url,
        source: AssessmentSource.moodle,
      ),
  ];

  static String _stripForumPrefix(String id) =>
      id.startsWith('moodle:forum:') ? id.substring('moodle:forum:'.length) : id;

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
