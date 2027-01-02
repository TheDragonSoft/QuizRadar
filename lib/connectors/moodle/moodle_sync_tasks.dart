import 'dart:math' as math;

import 'package:dio/dio.dart';

import '../../core/models/models.dart';
import '../connector.dart';
import 'moodle_assignment_discovery.dart';
import 'moodle_errors.dart';
import 'moodle_grade_mapper.dart';
import 'moodle_mappers.dart';
import 'moodle_sync_cache.dart';

typedef MoodleWsCaller = Future<dynamic> Function({
  required String baseUrl,
  required String token,
  required String function,
  Map<String, dynamic> params,
  CancelToken? cancelToken,
});

/// Concurrency, bounded transient retry, batched assignment discovery with
/// per-course fallback, gradebook pre-flight, and submission-status pruning.
class MoodleSyncTasks {
  static const int maxConcurrent = 8;
  static const Duration submissionLookback = Duration(days: 60);
  static const Duration transientRetryDelay = Duration(milliseconds: 350);

  /// Executes a read-only WS call with 1 bounded retry on transient 5xx/timeout,
  /// never retrying auth failures, offline errors, disabled modules, or server bugs.
  static Future<dynamic> callReadOnlyWithRetry({
    required MoodleWsCaller callWs,
    required String baseUrl,
    required String token,
    required String function,
    Map<String, dynamic> params = const {},
    CancelToken? cancelToken,
  }) async {
    try {
      return await callWs(
        baseUrl: baseUrl, token: token, function: function,
        params: params, cancelToken: cancelToken,
      );
    } on MoodleException catch (e) {
      if (!e.isRetryableTransient || (cancelToken?.isCancelled ?? false)) rethrow;
      await Future<void>.delayed(transientRetryDelay);
      throwIfCancelled(cancelToken, baseUrl);
      return callWs(
        baseUrl: baseUrl, token: token, function: function,
        params: params, cancelToken: cancelToken,
      );
    }
  }

  static bool isWithinSubmissionLookback(String? dateIso, DateTime nowUtc) {
    if (dateIso == null || dateIso.trim().isEmpty) return true;
    final parsed = DateTime.tryParse(dateIso.trim());
    if (parsed == null) return true;
    final dueUtc = parsed.isUtc
        ? parsed
        : DateTime.utc(parsed.year, parsed.month, parsed.day, 23, 59, 59);
    return !dueUtc.isBefore(nowUtc.toUtc().subtract(submissionLookback));
  }

  static bool shouldEnrichSubmission(Assessment assessment, DateTime nowUtc) =>
      assessment.moodleAssignId != null &&
      isWithinSubmissionLookback(assessment.dateIso, nowUtc);

  /// Wave 1: fetches batched assignments (with per-course isolation fallback on
  /// server error/timeout), quizzes, forums list, and per-course gradebooks
  /// concurrently so `brokenGradebookCourses` and `grades` are ready before Wave 2.
  static Future<({
    List<Assessment> baseAssignments,
    List<Assessment> quizzes,
    List<Map<String, dynamic>> rawForums,
    List<GradeItem> grades,
    Set<int> brokenGradebookCourses,
    Map<int, AssignmentCacheEntry> assignWatermarks,
    Map<int, QuizCacheEntry> quizWatermarks,
    MoodleException? authEx,
  })> fetchDiscoveryAndGradesWave({
    required MoodleWsCaller callWs,
    required String cleanBase,
    required String token,
    required int userId,
    required List<int> courseIds,
    required Map<int, Course> byMoodleId,
    required String nowIso,
    required List<String> errors,
    required List<String> notes,
    Set<int> knownBrokenCourseIds = const {},
    CancelToken? cancelToken,
  }) async {
    MoodleException? authEx;
    final idxByCid = {for (var i = 0; i < courseIds.length; i++) courseIds[i]: i};
    final assignsByCourse = List<List<Assessment>>.generate(courseIds.length, (_) => const []);
    final gradesByCourse = List<List<GradeItem>>.generate(courseIds.length, (_) => const []);
    final quizzes = <Assessment>[];
    final rawForums = <Map<String, dynamic>>[];
    final brokenGradebookCourses = <int>{};
    final assignWatermarks = <int, AssignmentCacheEntry>{};
    final quizWatermarks = <int, QuizCacheEntry>{};
    final cParams = {for (var i = 0; i < courseIds.length; i++) 'courseids[$i]': courseIds[i]};

    final healthyCids = [for (final c in courseIds) if (!knownBrokenCourseIds.contains(c)) c];
    final isolatedCids = [for (final c in courseIds) if (knownBrokenCourseIds.contains(c)) c];

    var needsAssignFallback = false;
    Future<void> runSingleAssign(int cid) async {
      final ex = await MoodleAssignmentDiscovery.fetchSingleCourse(
        callWs: callWs, cleanBase: cleanBase, token: token, cid: cid,
        byMoodleId: byMoodleId, idxByCid: idxByCid, nowIso: nowIso,
        assignsByCourse: assignsByCourse, assignWatermarks: assignWatermarks,
        errors: errors, notes: notes, cancelToken: cancelToken,
      );
      if (ex != null) authEx ??= ex;
    }

    final tasks = <Future<void> Function()>[
      if (healthyCids.length > 1)
        () async {
          final res = await MoodleAssignmentDiscovery.tryBatch(
            callWs: callWs, cleanBase: cleanBase, token: token,
            healthyCids: healthyCids, byMoodleId: byMoodleId, idxByCid: idxByCid,
            nowIso: nowIso, assignsByCourse: assignsByCourse,
            assignWatermarks: assignWatermarks, errors: errors, notes: notes,
            cancelToken: cancelToken,
          );
          if (res.authEx != null) authEx ??= res.authEx;
          if (res.needsFallback) needsAssignFallback = true;
        }
      else if (healthyCids.length == 1)
        () => runSingleAssign(healthyCids.first),
      for (final cid in isolatedCids) () => runSingleAssign(cid),
      () async {
        try {
          final rawQuizzes = await callReadOnlyWithRetry(
            callWs: callWs, baseUrl: cleanBase, token: token,
            function: 'mod_quiz_get_quizzes_by_courses', params: cParams,
            cancelToken: cancelToken,
          );
          if (rawQuizzes is Map<String, dynamic>) {
            for (final q in (rawQuizzes['quizzes'] as List<dynamic>? ?? const [])
                .whereType<Map<String, dynamic>>()) {
              final qid = (q['id'] as num?)?.toInt();
              if (qid != null) {
                quizWatermarks[qid] = QuizCacheEntry(
                  timeModified: (q['timemodified'] as num?)?.toInt() ?? 0,
                  closeEpoch: (q['timeclose'] as num?)?.toInt() ?? 0,
                );
              }
            }
            quizzes.addAll(MoodleMappers.mapQuizzes(
              rawQuizzes: rawQuizzes, byMoodleId: byMoodleId, cleanBase: cleanBase, nowIso: nowIso,
            ));
          }
        } on MoodleException catch (e) {
          if (e.isAuthExpired) { authEx ??= e; }
          else if (e.isModuleDisabled) {
            addUnique(notes, 'Moodle quizzes are disabled on this server; assignments and grades synced.');
          } else if (e.isServerError) { addUnique(notes, e.message); }
          else { addUnique(errors, e.message); }
        } catch (e) {
          if (!isCancelled(e, cancelToken)) addUnique(errors, 'Could not sync Moodle quizzes. Try syncing again.');
        }
      },
      () async {
        try {
          final raw = await callReadOnlyWithRetry(
            callWs: callWs, baseUrl: cleanBase, token: token,
            function: 'mod_forum_get_forums_by_courses', params: cParams,
            cancelToken: cancelToken,
          );
          if (raw is List) rawForums.addAll(raw.whereType<Map<String, dynamic>>());
        } on MoodleException catch (e) {
          if (e.isAuthExpired) { authEx ??= e; }
          else if (e.isModuleDisabled || e.isServerError) { addUnique(notes, e.message); }
          else { addUnique(errors, e.message); }
        } catch (e) {
          if (!isCancelled(e, cancelToken)) addUnique(errors, 'Could not sync Moodle forums. Try syncing again.');
        }
      },
      for (var i = 0; i < courseIds.length; i++)
        () async {
          final idx = i;
          final cid = courseIds[i];
          final course = byMoodleId[cid]!;
          if (knownBrokenCourseIds.contains(cid)) {
            if (brokenGradebookCourses.add(cid)) {
              addUnique(notes, brokenGradebookNote(course.displayName));
            }
            return;
          }
          try {
            final rawGrades = await callReadOnlyWithRetry(
              callWs: callWs, baseUrl: cleanBase, token: token,
              function: 'gradereport_user_get_grade_items',
              params: {'courseid': cid, 'userid': userId},
              cancelToken: cancelToken,
            );
            if (rawGrades is Map<String, dynamic>) {
              gradesByCourse[idx] = MoodleGradeMapper.mapGrades(
                rawGrades: rawGrades, course: course, nowIso: nowIso, userId: userId,
              );
            }
          } on MoodleException catch (e) {
            if (e.isAuthExpired) { authEx ??= e; }
            else if (e.isModuleDisabled) { addUnique(notes, e.message); }
            else if (e.isServerError) {
              if (brokenGradebookCourses.add(cid)) {
                addUnique(notes, brokenGradebookNote(course.displayName));
              }
            } else {
              addUnique(errors, 'Grades (${course.displayName}): ${e.message}');
            }
          } catch (e) {
            if (!isCancelled(e, cancelToken)) {
              addUnique(errors, 'Could not sync grades for ${course.displayName}. Try syncing again.');
            }
          }
        },
    ];

    await runTaskPool(tasks, cancelToken: cancelToken, shouldAbort: () => authEx != null);

    // Run per-course fallback in a separate non-nested pool so total in-flight
    // HTTP requests never exceed maxConcurrent (8).
    if (needsAssignFallback && authEx == null && !(cancelToken?.isCancelled ?? false)) {
      await runTaskPool(
        [for (final cid in healthyCids) () => runSingleAssign(cid)],
        cancelToken: cancelToken,
        shouldAbort: () => authEx != null,
      );
    }

    final seenAssign = <String>{};
    final baseAssignments = <Assessment>[];
    for (final list in assignsByCourse) {
      for (final a in list) {
        if (seenAssign.add(a.id)) baseAssignments.add(a);
      }
    }

    return (
      baseAssignments: baseAssignments,
      quizzes: quizzes,
      rawForums: rawForums,
      grades: [for (final list in gradesByCourse) ...list],
      brokenGradebookCourses: brokenGradebookCourses,
      assignWatermarks: assignWatermarks,
      quizWatermarks: quizWatermarks,
      authEx: authEx,
    );
  }

  static Future<void> runTaskPool(
    List<Future<void> Function()> tasks, {
    int concurrency = maxConcurrent,
    CancelToken? cancelToken,
    bool Function()? shouldAbort,
  }) async {
    if (tasks.isEmpty) return;
    var nextIndex = 0;
    final workers = math.min(concurrency, tasks.length);
    Future<void> worker() async {
      while (true) {
        if ((cancelToken?.isCancelled ?? false) || (shouldAbort?.call() ?? false)) return;
        final idx = nextIndex++;
        if (idx >= tasks.length) return;
        await tasks[idx]();
      }
    }
    await Future.wait([for (var i = 0; i < workers; i++) worker()]);
  }

  static String brokenGradebookNote(String courseDisplayName) =>
      'Moodle returned a server gradebook error for $courseDisplayName; its assignments and announcements still synced.';

  static void addUnique(List<String> list, String value) {
    if (!list.contains(value)) list.add(value);
  }

  static bool isCancelled(Object error, CancelToken? token) =>
      (token?.isCancelled ?? false) ||
      (error is DioException && error.type == DioExceptionType.cancel);

  static void throwIfCancelled(CancelToken? token, String path) {
    if (token?.isCancelled ?? false) {
      throw DioException.requestCancelled(
        requestOptions: RequestOptions(path: path),
        reason: 'Moodle sync cancelled',
      );
    }
  }

  static SyncPayload authFailure(MoodleException e) =>
      SyncPayload(errors: [e.message], errorKind: e.kind);
}
