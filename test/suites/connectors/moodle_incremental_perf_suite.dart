import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/connectors/moodle/moodle_client.dart';
import 'package:quizradar/core/db/in_memory_store.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/platform/notifications.dart';
import 'package:quizradar/platform/secure_store.dart';
import 'package:quizradar/state/app_controller.dart';

class _PerfAdapter implements HttpClientAdapter {
  _PerfAdapter(this.handler);

  final Future<({String body, int status, String contentType})> Function(
    RequestOptions o,
  ) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final res = await handler(options);
    return ResponseBody.fromString(
      res.body,
      res.status,
      headers: {Headers.contentTypeHeader: [res.contentType]},
    );
  }

  @override
  void close({bool force = false}) {}
}

class _MemSecrets extends SecureSecretStore {
  final _m = <String, String>{};
  @override Future<String?> readMoodleToken() async => _m['m'];
  @override Future<void> writeMoodleToken(String t) async => _m['m'] = t;
  @override Future<void> clearMoodleToken() async => _m.remove('m');
  @override Future<String?> readGmailAccessToken() async => null;
  @override Future<void> writeGmailAccessToken(String t) async {}
  @override Future<String?> readGmailRefreshToken() async => null;
  @override Future<void> writeGmailRefreshToken(String t) async {}
  @override Future<int?> readGmailExpiresAtEpoch() async => null;
  @override Future<void> writeGmailExpiresAtEpoch(int e) async {}
  @override Future<void> clearGmailTokens() async {}
  @override Future<String?> readGeminiApiKey() async => null;
  @override Future<void> writeGeminiApiKey(String k) async {}
  @override Future<void> clearGeminiApiKey() async {}
}

class _NoopNotifications extends NotificationService {
  @override
  Future<int> syncExamReminders(
    List<Assessment> assessments, {
    required bool enabled,
    DateTime? nowLocal,
    QuietHoursConfig config = const QuietHoursConfig(),
    List<Course> courses = const [],
  }) async => 0;

  @override
  Future<bool> notifyNewChanges(
    List<ChangeEvent> changes, {
    required bool enabled,
    QuietHoursConfig quietHours = const QuietHoursConfig(),
    List<Course> courses = const [],
    DateTime? nowLocal,
  }) async => false;
}

({String body, int status, String contentType}) _json(
  Object payload, {
  int status = 200,
}) => (
  body: jsonEncode(payload),
  status: status,
  contentType: Headers.jsonContentType,
);

List<int> _extractCourseIds(Map<String, dynamic> body) {
  final out = <int>[];
  for (var i = 0; body.containsKey('courseids[$i]'); i++) {
    final cid = (body['courseids[$i]'] as num?)?.toInt();
    if (cid != null) out.add(cid);
  }
  return out;
}

void main() {
  group('Moodle incremental sync performance & delta caching', () {
    test('cold vs incremental sync achieves >10x HTTP call reduction across 8 courses x 160 assignments x 24 quizzes x 16 forums', () async {
      final nowUtc = DateTime.utc(2026, 12, 20, 12, 0);
      final dueRecent = nowUtc.add(const Duration(days: 3)).millisecondsSinceEpoch ~/ 1000;
      final closedOld = nowUtc.subtract(const Duration(days: 20)).millisecondsSinceEpoch ~/ 1000;
      final modEpoch = nowUtc.subtract(const Duration(days: 5)).millisecondsSinceEpoch ~/ 1000;

      const courseCount = 8;
      const assignsPerCourse = 20; // 160 total
      const quizzesPerCourse = 3; // 24 total
      const forumsPerCourse = 2; // 16 total

      var phase2Graded = false;
      final callCounts = <String, int>{};

      final dio = Dio()
        ..httpClientAdapter = _PerfAdapter((opts) async {
          final body = opts.data as Map<String, dynamic>;
          final fn = body['wsfunction'] as String;
          callCounts[fn] = (callCounts[fn] ?? 0) + 1;
          switch (fn) {
            case 'core_enrol_get_users_courses':
              return _json([
                for (var c = 1; c <= courseCount; c++)
                  {'id': 100 + c, 'shortname': 'CS10$c', 'fullname': 'Course $c'},
              ]);
            case 'mod_assign_get_assignments':
              final cids = _extractCourseIds(body).toSet();
              return _json({
                'courses': [
                  for (var c = 1; c <= courseCount; c++)
                    if (cids.contains(100 + c))
                      {
                        'id': 100 + c,
                        'assignments': [
                          for (var a = 1; a <= assignsPerCourse; a++)
                            {
                              'id': c * 1000 + a,
                              'cmid': c * 10000 + a,
                              'name': 'Assignment $a',
                              'duedate': dueRecent,
                              'cutoffdate': 0,
                              'timemodified': modEpoch,
                            },
                        ],
                      },
                ],
              });
            case 'mod_quiz_get_quizzes_by_courses':
              return _json({
                'quizzes': [
                  for (var c = 1; c <= courseCount; c++)
                    for (var q = 1; q <= quizzesPerCourse; q++)
                      {
                        'id': c * 100 + q,
                        'course': 100 + c,
                        'coursemodule': c * 5000 + q,
                        'name': 'Quiz $q',
                        'timeopen': closedOld - 3600,
                        'timeclose': closedOld,
                        'timemodified': modEpoch,
                      },
                ],
              });
            case 'mod_forum_get_forums_by_courses':
              return _json([
                for (var c = 1; c <= courseCount; c++)
                  for (var f = 1; f <= forumsPerCourse; f++)
                    {
                      'id': c * 50 + f,
                      'course': 100 + c,
                      'name': 'Forum $f',
                      'timemodified': modEpoch,
                      'numdiscussions': 1,
                    },
              ]);
            case 'gradereport_user_get_grade_items':
              final cid = (body['courseid'] as num).toInt();
              final c = cid - 100;
              return _json({
                'usergrades': [
                  {
                    'userid': 42,
                    'gradeitems': [
                      if (phase2Graded)
                        for (var a = 1; a <= assignsPerCourse; a++)
                          {
                            'id': c * 10000 + a,
                            'itemtype': 'mod',
                            'itemmodule': 'assign',
                            'iteminstance': c * 1000 + a,
                            'cmid': c * 10000 + a,
                            'itemname': 'Assignment $a',
                            'graderaw': 9.5,
                            'grademax': 10,
                          },
                    ],
                  },
                ],
              });
            case 'mod_assign_get_submission_status':
              return _json({
                'lastattempt': {
                  'submission': {'status': 'submitted'},
                  'gradingstatus': phase2Graded ? 'graded' : 'notgraded',
                },
              });
            case 'mod_quiz_get_user_attempts':
              return _json({
                'attempts': [
                  {'state': 'finished', 'sumgrades': null},
                ],
              });
            case 'mod_forum_get_forum_discussions':
              final fid = (body['forumid'] as num).toInt();
              return _json({
                'discussions': [
                  {
                    'discussion': fid * 10 + 1,
                    'subject': 'Welcome post $fid',
                    'userfullname': 'Dr. Ada',
                    'timemodified': modEpoch,
                    'message': '<p>General course info</p>',
                  },
                ],
              });
            default:
              return _json({});
          }
        });

      final client = MoodleClient(dio: dio);

      // Cold baseline sync (nothing graded yet, no cache)
      final cold = await client.syncAll(
        baseUrl: 'https://lms.example.edu',
        token: 'SECRET_TOKEN_XYZ',
        existingSchedule: const ScheduleData(),
        nowUtc: nowUtc,
        cachedUserId: 42,
      );
      final coldTotal = callCounts.values.fold<int>(0, (s, v) => s + v);
      expect(callCounts['mod_assign_get_assignments'], 1); // Batched!
      expect(callCounts['mod_assign_get_submission_status'], 160);
      expect(callCounts['mod_quiz_get_user_attempts'], 24);
      expect(callCounts['mod_forum_get_forum_discussions'], 16);
      expect(coldTotal, 212); // 1+1+1+1+8+160+24+16
      expect(cold.syncCacheJson, isNotNull);
      // Privacy invariant: cache JSON never leaks token or URL.
      expect(cold.syncCacheJson, isNot(contains('SECRET_TOKEN_XYZ')));
      expect(cold.syncCacheJson, isNot(contains('lms.example.edu')));

      // Incremental sync (assignments graded in gradebook, quizzes closed >14d & submitted, forums unchanged)
      callCounts.clear();
      phase2Graded = true;
      final cache1 = MoodleSyncCache.decode(cold.syncCacheJson);
      final inc = await client.syncAll(
        baseUrl: 'https://lms.example.edu',
        token: 'SECRET_TOKEN_XYZ',
        existingSchedule: ScheduleData(courses: cold.courses),
        nowUtc: nowUtc,
        cachedUserId: 42,
        previousSubmissionStatuses: {for (final a in cold.assessments) a.id: a.submissionStatus},
        previousForumPosts: cold.forumPosts,
        previousCache: cache1,
      );
      final incTotal = callCounts.values.fold<int>(0, (s, v) => s + v);
      expect(callCounts['mod_assign_get_assignments'], 1);
      expect(callCounts['mod_assign_get_submission_status'] ?? 0, 0);
      expect(callCounts['mod_quiz_get_user_attempts'] ?? 0, 0);
      expect(callCounts['mod_forum_get_forum_discussions'] ?? 0, 0);
      expect(incTotal, 12); // 1 courses + 1 assigns + 1 quizzes + 1 forums + 8 grades
      expect(coldTotal / incTotal, greaterThan(10.0)); // 212 / 12 = 17.67x!
      expect(inc.assessments, hasLength(184));
      expect(inc.forumPosts, hasLength(16));
    });

    test('batched mod_assign_get_assignments falls back to per-course isolation on batch server error and respects 24h broken-gradebook TTL', () async {
      final nowUtc = DateTime.utc(2026, 12, 20, 12, 0);
      final dueEpoch = nowUtc.add(const Duration(days: 2)).millisecondsSinceEpoch ~/ 1000;
      final assignRequests = <List<int>>[];
      final gradeRequests = <int>[];

      final dio = Dio()
        ..httpClientAdapter = _PerfAdapter((opts) async {
          final body = opts.data as Map<String, dynamic>;
          final fn = body['wsfunction'] as String;
          switch (fn) {
            case 'core_enrol_get_users_courses':
              return _json([
                {'id': 1, 'shortname': 'CS101', 'fullname': 'Intro to CS'},
                {'id': 2, 'shortname': 'CS102', 'fullname': 'Broken Course'},
                {'id': 3, 'shortname': 'CS103', 'fullname': 'Algorithms'},
              ]);
            case 'mod_assign_get_assignments':
              final cids = _extractCourseIds(body);
              assignRequests.add(cids);
              if (cids.length > 1) {
                return _json({'exception': 'Error', 'message': 'Batch PHP crash'});
              }
              final cid = cids.single;
              if (cid == 2) {
                return _json({'exception': 'Error', 'message': 'Broken course PHP crash'});
              }
              return _json({
                'courses': [
                  {
                    'id': cid,
                    'assignments': [
                      {'id': cid * 100, 'cmid': cid * 1000, 'name': 'HW $cid', 'duedate': dueEpoch},
                    ],
                  },
                ],
              });
            case 'gradereport_user_get_grade_items':
              final cid = (body['courseid'] as num).toInt();
              gradeRequests.add(cid);
              if (cid == 2) {
                return _json({'exception': 'Error', 'message': 'Attempt to modify property "grade_item" on bool'});
              }
              return _json({'usergrades': []});
            case 'mod_assign_get_submission_status':
              return _json({'lastattempt': {'submission': {'status': 'new'}}});
            case 'mod_quiz_get_quizzes_by_courses':
              return _json({'quizzes': []});
            case 'mod_forum_get_forums_by_courses':
              return _json([]);
            default:
              return _json({});
          }
        });

      final client = MoodleClient(dio: dio);
      final p1 = await client.syncAll(
        baseUrl: 'https://lms.example.edu',
        token: 'tok',
        existingSchedule: const ScheduleData(),
        nowUtc: nowUtc,
        cachedUserId: 7,
      );

      // Tried 1 batch call [1, 2, 3], then fell back to per-course [1], [2], [3].
      expect(assignRequests.first, [1, 2, 3]);
      expect(assignRequests.skip(1).map((e) => e.single).toSet(), {1, 2, 3});
      expect(p1.assessments.map((a) => a.id).toSet(), {'moodle:assign:100', 'moodle:assign:300'});
      expect(p1.errors, isEmpty);
      expect(p1.notes, isNotEmpty);

      // Background sync 1 hour later: course 2 is excluded from gradebook calls & healthy batch!
      assignRequests.clear();
      gradeRequests.clear();
      final cache1 = MoodleSyncCache.decode(p1.syncCacheJson);
      await client.syncAll(
        baseUrl: 'https://lms.example.edu',
        token: 'tok',
        existingSchedule: ScheduleData(courses: p1.courses),
        nowUtc: nowUtc.add(const Duration(hours: 1)),
        cachedUserId: 7,
        previousCache: cache1,
        manual: false,
      );
      expect(gradeRequests.toSet(), {1, 3}); // Course 2 skipped within 24h TTL!

      // Manual sync bypasses 24h broken-gradebook TTL to allow re-probing.
      gradeRequests.clear();
      await client.syncAll(
        baseUrl: 'https://lms.example.edu',
        token: 'tok',
        existingSchedule: ScheduleData(courses: p1.courses),
        nowUtc: nowUtc.add(const Duration(hours: 1)),
        cachedUserId: 7,
        previousCache: cache1,
        manual: true,
      );
      expect(gradeRequests.toSet(), {1, 2, 3});

      // Background sync after 25h TTL expiry re-probes course 2 automatically.
      gradeRequests.clear();
      await client.syncAll(
        baseUrl: 'https://lms.example.edu',
        token: 'tok',
        existingSchedule: ScheduleData(courses: p1.courses),
        nowUtc: nowUtc.add(const Duration(hours: 25)),
        cachedUserId: 7,
        previousCache: cache1,
        manual: false,
      );
      expect(gradeRequests.toSet(), {1, 2, 3});
    });

    test('gradebook-first short-circuiting skips RPCs for graded assignments & quizzes while enriching ungraded ones', () async {
      final nowUtc = DateTime.utc(2026, 12, 20, 12, 0);
      final dueEpoch = nowUtc.add(const Duration(days: 3)).millisecondsSinceEpoch ~/ 1000;
      final subCalls = <int>[];
      final quizCalls = <int>[];

      final dio = Dio()
        ..httpClientAdapter = _PerfAdapter((opts) async {
          final body = opts.data as Map<String, dynamic>;
          final fn = body['wsfunction'] as String;
          switch (fn) {
            case 'core_enrol_get_users_courses':
              return _json([{'id': 10, 'shortname': 'CS101', 'fullname': 'Intro CS'}]);
            case 'mod_assign_get_assignments':
              return _json({
                'courses': [
                  {
                    'id': 10,
                    'assignments': [
                      {'id': 101, 'cmid': 1001, 'name': 'Graded HW', 'duedate': dueEpoch},
                      {'id': 102, 'cmid': 1002, 'name': 'Open HW', 'duedate': dueEpoch},
                    ],
                  },
                ],
              });
            case 'mod_quiz_get_quizzes_by_courses':
              return _json({
                'quizzes': [
                  {'id': 201, 'course': 10, 'coursemodule': 2001, 'name': 'Graded Quiz', 'timeclose': dueEpoch},
                  {'id': 202, 'course': 10, 'coursemodule': 2002, 'name': 'Open Quiz', 'timeclose': dueEpoch},
                ],
              });
            case 'gradereport_user_get_grade_items':
              return _json({
                'usergrades': [
                  {
                    'userid': 7,
                    'gradeitems': [
                      {'id': 1, 'itemtype': 'mod', 'itemmodule': 'assign', 'iteminstance': 101, 'cmid': 1001, 'itemname': 'Graded HW', 'graderaw': 9, 'grademax': 10},
                      {'id': 2, 'itemtype': 'mod', 'itemmodule': 'quiz', 'iteminstance': 201, 'cmid': 2001, 'itemname': 'Graded Quiz', 'graderaw': 8, 'grademax': 10},
                    ],
                  },
                ],
              });
            case 'mod_assign_get_submission_status':
              subCalls.add((body['assignid'] as num).toInt());
              return _json({'lastattempt': {'submission': {'status': 'submitted'}}});
            case 'mod_quiz_get_user_attempts':
              quizCalls.add((body['quizid'] as num).toInt());
              return _json({'attempts': [{'state': 'inprogress'}]});
            case 'mod_forum_get_forums_by_courses':
              return _json([]);
            default:
              return _json({});
          }
        });

      final payload = await MoodleClient(dio: dio).syncAll(
        baseUrl: 'https://lms.example.edu',
        token: 'tok',
        existingSchedule: const ScheduleData(),
        nowUtc: nowUtc,
        cachedUserId: 7,
      );

      expect(subCalls, [102]);
      expect(quizCalls, [202]);
      final a101 = payload.assessments.firstWhere((a) => a.id == 'moodle:assign:101');
      final q201 = payload.assessments.firstWhere((a) => a.id == 'moodle:quiz:201');
      expect(a101.submissionStatus, SubmissionStatus.graded);
      expect(a101.rawScore, 9.0);
      expect(q201.submissionStatus, SubmissionStatus.graded);
      expect(q201.rawScore, 8.0);
    });

    test('forum delta cache reuses cached posts when unchanged and refreshes only forums whose timemodified or numdiscussions changes', () async {
      final nowUtc = DateTime.utc(2026, 12, 20, 12, 0);
      final discCalls = <int>[];
      var f1Tm = 1000;
      var f2Nd = 1;

      final dio = Dio()
        ..httpClientAdapter = _PerfAdapter((opts) async {
          final body = opts.data as Map<String, dynamic>;
          final fn = body['wsfunction'] as String;
          switch (fn) {
            case 'core_enrol_get_users_courses':
              return _json([{'id': 10, 'shortname': 'CS101', 'fullname': 'Intro CS'}]);
            case 'mod_assign_get_assignments':
              return _json({'courses': []});
            case 'mod_quiz_get_quizzes_by_courses':
              return _json({'quizzes': []});
            case 'gradereport_user_get_grade_items':
              return _json({'usergrades': []});
            case 'mod_forum_get_forums_by_courses':
              return _json([
                {'id': 501, 'course': 10, 'name': 'News', 'timemodified': f1Tm, 'numdiscussions': 1},
                {'id': 502, 'course': 10, 'name': 'Lab QA', 'timemodified': 2000, 'numdiscussions': f2Nd},
                {'id': 503, 'course': 10, 'name': 'Empty Forum', 'timemodified': 3000, 'numdiscussions': 0},
              ]);
            case 'mod_forum_get_forum_discussions':
              final fid = (body['forumid'] as num).toInt();
              discCalls.add(fid);
              if (fid == 503) return _json({'discussions': []});
              return _json({
                'discussions': [
                  {'discussion': fid * 10 + 1, 'subject': 'Post $fid v$f1Tm/$f2Nd', 'timemodified': 1500, 'message': '<p>Body</p>'},
                ],
              });
            default:
              return _json({});
          }
        });

      final client = MoodleClient(dio: dio);
      final p1 = await client.syncAll(
        baseUrl: 'https://lms.example.edu',
        token: 'tok',
        existingSchedule: const ScheduleData(),
        nowUtc: nowUtc,
        cachedUserId: 7,
      );
      expect(discCalls.toSet(), {501, 502, 503});
      expect(p1.forumPosts, hasLength(2));

      // Sync 2: unchanged -> 0 forum discussion calls, cached posts reused!
      discCalls.clear();
      final p2 = await client.syncAll(
        baseUrl: 'https://lms.example.edu',
        token: 'tok',
        existingSchedule: ScheduleData(courses: p1.courses),
        nowUtc: nowUtc,
        cachedUserId: 7,
        previousForumPosts: p1.forumPosts,
        previousCache: MoodleSyncCache.decode(p1.syncCacheJson),
      );
      expect(discCalls, isEmpty);
      expect(p2.forumPosts.map((p) => p.id).toSet(), p1.forumPosts.map((p) => p.id).toSet());

      // Sync 3: f1 timemodified changes, f2 numdiscussions changes, f3 unchanged!
      f1Tm = 1005;
      f2Nd = 2;
      discCalls.clear();
      final p3 = await client.syncAll(
        baseUrl: 'https://lms.example.edu',
        token: 'tok',
        existingSchedule: ScheduleData(courses: p2.courses),
        nowUtc: nowUtc,
        cachedUserId: 7,
        previousForumPosts: p2.forumPosts,
        previousCache: MoodleSyncCache.decode(p2.syncCacheJson),
      );
      expect(discCalls.toSet(), {501, 502});
      expect(p3.forumPosts.firstWhere((p) => p.id == 'moodle:forum:5011').subject, contains('v1005/2'));
    });

    test('AuthNotifier clears moodle_sync_cache on disconnect and on Moodle account/site switch', () async {
      var siteUserId = 42;
      final dio = Dio()
        ..httpClientAdapter = _PerfAdapter((opts) async {
          final body = opts.data as Map<String, dynamic>;
          if (body['wsfunction'] == 'core_webservice_get_site_info') {
            return _json({
              'sitename': 'Uni Moodle',
              'userid': siteUserId,
              'fullname': 'Student',
              'username': 'stu',
              'siteurl': opts.uri.origin,
            });
          }
          return _json({});
        });

      final db = InMemoryStore();
      final secrets = _MemSecrets();
      final container = ProviderContainer(overrides: [
        localStoreProvider.overrideWithValue(db),
        secureStoreProvider.overrideWithValue(secrets),
        notificationServiceProvider.overrideWithValue(_NoopNotifications()),
        moodleClientProvider.overrideWithValue(MoodleClient(dio: dio)),
        onlineCheckProvider.overrideWithValue(() async => true),
      ]);
      addTearDown(container.dispose);
      await container.read(appControllerProvider.future);

      final auth = container.read(authNotifierProvider.notifier);
      await auth.connectMoodleWithToken(baseUrl: 'https://lms-a.uni.edu', token: 'tokA');
      await db.setConfig(MoodleSyncCache.configKey, const MoodleSyncCache(brokenGradebookEpochSec: {1743: 9999}).encode());
      expect(await db.getConfig(MoodleSyncCache.configKey), isNotNull);

      // Disconnect clears cache cleanly
      await auth.disconnectMoodle();
      expect(await db.getConfig(MoodleSyncCache.configKey), isNull);

      // Reconnect & populate cache, then switch userId -> clears cache
      await auth.connectMoodleWithToken(baseUrl: 'https://lms-a.uni.edu', token: 'tokA');
      await db.setConfig(MoodleSyncCache.configKey, const MoodleSyncCache(brokenGradebookEpochSec: {1743: 9999}).encode());
      siteUserId = 99;
      await auth.connectMoodleWithToken(baseUrl: 'https://lms-b.uni.edu', token: 'tokB');
      expect(await db.getConfig(MoodleSyncCache.configKey), isNull);
    });
  });
}
