import 'dart:math' as math;

import 'package:dio/dio.dart';

import '../../core/models/models.dart';
import '../connector.dart';
import 'moodle_api_transport.dart';
import 'moodle_grade_mapper.dart';
import 'moodle_mappers.dart';

typedef MoodleWsCaller = Future<dynamic> Function({
  required String baseUrl,
  required String token,
  required String function,
  Map<String, dynamic> params,
  CancelToken? cancelToken,
});

/// Concurrency, cancellation, parallel discovery, and submission-status
/// pruning helpers for `MoodleClient` (`UC-05.4`, `UC-10.1`).
class MoodleSyncTasks {
  static const int maxConcurrent = 6;
  static const Duration submissionLookback = Duration(days: 60);

  /// Only queries `mod_assign_get_submission_status` for undated, upcoming, or
  /// recently-due (last 60 days) assignments. Older historical assignments
  /// preserve their prior status without hammering university servers.
  static bool shouldEnrichSubmission(Assessment assessment, DateTime nowUtc) {
    if (assessment.moodleAssignId == null) return false;
    final dateIso = assessment.dateIso;
    if (dateIso == null || dateIso.trim().isEmpty) return true;
    final parsed = DateTime.tryParse(dateIso.trim());
    if (parsed == null) return true;
    final dueUtc = parsed.isUtc
        ? parsed
        : DateTime.utc(parsed.year, parsed.month, parsed.day, 23, 59, 59);
    return !dueUtc.isBefore(nowUtc.toUtc().subtract(submissionLookback));
  }

  /// Runs assignments, quizzes, and forum lists concurrently in a single round-trip wave.
  static Future<({
    List<Assessment> baseAssignments,
    List<Assessment> quizzes,
    List<Map<String, dynamic>> rawForums,
    MoodleException? authEx,
  })> fetchDiscoveryWave({
    required MoodleWsCaller callWs,
    required String cleanBase,
    required String token,
    required Map<String, dynamic> cParams,
    required Map<int, Course> byMoodleId,
    required String nowIso,
    required List<String> errors,
    required List<String> notes,
    CancelToken? cancelToken,
  }) async {
    MoodleException? authEx;
    final baseAssignments = <Assessment>[];
    final quizzes = <Assessment>[];
    final rawForums = <Map<String, dynamic>>[];

    await Future.wait([
      () async {
        try {
          final rawAssign = await callWs(
            baseUrl: cleanBase, token: token,
            function: 'mod_assign_get_assignments', params: cParams,
            cancelToken: cancelToken,
          );
          if (rawAssign is Map<String, dynamic>) {
            for (final cObj in (rawAssign['courses'] as List<dynamic>? ?? const []).whereType<Map<String, dynamic>>()) {
              final course = byMoodleId[(cObj['id'] as num?)?.toInt()];
              if (course == null) continue;
              for (final a in (cObj['assignments'] as List<dynamic>? ?? const []).whereType<Map<String, dynamic>>()) {
                final m = MoodleMappers.mapAssignment(raw: a, course: course, cleanBase: cleanBase, nowIso: nowIso);
                if (m != null) baseAssignments.add(m);
              }
            }
          }
        } on MoodleException catch (e) {
          if (e.isAuthExpired) { authEx ??= e; } else { errors.add(e.message); }
        } catch (e) {
          if (!isCancelled(e, cancelToken)) errors.add('Assignments: $e');
        }
      }(),
      () async {
        try {
          final rawQuizzes = await callWs(
            baseUrl: cleanBase, token: token,
            function: 'mod_quiz_get_quizzes_by_courses', params: cParams,
            cancelToken: cancelToken,
          );
          if (rawQuizzes is Map<String, dynamic>) {
            quizzes.addAll(MoodleMappers.mapQuizzes(
              rawQuizzes: rawQuizzes, byMoodleId: byMoodleId, cleanBase: cleanBase, nowIso: nowIso,
            ));
          }
        } on MoodleException catch (e) {
          if (e.isAuthExpired) { authEx ??= e; }
          else if (e.isModuleDisabled) {
            notes.add('Moodle quizzes are disabled on this server; assignments and grades synced.');
          } else {
            errors.add(e.message);
          }
        } catch (e) {
          if (!isCancelled(e, cancelToken)) {
            errors.add('Quizzes: $e');
          }
        }
      }(),
      () async {
        try {
          final raw = await callWs(
            baseUrl: cleanBase, token: token,
            function: 'mod_forum_get_forums_by_courses', params: cParams,
            cancelToken: cancelToken,
          );
          if (raw is List) rawForums.addAll(raw.whereType<Map<String, dynamic>>());
        } on MoodleException catch (e) {
          if (e.isAuthExpired) { authEx ??= e; } else { errors.add(e.message); }
        } catch (e) {
          if (!isCancelled(e, cancelToken)) errors.add('Forums: $e');
        }
      }(),
    ]);

    return (
      baseAssignments: baseAssignments,
      quizzes: quizzes,
      rawForums: rawForums,
      authEx: authEx,
    );
  }

  /// Runs [tasks] using a bounded sliding worker pool (at most [concurrency]
  /// active at once), stopping immediately on [cancelToken] or [shouldAbort].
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
        if ((cancelToken?.isCancelled ?? false) || (shouldAbort?.call() ?? false)) {
          return;
        }
        final idx = nextIndex++;
        if (idx >= tasks.length) return;
        await tasks[idx]();
      }
    }

    await Future.wait([for (var i = 0; i < workers; i++) worker()]);
  }

  static Future<Assessment> enrichSubmission({
    required MoodleWsCaller callWs,
    required String baseUrl,
    required String token,
    required int userId,
    required Assessment assessment,
    required SubmissionStatus? previousStatus,
    required List<String> errors,
    CancelToken? cancelToken,
  }) async {
    if (assessment.moodleAssignId == null) return assessment;
    try {
      final raw = await callWs(
        baseUrl: baseUrl, token: token,
        function: 'mod_assign_get_submission_status',
        params: {'assignid': assessment.moodleAssignId, 'userid': userId},
        cancelToken: cancelToken,
      );
      if (raw is! Map<String, dynamic>) {
        return previousStatus != null
            ? assessment.copyWith(submissionStatus: previousStatus)
            : assessment;
      }
      return MoodleMappers.applySubmissionStatus(assessment, raw);
    } on MoodleException {
      rethrow;
    } catch (e) {
      if (isCancelled(e, cancelToken)) return assessment;
      errors.add('Could not check submission status for ${assessment.title}.');
      return previousStatus != null
          ? assessment.copyWith(submissionStatus: previousStatus)
          : assessment;
    }
  }

  static Future<List<GradeItem>> fetchCourseGrades({
    required MoodleWsCaller callWs,
    required String cleanBase,
    required String token,
    required int mCourseId,
    required int userId,
    required Course course,
    required String nowIso,
    CancelToken? cancelToken,
  }) async {
    final rawGrades = await callWs(
      baseUrl: cleanBase, token: token,
      function: 'gradereport_user_get_grade_items',
      params: {'courseid': mCourseId, 'userid': userId},
      cancelToken: cancelToken,
    );
    if (rawGrades is! Map<String, dynamic>) return const [];
    return MoodleGradeMapper.mapGrades(
      rawGrades: rawGrades,
      course: course,
      nowIso: nowIso,
      userId: userId,
    );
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
