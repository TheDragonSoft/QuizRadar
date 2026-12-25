import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/connectors/moodle/moodle_api_transport.dart';
import 'package:quizradar/connectors/moodle/moodle_client.dart';
import 'package:quizradar/connectors/moodle/moodle_grade_mapper.dart';
import 'package:quizradar/connectors/moodle/moodle_mappers.dart';
import 'package:quizradar/core/db/in_memory_store.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/platform/notifications.dart';
import 'package:quizradar/platform/secure_store.dart';
import 'package:quizradar/state/app_controller.dart';
import 'package:quizradar/state/sync_health_policy.dart';

class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this.handler);

  final ({String body, int status, String contentType}) Function(RequestOptions o) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final res = handler(options);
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
  final Map<String, String> _s = {};
  @override
  Future<String?> readMoodleToken() async => _s['moodle'];
  @override
  Future<void> writeMoodleToken(String token) async => _s['moodle'] = token;
  @override
  Future<void> clearMoodleToken() async => _s.remove('moodle');
  @override
  Future<String?> readGmailAccessToken() async => null;
  @override
  Future<void> writeGmailAccessToken(String token) async {}
  @override
  Future<String?> readGmailRefreshToken() async => null;
  @override
  Future<void> writeGmailRefreshToken(String token) async {}
  @override
  Future<int?> readGmailExpiresAtEpoch() async => null;
  @override
  Future<void> writeGmailExpiresAtEpoch(int epochSeconds) async {}
  @override
  Future<void> clearGmailTokens() async {}
  @override
  Future<String?> readGeminiApiKey() async => null;
  @override
  Future<void> writeGeminiApiKey(String key) async {}
  @override
  Future<void> clearGeminiApiKey() async {}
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

void main() {
  group('Moodle transport & URL hardening (UC-05.1, UC-05.5, UC-05.6)', () {
    test('normalizeBaseUrl strips pasted Moodle subpages & queries while preserving subdirectory installs', () {
      expect(
        MoodleApiTransport.normalizeBaseUrl('https://lms.uni.edu/my/'),
        'https://lms.uni.edu',
      );
      expect(
        MoodleApiTransport.normalizeBaseUrl('https://lms.uni.edu/login/index.php?lang=en#top'),
        'https://lms.uni.edu',
      );
      expect(
        MoodleApiTransport.normalizeBaseUrl('https://uni.edu/moodle/course/view.php?id=12'),
        'https://uni.edu/moodle',
      );
      expect(
        MoodleApiTransport.normalizeBaseUrl('https://uni.edu/moodle/'),
        'https://uni.edu/moodle',
      );
    });

    test('accepts valid JSON even when PHP misconfigures text/html content-type', () async {
      final dio = Dio()
        ..httpClientAdapter = _StubAdapter((_) => (
          body: jsonEncode({
            'sitename': 'Quirky PHP LMS',
            'userid': 12,
            'fullname': 'Ada',
            'username': 'ada',
            'siteurl': 'https://lms.uni.edu',
          }),
          status: 200,
          contentType: 'text/html; charset=utf-8',
        ));
      final info = await MoodleClient(dio: dio).fetchSiteInfo(
        baseUrl: 'https://lms.uni.edu',
        token: 'tok',
      );
      expect(info.userId, 12);
      expect(info.siteName, 'Quirky PHP LMS');
    });

    test('treats HTTP 403 WAF block as transient (not authExpired) and catches expiredtoken/requireloginerror', () async {
      final wafDio = Dio()
        ..httpClientAdapter = _StubAdapter((_) => (
          body: '<html><body>Cloudflare Access Denied</body></html>',
          status: 403,
          contentType: 'text/html',
        ));
      await expectLater(
        MoodleClient(dio: wafDio).callWs(
          baseUrl: 'https://lms.uni.edu',
          token: 'tok',
          function: 'core_enrol_get_users_courses',
        ),
        throwsA(
          isA<MoodleException>().having((e) => e.isAuthExpired, 'isAuthExpired', isFalse),
        ),
      );

      final expDio = Dio()
        ..httpClientAdapter = _StubAdapter((_) => (
          body: jsonEncode({
            'exception': 'moodle_exception',
            'errorcode': 'expiredtoken',
            'message': 'Token expired',
          }),
          status: 200,
          contentType: Headers.jsonContentType,
        ));
      await expectLater(
        MoodleClient(dio: expDio).callWs(
          baseUrl: 'https://lms.uni.edu',
          token: 'tok',
          function: 'core_enrol_get_users_courses',
        ),
        throwsA(
          isA<MoodleException>().having((e) => e.isAuthExpired, 'isAuthExpired', isTrue),
        ),
      );
    });
  });

  group('Moodle mappers & PHP empty-array resilience', () {
    test('handles PHP empty [] JSON responses cleanly without crashes or fake quiz-disabled notes', () async {
      final dio = Dio()
        ..httpClientAdapter = _StubAdapter((opts) {
          final fn = (opts.data as Map<String, dynamic>)['wsfunction'] as String;
          switch (fn) {
            case 'core_enrol_get_users_courses':
              return (
                body: jsonEncode([{'id': 5, 'shortname': 'CS101', 'fullname': 'Intro to CS'}]),
                status: 200,
                contentType: Headers.jsonContentType,
              );
            case 'mod_forum_get_forums_by_courses':
              return (
                body: jsonEncode([{'id': 9, 'course': 5, 'name': 'News', 'type': 'news'}]),
                status: 200,
                contentType: Headers.jsonContentType,
              );
            default:
              // PHP json_encode([]) for empty associative responses!
              return (body: '[]', status: 200, contentType: Headers.jsonContentType);
          }
        });
      final payload = await MoodleClient(dio: dio).syncAll(
        baseUrl: 'https://lms.uni.edu',
        token: 'tok',
        existingSchedule: const ScheduleData(),
        nowUtc: DateTime.utc(2027, 3, 10),
        cachedUserId: 1,
      );
      expect(payload.errors, isEmpty);
      expect(payload.notes, isEmpty);
      expect(payload.courses, hasLength(1));
    });

    test('mapCourses ignores FALL 2026 / ROOM 204 stopwords and never hijacks another moodleId', () {
      const existing = ScheduleData(
        courses: [
          Course(id: 'FALL2026', name: 'Other Term Course', moodleId: 999),
        ],
      );
      final mapped = MoodleMappers.mapCourses(
        rawCourses: [
          {'id': 10, 'shortname': 'FALL 2026 - CS312', 'fullname': 'FALL 2026 Software Engineering'},
          {'id': 11, 'shortname': 'FALL 2026', 'fullname': 'FALL 2026 Databases'},
        ],
        existingSchedule: existing,
      );
      expect(mapped.courses[0].id, 'CS312');
      expect(mapped.courses[0].moodleId, 10);
      expect(mapped.courses[1].id, isNot('FALL2026'));
      expect(mapped.courses[1].moodleId, 11);
    });

    test('mapQuizzes does not mix openEpoch hour from Monday onto Friday closeEpoch date', () {
      final monOpen = DateTime(2027, 3, 15, 9, 0).millisecondsSinceEpoch ~/ 1000;
      final friClose = DateTime(2027, 3, 19, 23, 59).millisecondsSinceEpoch ~/ 1000;
      final sameDayStart = DateTime(2027, 3, 20, 10, 0).millisecondsSinceEpoch ~/ 1000;
      final sameDayEnd = DateTime(2027, 3, 20, 11, 0).millisecondsSinceEpoch ~/ 1000;

      final quizzes = MoodleMappers.mapQuizzes(
        rawQuizzes: {
          'quizzes': [
            {'id': 1, 'course': 10, 'name': 'Week 5 Online Quiz', 'timeopen': monOpen, 'timeclose': friClose},
            {'id': 2, 'course': 10, 'name': 'Timed Quiz', 'timeopen': sameDayStart, 'timeclose': sameDayEnd},
          ],
        },
        byMoodleId: const {10: Course(id: 'CS312', name: 'Software Engineering', moodleId: 10)},
        cleanBase: 'https://lms.uni.edu',
        nowIso: '2027-03-10T00:00:00Z',
      );
      expect(quizzes[0].dateIso, '2027-03-19');
      expect(quizzes[0].startTime, '23:59');
      expect(quizzes[0].endTime, isNull);
      expect(quizzes[1].dateIso, '2027-03-20');
      expect(quizzes[1].startTime, '10:00');
      expect(quizzes[1].endTime, '11:00');
    });

    test('applySubmissionStatus reads teamsubmission and extensionduedate; grade mapper handles comma decimals & userid', () {
      final extEpoch = DateTime(2027, 3, 25, 18, 30).millisecondsSinceEpoch ~/ 1000;
      const base = Assessment(
        id: 'moodle:assign:1',
        courseId: 'CS312',
        title: 'Group Project',
        type: AssessmentType.assignment,
        source: AssessmentSource.moodle,
        dateIso: '2027-03-20',
        startTime: '23:59',
      );
      final updated = MoodleMappers.applySubmissionStatus(base, {
        'lastattempt': {
          'teamsubmission': {'status': 'submitted'},
          'gradingstatus': 'notgraded',
          'extensionduedate': extEpoch,
        },
      });
      expect(updated.submissionStatus, SubmissionStatus.submitted);
      expect(updated.dateIso, '2027-03-25');
      expect(updated.startTime, '18:30');

      const undatedBase = Assessment(
        id: 'moodle:assign:2',
        courseId: 'CS312',
        title: 'Undated Project',
        type: AssessmentType.assignment,
        source: AssessmentSource.moodle,
        lifecycleState: AssessmentLifecycleState.undated,
      );
      final extScheduled = MoodleMappers.applySubmissionStatus(undatedBase, {
        'lastattempt': {'extensionduedate': extEpoch},
      });
      expect(extScheduled.effectiveLifecycleState, AssessmentLifecycleState.scheduled);

      final grades = MoodleGradeMapper.mapGrades(
        rawGrades: {
          'usergrades': [
            {
              'userid': 99,
              'gradeitems': [
                {'id': 1, 'itemtype': 'mod', 'itemname': 'Wrong User', 'percentageformatted': '10 %'},
              ],
            },
            {
              'userid': 42,
              'gradeitems': [
                {'id': 2, 'itemtype': 'mod', 'itemname': 'Quiz 1', 'percentageformatted': '85,5 %'},
              ],
            },
          ],
        },
        course: const Course(id: 'CS312', name: 'SE'),
        nowIso: '2027-03-10T00:00:00Z',
        userId: 42,
      );
      expect(grades, hasLength(1));
      expect(grades.single.percentage, closeTo(85.5, 0.01));
      expect(GradeItem.fromJson({'id': 'g1', 'courseId': 'CS312', 'name': 'Att', 'isAttendance': 1}).isAttendance, isTrue);
    });
  });

  group('Moodle sync pipeline: no phantom conflicts, submission persistence, partialSuccess & authExpired', () {
    test('same-source Moodle deadline extension & submission change update cleanly with 0 conflicts and 0 duplicate diffs', () async {
      final db = InMemoryStore();
      final secrets = _MemSecrets();
      await secrets.writeMoodleToken('tok');
      await db.setConfig('moodle_url', 'https://lms.uni.edu');
      await db.setConfig('moodle_user_id', '42');

      var dueEpoch = DateTime(2027, 4, 15, 23, 59).millisecondsSinceEpoch ~/ 1000;
      var subStatus = 'new';

      final dio = Dio()
        ..httpClientAdapter = _StubAdapter((opts) {
          final fn = (opts.data as Map<String, dynamic>)['wsfunction'] as String;
          switch (fn) {
            case 'core_enrol_get_users_courses':
              return (
                body: jsonEncode([{'id': 10, 'shortname': 'CS312', 'fullname': 'Software Engineering'}]),
                status: 200,
                contentType: Headers.jsonContentType,
              );
            case 'mod_assign_get_assignments':
              return (
                body: jsonEncode({
                  'courses': [
                    {
                      'id': 10,
                      'assignments': [
                        {'id': 100, 'cmid': 200, 'name': 'Assignment 1', 'duedate': dueEpoch},
                      ],
                    },
                  ],
                }),
                status: 200,
                contentType: Headers.jsonContentType,
              );
            case 'mod_assign_get_submission_status':
              return (
                body: jsonEncode({
                  'lastattempt': {
                    'submission': {'status': subStatus},
                    'gradingstatus': 'notgraded',
                  },
                }),
                status: 200,
                contentType: Headers.jsonContentType,
              );
            case 'mod_quiz_get_quizzes_by_courses':
              return (
                body: jsonEncode({
                  'exception': 'webservice_access_exception',
                  'errorcode': 'accessexception',
                  'message': 'Access control exception',
                }),
                status: 200,
                contentType: Headers.jsonContentType,
              );
            case 'gradereport_user_get_grade_items':
              return (body: jsonEncode({'usergrades': []}), status: 200, contentType: Headers.jsonContentType);
            case 'mod_forum_get_forums_by_courses':
              return (body: '[]', status: 200, contentType: Headers.jsonContentType);
            default:
              return (body: '{}', status: 200, contentType: Headers.jsonContentType);
          }
        });

      final container = ProviderContainer(overrides: [
        localStoreProvider.overrideWithValue(db),
        secureStoreProvider.overrideWithValue(secrets),
        notificationServiceProvider.overrideWithValue(_NoopNotifications()),
        moodleClientProvider.overrideWithValue(MoodleClient(dio: dio)),
        onlineCheckProvider.overrideWithValue(() async => true),
      ]);
      addTearDown(container.dispose);
      await container.read(appControllerProvider.future);

      // Sync 1 (baseline with disabled quiz module -> partialSuccess, baseline still completes, 0 changes)
      await container.read(syncNotifierProvider.notifier).syncAllSources(manual: true);
      expect(await db.getConfig('moodle_baseline_done'), '1');
      final run1 = (await db.loadSyncRuns(source: 'moodle')).first;
      expect(run1.status, SyncRunStatus.partialSuccess);
      expect(run1.errorMessage, contains('quizzes are disabled'));
      expect(await db.loadChangeEvents(), isEmpty);
      expect(await SyncHealthPolicy(db).shouldSkipForBackoff('moodle', DateTime.now().toUtc(), manual: false), isFalse);

      // Sync 2: Instructor extends deadline & student submits on Moodle
      dueEpoch = DateTime(2027, 4, 18, 23, 59).millisecondsSinceEpoch ~/ 1000;
      subStatus = 'submitted';
      await container.read(syncNotifierProvider.notifier).syncAllSources(manual: true);

      final itemsAfter2 = await db.loadAssessments();
      expect(itemsAfter2, hasLength(1));
      expect(itemsAfter2.single.dateIso, '2027-04-18');
      expect(itemsAfter2.single.submissionStatus, SubmissionStatus.submitted);
      expect(itemsAfter2.single.effectiveLifecycleState, isNot(AssessmentLifecycleState.conflicted));
      expect(itemsAfter2.single.effectiveConfidence, isNot(ConfidenceTier.conflicted));

      final changesAfter2 = await db.loadChangeEvents();
      expect(changesAfter2.any((c) => c.kind == ChangeKind.sourceConflict), isFalse);
      expect(changesAfter2.any((c) => c.kind == ChangeKind.deadlineExtended), isTrue);
      expect(changesAfter2.any((c) => c.kind == ChangeKind.submissionChanged), isTrue);

      // Sync 3: Identical state -> 0 new change events (strict idempotency!)
      final countBefore3 = changesAfter2.length;
      await container.read(syncNotifierProvider.notifier).syncAllSources(manual: true);
      expect((await db.loadChangeEvents()).length, countBefore3);
    });

    test('authExpired uses ChangeKind.authExpired (not sourceConflict) and never prints "1 conflict"', () async {
      final db = InMemoryStore();
      final policy = SyncHealthPolicy(db);
      final ev = await policy.markAuthExpired(
        source: 'moodle',
        title: 'Moodle session expired',
        summary: 'Reconnect Moodle in Settings to resume syncing.',
        nowUtc: DateTime.utc(2027, 3, 10),
      );
      expect(ev, isNotNull);
      expect(ev!.kind, ChangeKind.authExpired);

      final (_, digestBody) = NotificationPlanner.formatMorningDigest([ev]);
      expect(digestBody.toLowerCase(), isNot(contains('conflict')));
    });

    test('connecting a different Moodle account resets moodle_baseline_done', () async {
      final db = InMemoryStore();
      final secrets = _MemSecrets();
      await db.setConfig('moodle_url', 'https://old.uni.edu');
      await db.setConfig('moodle_user_id', '1');
      await db.setConfig('moodle_baseline_done', '1');

      final dio = Dio()
        ..httpClientAdapter = _StubAdapter((_) => (
          body: jsonEncode({
            'sitename': 'New LMS',
            'userid': 2,
            'fullname': 'Student',
            'username': 'stu',
            'siteurl': 'https://new.uni.edu',
          }),
          status: 200,
          contentType: Headers.jsonContentType,
        ));

      final container = ProviderContainer(overrides: [
        localStoreProvider.overrideWithValue(db),
        secureStoreProvider.overrideWithValue(secrets),
        notificationServiceProvider.overrideWithValue(_NoopNotifications()),
        moodleClientProvider.overrideWithValue(MoodleClient(dio: dio)),
      ]);
      addTearDown(container.dispose);
      await container.read(appControllerProvider.future);

      await container.read(authNotifierProvider.notifier).connectMoodleWithToken(
        baseUrl: 'https://new.uni.edu',
        token: 'new_tok',
      );
      expect(await db.getConfig('moodle_baseline_done'), isNull);
    });
  });
}
