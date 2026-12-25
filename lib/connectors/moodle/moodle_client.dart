import 'package:dio/dio.dart';

import '../../core/models/models.dart';
import '../../core/parse/announcement_parser.dart';
import '../connector.dart';
import 'moodle_api_transport.dart';
import 'moodle_grade_mapper.dart';
import 'moodle_mappers.dart';
import 'moodle_sync_tasks.dart';

export 'moodle_api_transport.dart' show MoodleException;
export 'moodle_mappers.dart' show MoodleSiteInfo;

/// Resilient Moodle Mobile Web Services coordinator (`UC-05.1`–`05.6`).
class MoodleClient {
  MoodleClient({Dio? dio, AnnouncementParser? parser})
    : _transport = MoodleApiTransport(dio: dio),
      _parser = parser ?? const AnnouncementParser();

  final MoodleApiTransport _transport;
  final AnnouncementParser _parser;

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
    CancelToken? cancelToken,
  }) => _transport.callWs(
    baseUrl: baseUrl,
    token: token,
    function: function,
    params: params,
    cancelToken: cancelToken,
  );

  /// Validates a Moodle mobile webservice security key directly (`UC-05.1`).
  Future<MoodleSiteInfo> fetchSiteInfo({
    required String baseUrl,
    required String token,
    CancelToken? cancelToken,
  }) async {
    final raw = await callWs(
      baseUrl: baseUrl,
      token: token,
      function: 'core_webservice_get_site_info',
      cancelToken: cancelToken,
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
    CancelToken? cancelToken,
  }) async {
    final cleanBase = normalizeBaseUrl(baseUrl);
    final errors = <String>[];
    final notes = <String>[];
    final nowIso = nowUtc.toUtc().toIso8601String();

    MoodleSyncTasks.throwIfCancelled(cancelToken, cleanBase);
    int userId;
    try {
      userId = cachedUserId ??
          (await fetchSiteInfo(baseUrl: cleanBase, token: token, cancelToken: cancelToken)).userId;
    } on MoodleException catch (e) {
      return MoodleSyncTasks.authFailure(e);
    }

    // 1. Enrolled courses (abort immediately on AuthExpired to prevent lockout)
    MoodleSyncTasks.throwIfCancelled(cancelToken, cleanBase);
    final courses = <Course>[];
    final byMoodleId = <int, Course>{};
    try {
      final rawCourses = await callWs(
        baseUrl: cleanBase, token: token,
        function: 'core_enrol_get_users_courses', params: {'userid': userId},
        cancelToken: cancelToken,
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
      return MoodleSyncTasks.authFailure(e);
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) rethrow;
      errors.add('Courses: $e');
      return SyncPayload(
        courses: courses,
        errors: errors,
        errorKind: ConnectorErrorKind.transient,
      );
    } catch (e) {
      errors.add('Courses: $e');
      return SyncPayload(
        courses: courses,
        errors: errors,
        errorKind: ConnectorErrorKind.transient,
      );
    }
    if (byMoodleId.isEmpty) return SyncPayload(courses: courses, errors: errors);

    final courseIds = byMoodleId.keys.toList();
    final cParams = {for (var i = 0; i < courseIds.length; i++) 'courseids[$i]': courseIds[i]};

    // 2. Parallel discovery: assignments + quizzes + forums list simultaneously
    MoodleSyncTasks.throwIfCancelled(cancelToken, cleanBase);
    final discovery = await MoodleSyncTasks.fetchDiscoveryWave(
      callWs: callWs, cleanBase: cleanBase, token: token,
      cParams: cParams, byMoodleId: byMoodleId, nowIso: nowIso,
      errors: errors, notes: notes, cancelToken: cancelToken,
    );
    MoodleSyncTasks.throwIfCancelled(cancelToken, cleanBase);
    if (discovery.authEx != null) return MoodleSyncTasks.authFailure(discovery.authEx!);

    // 3. Unified bounded pool (concurrency 6): pruned submissions + grades + forum discussions
    MoodleException? authEx;
    final enrichedAssign = List<Assessment>.from(discovery.baseAssignments);
    final gradesByCourse = List<List<GradeItem>>.generate(courseIds.length, (_) => const []);
    final postsByForum = List<List<ForumPost>>.generate(discovery.rawForums.length, (_) => const []);
    final tasks = <Future<void> Function()>[];

    for (var i = 0; i < discovery.baseAssignments.length; i++) {
      final a = discovery.baseAssignments[i];
      if (!MoodleSyncTasks.shouldEnrichSubmission(a, nowUtc)) {
        final prev = previousSubmissionStatuses[a.id];
        if (prev != null) enrichedAssign[i] = a.copyWith(submissionStatus: prev);
        continue;
      }
      final idx = i;
      tasks.add(() async {
        try {
          enrichedAssign[idx] = await MoodleSyncTasks.enrichSubmission(
            callWs: callWs, baseUrl: cleanBase, token: token, userId: userId,
            assessment: a, previousStatus: previousSubmissionStatuses[a.id],
            errors: errors, cancelToken: cancelToken,
          );
        } on MoodleException catch (e) {
          if (e.isAuthExpired) { authEx ??= e; return; }
          errors.add(e.message);
          final prev = previousSubmissionStatuses[a.id];
          if (prev != null) enrichedAssign[idx] = a.copyWith(submissionStatus: prev);
        }
      });
    }

    for (var i = 0; i < courseIds.length; i++) {
      final idx = i;
      final mCourseId = courseIds[i];
      final course = byMoodleId[mCourseId]!;
      tasks.add(() async {
        try {
          gradesByCourse[idx] = await MoodleSyncTasks.fetchCourseGrades(
            callWs: callWs, cleanBase: cleanBase, token: token,
            mCourseId: mCourseId, userId: userId, course: course,
            nowIso: nowIso, cancelToken: cancelToken,
          );
        } on MoodleException catch (e) {
          if (e.isAuthExpired) { authEx ??= e; }
          else { errors.add('Grades (${course.displayName}): ${e.message}'); }
        } catch (e) {
          if (!MoodleSyncTasks.isCancelled(e, cancelToken)) {
            errors.add('Grades (${course.displayName}): $e');
          }
        }
      });
    }

    for (var i = 0; i < discovery.rawForums.length; i++) {
      final idx = i;
      final f = discovery.rawForums[i];
      final forumId = (f['id'] as num?)?.toInt();
      final course = byMoodleId[(f['course'] as num?)?.toInt()];
      if (forumId == null || course == null) continue;
      final fName = MoodleGradeMapper.stripHtml(f['name']?.toString() ?? 'Forum');
      tasks.add(() async {
        try {
          final rawDisc = await callWs(
            baseUrl: cleanBase, token: token,
            function: 'mod_forum_get_forum_discussions',
            params: {'forumid': forumId, 'perpage': 15},
            cancelToken: cancelToken,
          );
          if (rawDisc is Map<String, dynamic>) {
            postsByForum[idx] = MoodleMappers.mapDiscussions(
              rawDisc: rawDisc, course: course, forumName: fName, cleanBase: cleanBase,
            );
          }
        } on MoodleException catch (e) {
          if (e.isAuthExpired) { authEx ??= e; } else { errors.add(e.message); }
        } catch (e) {
          if (!MoodleSyncTasks.isCancelled(e, cancelToken)) {
            errors.add('Could not load one course forum ($fName).');
          }
        }
      });
    }

    await MoodleSyncTasks.runTaskPool(
      tasks, cancelToken: cancelToken, shouldAbort: () => authEx != null,
    );
    MoodleSyncTasks.throwIfCancelled(cancelToken, cleanBase);
    if (authEx != null) return MoodleSyncTasks.authFailure(authEx!);

    final assessments = <Assessment>[...enrichedAssign, ...discovery.quizzes];
    final grades = [for (final list in gradesByCourse) ...list];
    final forumPosts = [for (final list in postsByForum) ...list];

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
}
