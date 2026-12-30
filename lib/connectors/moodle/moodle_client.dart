import 'package:dio/dio.dart';

import '../../core/models/models.dart';
import '../../core/parse/announcement_parser.dart';
import '../connector.dart';
import 'moodle_api_transport.dart';
import 'moodle_enrichment.dart';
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
    final raw = await MoodleSyncTasks.callReadOnlyWithRetry(
      callWs: callWs,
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
    final moodleIdByCourseId = <String, int>{};
    try {
      final rawCourses = await MoodleSyncTasks.callReadOnlyWithRetry(
        callWs: callWs, baseUrl: cleanBase, token: token,
        function: 'core_enrol_get_users_courses', params: {'userid': userId},
        cancelToken: cancelToken,
      );
      final mapped = MoodleMappers.mapCourses(
        rawCourses: rawCourses, existingSchedule: existingSchedule,
      );
      for (final c in mapped.courses) {
        if (c.moodleId != null && ignoredMoodleCourseIds.contains(c.moodleId)) continue;
        courses.add(c);
        if (c.moodleId != null) {
          byMoodleId[c.moodleId!] = c;
          moodleIdByCourseId[c.id] = c.moodleId!;
        }
      }
    } on MoodleException catch (e) {
      return MoodleSyncTasks.authFailure(e);
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) rethrow;
      errors.add('Could not load your Moodle courses right now. Try syncing again.');
      return SyncPayload(
        courses: courses, errors: errors, errorKind: ConnectorErrorKind.transient,
      );
    } catch (_) {
      errors.add('Could not load your Moodle courses right now. Try syncing again.');
      return SyncPayload(
        courses: courses, errors: errors, errorKind: ConnectorErrorKind.transient,
      );
    }
    if (byMoodleId.isEmpty) return SyncPayload(courses: courses, errors: errors);

    final courseIds = byMoodleId.keys.toList();

    // 2. Wave 1: per-course assignments + quizzes + forums list + per-course grades
    MoodleSyncTasks.throwIfCancelled(cancelToken, cleanBase);
    final wave1 = await MoodleSyncTasks.fetchDiscoveryAndGradesWave(
      callWs: callWs, cleanBase: cleanBase, token: token, userId: userId,
      courseIds: courseIds, byMoodleId: byMoodleId, nowIso: nowIso,
      errors: errors, notes: notes, cancelToken: cancelToken,
    );
    MoodleSyncTasks.throwIfCancelled(cancelToken, cleanBase);
    if (wave1.authEx != null) return MoodleSyncTasks.authFailure(wave1.authEx!);

    // 3. Wave 2: pruned submission statuses (short-circuiting broken-gradebook courses),
    // pruned quiz attempts, and forum discussions in bounded pool (concurrency 8)
    MoodleException? authEx;
    final brokenCourses = Set<int>.from(wave1.brokenGradebookCourses);
    final enrichedAssign = List<Assessment>.from(wave1.baseAssignments);
    final enrichedQuizzes = List<Assessment>.from(wave1.quizzes);
    final postsByForum = List<List<ForumPost>>.generate(wave1.rawForums.length, (_) => const []);
    final tasks = <Future<void> Function()>[];

    for (var i = 0; i < wave1.baseAssignments.length; i++) {
      final a = wave1.baseAssignments[i];
      final mCid = a.courseId != null ? moodleIdByCourseId[a.courseId!] : null;
      if ((mCid != null && brokenCourses.contains(mCid)) ||
          !MoodleSyncTasks.shouldEnrichSubmission(a, nowUtc)) {
        final prev = previousSubmissionStatuses[a.id];
        if (prev != null) enrichedAssign[i] = a.copyWith(submissionStatus: prev);
        continue;
      }
      final idx = i;
      tasks.add(() async {
        if (mCid != null && brokenCourses.contains(mCid)) {
          final prev = previousSubmissionStatuses[a.id];
          if (prev != null) enrichedAssign[idx] = a.copyWith(submissionStatus: prev);
          return;
        }
        try {
          enrichedAssign[idx] = await MoodleEnrichment.enrichSubmission(
            callWs: callWs, baseUrl: cleanBase, token: token, userId: userId,
            assessment: a, previousStatus: previousSubmissionStatuses[a.id],
            errors: errors, cancelToken: cancelToken,
          );
        } on MoodleException catch (e) {
          if (e.isAuthExpired) { authEx ??= e; return; }
          if (e.isServerError) {
            if (mCid != null && brokenCourses.add(mCid)) {
              final label = byMoodleId[mCid]?.displayName ?? a.courseName ?? 'this course';
              MoodleSyncTasks.addUnique(notes, MoodleSyncTasks.brokenGradebookNote(label));
            }
          } else if (e.isModuleDisabled) {
            MoodleSyncTasks.addUnique(notes, e.message);
          } else {
            MoodleSyncTasks.addUnique(errors, e.message);
          }
          final prev = previousSubmissionStatuses[a.id];
          if (prev != null) enrichedAssign[idx] = a.copyWith(submissionStatus: prev);
        }
      });
    }

    for (var i = 0; i < wave1.quizzes.length; i++) {
      final q = wave1.quizzes[i];
      if (!MoodleEnrichment.shouldEnrichQuiz(q, nowUtc)) {
        final prev = previousSubmissionStatuses[q.id];
        if (prev != null) enrichedQuizzes[i] = q.copyWith(submissionStatus: prev);
        continue;
      }
      final idx = i;
      tasks.add(() async {
        try {
          enrichedQuizzes[idx] = await MoodleEnrichment.enrichQuizAttempt(
            callWs: callWs, baseUrl: cleanBase, token: token, userId: userId,
            quiz: q, previousStatus: previousSubmissionStatuses[q.id],
            cancelToken: cancelToken,
          );
        } on MoodleException catch (e) {
          if (e.isAuthExpired) authEx ??= e;
        }
      });
    }

    for (var i = 0; i < wave1.rawForums.length; i++) {
      final idx = i;
      final f = wave1.rawForums[i];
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
          if (e.isAuthExpired) { authEx ??= e; }
          else if (e.isModuleDisabled || e.isServerError) { MoodleSyncTasks.addUnique(notes, e.message); }
          else { MoodleSyncTasks.addUnique(errors, e.message); }
        } catch (e) {
          if (!MoodleSyncTasks.isCancelled(e, cancelToken)) {
            MoodleSyncTasks.addUnique(errors, 'Could not load one course forum ($fName).');
          }
        }
      });
    }

    await MoodleSyncTasks.runTaskPool(
      tasks, cancelToken: cancelToken, shouldAbort: () => authEx != null,
    );
    MoodleSyncTasks.throwIfCancelled(cancelToken, cleanBase);
    if (authEx != null) return MoodleSyncTasks.authFailure(authEx!);

    final authoritative = MoodleEnrichment.applyGradebookToAssessments(
      assessments: [...enrichedAssign, ...enrichedQuizzes],
      grades: wave1.grades,
    );
    final assessments = <Assessment>[...authoritative];
    final forumPosts = [for (final list in postsByForum) ...list];

    if (parseForumAnnouncements && forumPosts.isNotEmpty) {
      final merged = ScheduleData(
        courses: courses.isNotEmpty ? courses : existingSchedule.courses,
        slots: existingSchedule.slots,
      );
      final parsed = await _parser.parseBatchAsync(
        MoodleMappers.forumPostsToRawEmails(forumPosts, fallbackNowUtc: nowUtc),
        schedule: merged, refDate: nowUtc.toLocal(),
      );
      assessments.addAll(
        MoodleEnrichment.deduplicateForumAssessments(
          forumAssessments: parsed.assessments,
          authoritative: authoritative,
        ),
      );
    }

    return SyncPayload(
      courses: courses, assessments: assessments, grades: wave1.grades,
      forumPosts: forumPosts, errors: errors, notes: notes,
    );
  }
}
