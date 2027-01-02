import 'package:dio/dio.dart';

import '../../core/models/models.dart';
import '../../core/parse/announcement_parser.dart';
import '../connector.dart';
import 'moodle_api_transport.dart';
import 'moodle_enrichment.dart';
import 'moodle_incremental_waves.dart';
import 'moodle_mappers.dart';
import 'moodle_sync_cache.dart';
import 'moodle_sync_tasks.dart';

export 'moodle_api_transport.dart' show MoodleException;
export 'moodle_mappers.dart' show MoodleSiteInfo;
export 'moodle_sync_cache.dart' show MoodleSyncCache;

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
    baseUrl: baseUrl, username: username, password: password, service: service,
  );

  Future<dynamic> callWs({
    required String baseUrl,
    required String token,
    required String function,
    Map<String, dynamic> params = const {},
    CancelToken? cancelToken,
  }) => _transport.callWs(
    baseUrl: baseUrl, token: token, function: function,
    params: params, cancelToken: cancelToken,
  );

  /// Validates a Moodle mobile webservice security key directly (`UC-05.1`).
  Future<MoodleSiteInfo> fetchSiteInfo({
    required String baseUrl,
    required String token,
    CancelToken? cancelToken,
  }) async {
    final raw = await MoodleSyncTasks.callReadOnlyWithRetry(
      callWs: callWs, baseUrl: baseUrl, token: token,
      function: 'core_webservice_get_site_info', cancelToken: cancelToken,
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
    List<ForumPost> previousForumPosts = const [],
    MoodleSyncCache? previousCache,
    bool manual = false,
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
      return SyncPayload(courses: courses, errors: errors, errorKind: ConnectorErrorKind.transient);
    } catch (_) {
      errors.add('Could not load your Moodle courses right now. Try syncing again.');
      return SyncPayload(courses: courses, errors: errors, errorKind: ConnectorErrorKind.transient);
    }
    if (byMoodleId.isEmpty) return SyncPayload(courses: courses, errors: errors);

    final courseIds = byMoodleId.keys.toList();
    final knownBroken = (!manual && previousCache != null)
        ? previousCache.activeBrokenGradebookCourses(nowUtc)
        : const <int>{};

    // Wave 1: batched assignments (with fallback), quizzes, forums, and gradebooks.
    MoodleSyncTasks.throwIfCancelled(cancelToken, cleanBase);
    final wave1 = await MoodleSyncTasks.fetchDiscoveryAndGradesWave(
      callWs: callWs, cleanBase: cleanBase, token: token, userId: userId,
      courseIds: courseIds, byMoodleId: byMoodleId, nowIso: nowIso,
      errors: errors, notes: notes, knownBrokenCourseIds: knownBroken,
      cancelToken: cancelToken,
    );
    MoodleSyncTasks.throwIfCancelled(cancelToken, cleanBase);
    if (wave1.authEx != null) return MoodleSyncTasks.authFailure(wave1.authEx!);

    // Wave 2: gradebook-first pre-enrichment + incremental delta enrichment.
    final wave2 = await MoodleIncrementalWaves.runWave2Incremental(
      callWs: callWs, cleanBase: cleanBase, token: token, userId: userId,
      nowUtc: nowUtc, byMoodleId: byMoodleId,
      moodleIdByCourseId: moodleIdByCourseId,
      baseAssignments: wave1.baseAssignments, quizzes: wave1.quizzes,
      rawForums: wave1.rawForums, grades: wave1.grades,
      wave1BrokenCourses: wave1.brokenGradebookCourses,
      assignWatermarks: wave1.assignWatermarks,
      quizWatermarks: wave1.quizWatermarks,
      previousSubmissionStatuses: previousSubmissionStatuses,
      previousForumPosts: previousForumPosts, previousCache: previousCache,
      errors: errors, notes: notes, cancelToken: cancelToken,
    );
    MoodleSyncTasks.throwIfCancelled(cancelToken, cleanBase);
    if (wave2.authEx != null) return MoodleSyncTasks.authFailure(wave2.authEx!);

    final assessments = <Assessment>[...wave2.authoritative];
    if (parseForumAnnouncements && wave2.forumPosts.isNotEmpty) {
      final merged = ScheduleData(
        courses: courses.isNotEmpty ? courses : existingSchedule.courses,
        slots: existingSchedule.slots,
      );
      final parsed = _parser.parseBatch(
        MoodleMappers.forumPostsToRawEmails(wave2.forumPosts, fallbackNowUtc: nowUtc),
        schedule: merged, refDate: nowUtc.toLocal(),
      );
      assessments.addAll(MoodleEnrichment.deduplicateForumAssessments(
        forumAssessments: parsed.assessments, authoritative: wave2.authoritative,
      ));
    }

    return SyncPayload(
      courses: courses, assessments: assessments, grades: wave1.grades,
      forumPosts: wave2.forumPosts, errors: errors, notes: notes,
      syncCacheJson: wave2.nextCache.encode(),
    );
  }
}
