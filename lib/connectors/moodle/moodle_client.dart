import 'package:dio/dio.dart';

import '../../core/models/models.dart';
import '../../core/parse/announcement_parser.dart';
import '../connector.dart';
import 'moodle_api_transport.dart';
import 'moodle_grade_mapper.dart';
import 'moodle_mappers.dart';

export 'moodle_api_transport.dart' show MoodleException;
export 'moodle_mappers.dart' show MoodleSiteInfo;

/// Resilient Moodle Mobile Web Services coordinator (`UC-05.1`–`05.6`).
class MoodleClient {
  MoodleClient({Dio? dio, AnnouncementParser? parser})
    : _transport = MoodleApiTransport(dio: dio),
      _parser = parser ?? const AnnouncementParser();

  final MoodleApiTransport _transport;
  final AnnouncementParser _parser;
  static const int _maxConcurrent = 4;

  static String normalizeBaseUrl(String raw) =>
      MoodleApiTransport.normalizeBaseUrl(raw);

  Future<String> loginWithPassword({
    required String baseUrl,
    required String username,
    required String password,
    String service = 'moodle_mobile_app',
  }) => _transport.loginWithPassword(
    baseUrl: baseUrl,
    username: username,
    password: password,
    service: service,
  );

  Future<dynamic> callWs({
    required String baseUrl,
    required String token,
    required String function,
    Map<String, dynamic> params = const {},
  }) => _transport.callWs(
    baseUrl: baseUrl,
    token: token,
    function: function,
    params: params,
  );

  /// Validates a Moodle mobile webservice security key directly (`UC-05.1`).
  Future<MoodleSiteInfo> fetchSiteInfo({
    required String baseUrl,
    required String token,
  }) async {
    final raw = await callWs(
      baseUrl: baseUrl,
      token: token,
      function: 'core_webservice_get_site_info',
    );
    if (raw is! Map<String, dynamic> || raw['userid'] == null) {
      throw const MoodleException(
        'Moodle returned an incomplete site profile.',
        kind: ConnectorErrorKind.invalidFormat,
      );
    }
    return MoodleSiteInfo(
      siteName: (raw['sitename'] as String? ?? 'Moodle').trim(),
      userId: (raw['userid'] as num).toInt(),
      fullName: (raw['fullname'] as String? ?? '').trim(),
      username: (raw['username'] as String? ?? '').trim(),
      siteUrl: normalizeBaseUrl((raw['siteurl'] as String?) ?? baseUrl),
    );
  }

  Future<SyncPayload> syncAll({
    required String baseUrl,
    required String token,
    required ScheduleData existingSchedule,
    required DateTime nowUtc,
    int? cachedUserId,
    Map<String, SubmissionStatus> previousSubmissionStatuses = const {},
    Set<int> ignoredMoodleCourseIds = const {},
    bool parseForumAnnouncements = false,
  }) async {
    final cleanBase = normalizeBaseUrl(baseUrl);
    final errors = <String>[];
    final notes = <String>[];
    final nowIso = nowUtc.toUtc().toIso8601String();

    int userId;
    try {
      userId = cachedUserId ??
          (await fetchSiteInfo(baseUrl: cleanBase, token: token)).userId;
    } on MoodleException catch (e) {
      return SyncPayload(errors: [e.message], errorKind: e.kind);
    }

    // 1. Enrolled courses (abort immediately on AuthExpired to prevent lockout)
    final courses = <Course>[];
    final byMoodleId = <int, Course>{};
    try {
      final rawCourses = await callWs(
        baseUrl: cleanBase, token: token,
        function: 'core_enrol_get_users_courses', params: {'userid': userId},
      );
      final mapped = MoodleMappers.mapCourses(
        rawCourses: rawCourses, existingSchedule: existingSchedule,
      );
      for (final c in mapped.courses) {
        if (c.moodleId != null && ignoredMoodleCourseIds.contains(c.moodleId)) continue;
        courses.add(c);
        if (c.moodleId != null) byMoodleId[c.moodleId!] = c;
      }
    } on MoodleException catch (e) {
      return SyncPayload(errors: [e.message], errorKind: e.kind);
    } catch (e) {
      errors.add('Courses: $e');
    }
    if (byMoodleId.isEmpty) return SyncPayload(courses: courses, errors: errors);

    final courseIds = byMoodleId.keys.toList();
    final cParams = {for (var i = 0; i < courseIds.length; i++) 'courseids[$i]': courseIds[i]};
    final assessments = <Assessment>[];
    final grades = <GradeItem>[];
    final forumPosts = <ForumPost>[];

    // 2. Assignments + submission statuses (bounded concurrency <= 4)
    try {
      final rawAssign = await callWs(
        baseUrl: cleanBase, token: token,
        function: 'mod_assign_get_assignments', params: cParams,
      ) as Map<String, dynamic>;
      final baseList = [
        for (final cObj in (rawAssign['courses'] as List<dynamic>? ?? const []).whereType<Map<String, dynamic>>())
          if (byMoodleId[(cObj['id'] as num?)?.toInt()] case final course?)
            for (final a in (cObj['assignments'] as List<dynamic>? ?? const []).whereType<Map<String, dynamic>>())
              if (MoodleMappers.mapAssignment(raw: a, course: course, cleanBase: cleanBase, nowIso: nowIso) case final m?) m,
      ];
      MoodleException? subAuthEx;
      assessments.addAll(await _runBounded(baseList, (a) async {
        if (subAuthEx != null) return a;
        try {
          return await _enrichSubmission(cleanBase, token, userId, a, previousSubmissionStatuses[a.id], errors);
        } on MoodleException catch (e) {
          if (e.isAuthExpired) { subAuthEx = e; return a; }
          errors.add(e.message);
          return previousSubmissionStatuses[a.id] != null ? a.copyWith(submissionStatus: previousSubmissionStatuses[a.id]) : a;
        }
      }));
      if (subAuthEx != null) return SyncPayload(errors: [subAuthEx!.message], errorKind: subAuthEx!.kind);
    } on MoodleException catch (e) {
      if (e.isAuthExpired) return SyncPayload(errors: [e.message], errorKind: e.kind);
      errors.add(e.message);
    } catch (e) {
      errors.add('Assignments: $e');
    }

    // 3. Quizzes (partial module tolerance `UC-05.6`)
    try {
      final rawQuizzes = await callWs(
        baseUrl: cleanBase, token: token,
        function: 'mod_quiz_get_quizzes_by_courses', params: cParams,
      ) as Map<String, dynamic>;
      assessments.addAll(MoodleMappers.mapQuizzes(
        rawQuizzes: rawQuizzes, byMoodleId: byMoodleId, cleanBase: cleanBase, nowIso: nowIso,
      ));
    } on MoodleException catch (e) {
      if (e.isAuthExpired) return SyncPayload(errors: [e.message], errorKind: e.kind);
      if (e.isModuleDisabled) {
        notes.add('Moodle quizzes are disabled on this server; assignments and grades synced.');
      } else {
        errors.add(e.message);
      }
    } catch (_) {
      notes.add('Moodle quizzes are disabled on this server; assignments and grades synced.');
    }

    // 4. Gradebook & attendance
    var authExpired = false;
    await _runBounded(courseIds, (mCourseId) async {
      if (authExpired) return;
      final course = byMoodleId[mCourseId]!;
      try {
        final rawGrades = await callWs(
          baseUrl: cleanBase, token: token,
          function: 'gradereport_user_get_grade_items',
          params: {'courseid': mCourseId, 'userid': userId},
        ) as Map<String, dynamic>;
        grades.addAll(MoodleGradeMapper.mapGrades(rawGrades: rawGrades, course: course, nowIso: nowIso));
      } on MoodleException catch (e) {
        if (e.isAuthExpired) { authExpired = true; errors.add(e.message); }
        else { errors.add('Grades (${course.displayName}): ${e.message}'); }
      } catch (e) {
        errors.add('Grades (${course.displayName}): $e');
      }
    });
    if (authExpired) return SyncPayload(errors: errors, errorKind: ConnectorErrorKind.authExpired);

    // 5. Forums & optional announcement extraction (`UC-05.4` step 5)
    try {
      final rawForums = await callWs(
        baseUrl: cleanBase, token: token,
        function: 'mod_forum_get_forums_by_courses', params: cParams,
      );
      if (rawForums is List) {
        MoodleException? forumAuthEx;
        await _runBounded(rawForums.whereType<Map<String, dynamic>>().toList(), (f) async {
          if (forumAuthEx != null) return;
          final forumId = (f['id'] as num?)?.toInt();
          final course = byMoodleId[(f['course'] as num?)?.toInt()];
          if (forumId == null || course == null) return;
          final fName = MoodleGradeMapper.stripHtml(f['name']?.toString() ?? 'Forum');
          try {
            final rawDisc = await callWs(
              baseUrl: cleanBase, token: token,
              function: 'mod_forum_get_forum_discussions',
              params: {'forumid': forumId, 'perpage': 15},
            ) as Map<String, dynamic>;
            forumPosts.addAll(MoodleMappers.mapDiscussions(
              rawDisc: rawDisc, course: course, forumName: fName, cleanBase: cleanBase,
            ));
          } on MoodleException catch (e) {
            if (e.isAuthExpired) { forumAuthEx = e; } else { errors.add(e.message); }
          } catch (_) {
            errors.add('Could not load one course forum ($fName).');
          }
        });
        if (forumAuthEx != null) return SyncPayload(errors: [forumAuthEx!.message], errorKind: forumAuthEx!.kind);
      }
    } on MoodleException catch (e) {
      if (e.isAuthExpired) return SyncPayload(errors: [e.message], errorKind: e.kind);
      errors.add(e.message);
    } catch (e) {
      errors.add('Forums: $e');
    }

    if (parseForumAnnouncements && forumPosts.isNotEmpty) {
      final merged = ScheduleData(
        courses: courses.isNotEmpty ? courses : existingSchedule.courses,
        slots: existingSchedule.slots,
      );
      final parsed = _parser.parseBatch(
        MoodleMappers.forumPostsToRawEmails(forumPosts),
        schedule: merged, refDate: nowUtc.toLocal(),
      );
      assessments.addAll(parsed.assessments);
    }

    return SyncPayload(
      courses: courses, assessments: assessments, grades: grades,
      forumPosts: forumPosts, errors: errors, notes: notes,
    );
  }

  Future<Assessment> _enrichSubmission(
    String baseUrl, String token, int userId, Assessment assessment,
    SubmissionStatus? previousStatus, List<String> errors,
  ) async {
    if (assessment.moodleAssignId == null) return assessment;
    try {
      final raw = await callWs(
        baseUrl: baseUrl, token: token,
        function: 'mod_assign_get_submission_status',
        params: {'assignid': assessment.moodleAssignId, 'userid': userId},
      ) as Map<String, dynamic>;
      return MoodleMappers.applySubmissionStatus(assessment, raw);
    } on MoodleException {
      rethrow;
    } catch (_) {
      errors.add('Could not check submission status for ${assessment.title}.');
      return previousStatus != null
          ? assessment.copyWith(submissionStatus: previousStatus)
          : assessment;
    }
  }

  static Future<List<R>> _runBounded<T, R>(
    List<T> items,
    Future<R> Function(T item) task,
  ) async {
    final results = <R>[];
    for (var i = 0; i < items.length; i += _maxConcurrent) {
      final end = (i + _maxConcurrent < items.length) ? i + _maxConcurrent : items.length;
      results.addAll(await Future.wait(items.sublist(i, end).map(task)));
    }
    return results;
  }
}
