import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/connectors/connector.dart';
import 'package:quizradar/connectors/moodle/moodle_client.dart';
import 'package:quizradar/connectors/moodle/moodle_course_mapper.dart';
import 'package:quizradar/connectors/moodle/moodle_enrichment.dart';
import 'package:quizradar/connectors/moodle/moodle_errors.dart';
import 'package:quizradar/connectors/moodle/moodle_grade_mapper.dart';
import 'package:quizradar/connectors/moodle/moodle_mappers.dart';
import 'package:quizradar/connectors/moodle/moodle_sync_tasks.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/core/parse/announcement_parser.dart';
import 'package:quizradar/ui/courses/course_grade_cards.dart';

class _AsyncFnAdapter implements HttpClientAdapter {
  _AsyncFnAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => handler(options);

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonResp(Object payload, {int status = 200}) =>
    ResponseBody.fromString(
      jsonEncode(payload),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

void main() {
  group('URL normalization, LAN guard & error classification', () {
    test('normalizes all pasted Moodle subpaths and preserves subdirectory installs', () {
      const cases = {
        'e-learning.uni.edu': 'https://e-learning.uni.edu',
        'https://e-learning.uni.edu/': 'https://e-learning.uni.edu',
        'https://e-learning.uni.edu/my': 'https://e-learning.uni.edu',
        'https://e-learning.uni.edu/my/courses.php?tab=all': 'https://e-learning.uni.edu',
        'https://e-learning.uni.edu/login/index.php?lang=en#top': 'https://e-learning.uni.edu',
        'https://e-learning.uni.edu/course/view.php?id=1743': 'https://e-learning.uni.edu',
        'https://e-learning.uni.edu/mod/quiz/view.php?id=44': 'https://e-learning.uni.edu',
        'https://e-learning.uni.edu/grade/report/overview/index.php': 'https://e-learning.uni.edu',
        'https://e-learning.uni.edu/user/profile.php?id=1': 'https://e-learning.uni.edu',
        'https://e-learning.uni.edu/calendar/view.php': 'https://e-learning.uni.edu',
        'https://e-learning.uni.edu/webservice/rest/server.php': 'https://e-learning.uni.edu',
        'https://e-learning.uni.edu/index.php': 'https://e-learning.uni.edu',
        'https://uni.edu/moodle/login/index.php': 'https://uni.edu/moodle',
        'https://uni.edu/my-moodle/course/view.php?id=9': 'https://uni.edu/my-moodle',
        'https://uni.edu/moodle-courses/': 'https://uni.edu/moodle-courses',
        'http://localhost:8080/moodle/my/': 'http://localhost:8080/moodle',
        'http://127.0.0.1:8000': 'http://127.0.0.1:8000',
        'http://192.168.1.25/moodle': 'http://192.168.1.25/moodle',
        'http://10.0.0.5/lms': 'http://10.0.0.5/lms',
        'http://172.16.4.2/lms': 'http://172.16.4.2/lms',
      };
      for (final entry in cases.entries) {
        expect(
          MoodleUrlAndErrorUtils.normalizeBaseUrl(entry.key),
          entry.value,
          reason: 'input: ${entry.key}',
        );
      }

      for (final bad in ['', '   ', 'http://e-learning.uni.edu', 'http://172.32.0.1/lms']) {
        expect(
          () => MoodleUrlAndErrorUtils.normalizeBaseUrl(bad),
          throwsA(
            isA<MoodleException>().having((e) => e.kind, 'kind', ConnectorErrorKind.invalidFormat),
          ),
          reason: 'bad input: "$bad"',
        );
      }
    });

    test('classifies auth, moduleDisabled, PHP serverError, null-safe fallback, and Dio transport errors', () async {
      // Null-safe WS error object never stringifies "null"
      final nullErr = MoodleUrlAndErrorUtils.classifyWsException(
        {'exception': null, 'errorcode': null, 'message': null},
        'mod_assign_get_assignments',
      );
      expect(nullErr.message, isNot(contains('null')));
      expect(nullErr.message, contains('Try syncing again'));

      // accessexception on site_info => invalidToken; on module => moduleDisabled
      final siteInfoDenied = MoodleUrlAndErrorUtils.classifyWsException(
        {'exception': 'webservice_access_exception', 'errorcode': 'accessexception', 'message': 'No access'},
        'core_webservice_get_site_info',
      );
      expect(siteInfoDenied.isAuthExpired, isTrue);

      for (final fn in [
        'mod_assign_get_assignments',
        'mod_quiz_get_quizzes_by_courses',
        'mod_forum_get_forums_by_courses',
        'gradereport_user_get_grade_items',
      ]) {
        final modDenied = MoodleUrlAndErrorUtils.classifyWsException(
          {'exception': 'webservice_access_exception', 'errorcode': 'nopermissions', 'message': 'Denied'},
          fn,
        );
        expect(modDenied.isModuleDisabled, isTrue, reason: fn);
      }

      // PHP 8 / Moodle 4.5+ / 5.0 server-side exceptions
      for (final data in [
        {'exception': 'Error', 'message': 'Attempt to modify property "grade_item" on bool'},
        {'exception': 'TypeError', 'message': 'Cannot assign null'},
        {'exception': r'core\exception\coding_exception', 'message': 'Coding error'},
        {'exception': 'dml_read_exception', 'errorcode': 'dmlreadexception', 'message': 'DB read'},
        {'exception': 'invalid_response_exception', 'errorcode': 'invalidresponse', 'message': 'Invalid'},
        {'exception': 'moodle_exception', 'message': 'Call to a member function get_name() on bool'},
        {'exception': 'moodle_exception', 'message': 'Attempt to read property "id" on null'},
      ]) {
        final ex = MoodleUrlAndErrorUtils.classifyWsException(data, 'gradereport_user_get_grade_items');
        expect(ex.kind, ConnectorErrorKind.serverError, reason: '$data');
        expect(ex.isServerError, isTrue);
        expect(ex.isRetryableTransient, isFalse);
      }

      // Transport DioException mappings: 401, 429, 503, TLS, offline, timeout
      Future<ConnectorErrorKind> probeDioError(DioException err) async {
        final dio = Dio()..httpClientAdapter = _AsyncFnAdapter((_) async => throw err);
        try {
          await MoodleClient(dio: dio).callWs(
            baseUrl: 'https://lms.uni.edu',
            token: 'tok',
            function: 'core_enrol_get_users_courses',
          );
          fail('Expected MoodleException');
        } on MoodleException catch (e) {
          return e.kind;
        }
      }

      final ro = RequestOptions(path: '/webservice/rest/server.php');
      expect(
        await probeDioError(DioException.badResponse(statusCode: 401, requestOptions: ro, response: Response(requestOptions: ro, statusCode: 401))),
        ConnectorErrorKind.authExpired,
      );
      expect(
        await probeDioError(DioException.badResponse(statusCode: 429, requestOptions: ro, response: Response(requestOptions: ro, statusCode: 429))),
        ConnectorErrorKind.rateLimited,
      );
      expect(
        await probeDioError(DioException.badResponse(statusCode: 503, requestOptions: ro, response: Response(requestOptions: ro, statusCode: 503))),
        ConnectorErrorKind.transient,
      );
      expect(
        await probeDioError(DioException.connectionTimeout(timeout: const Duration(seconds: 12), requestOptions: ro)),
        ConnectorErrorKind.tlsOrNetwork,
      );
      expect(
        await probeDioError(DioException(requestOptions: ro, type: DioExceptionType.badCertificate, error: const HandshakeException('TLS'))),
        ConnectorErrorKind.tlsOrNetwork,
      );
      expect(
        await probeDioError(DioException.connectionError(requestOptions: ro, reason: 'offline', error: const SocketException('offline'))),
        ConnectorErrorKind.offline,
      );
    });

    test('loginWithPassword handles empty token, HTML captive portal, and invalidlogin cleanly', () async {
      Future<MoodleException> expectLoginErr(ResponseBody body) async {
        final dio = Dio()..httpClientAdapter = _AsyncFnAdapter((_) async => body);
        try {
          await MoodleClient(dio: dio).loginWithPassword(
            baseUrl: 'https://lms.uni.edu',
            username: '  student1  ',
            password: 'pw',
          );
          fail('Expected MoodleException');
        } on MoodleException catch (e) {
          return e;
        }
      }

      expect((await expectLoginErr(_jsonResp({'token': '   '}))).kind, ConnectorErrorKind.invalidToken);
      expect(
        (await expectLoginErr(ResponseBody.fromString('<html><body>Portal</body></html>', 200, headers: {Headers.contentTypeHeader: ['text/html']}))).kind,
        ConnectorErrorKind.htmlOrCaptivePortal,
      );
      final badLogin = await expectLoginErr(_jsonResp({'error': 'Invalid login', 'errorcode': 'invalidlogin'}));
      expect(badLogin.isAuthExpired, isTrue);
      expect(badLogin.message, contains('Incorrect username or password'));
    });
  });

  group('Bounded read-only retry, concurrency cap, isolation & circuit breaker', () {
    test('callReadOnlyWithRetry recovers on 1 transient failure and never retries non-transient kinds', () async {
      var calls = 0;
      final recovered = await MoodleSyncTasks.callReadOnlyWithRetry(
        callWs: ({required baseUrl, required token, required function, params = const {}, cancelToken}) async {
          calls++;
          if (calls == 1) {
            throw const MoodleException('HTTP 503', kind: ConnectorErrorKind.transient, errorCode: '503');
          }
          return {'ok': true};
        },
        baseUrl: 'https://lms.uni.edu',
        token: 'tok',
        function: 'mod_assign_get_assignments',
      );
      expect(calls, 2);
      expect(recovered, {'ok': true});

      for (final kind in [
        ConnectorErrorKind.authExpired,
        ConnectorErrorKind.invalidToken,
        ConnectorErrorKind.offline,
        ConnectorErrorKind.moduleDisabled,
        ConnectorErrorKind.serverError,
        ConnectorErrorKind.rateLimited,
      ]) {
        var attempts = 0;
        await expectLater(
          MoodleSyncTasks.callReadOnlyWithRetry(
            callWs: ({required baseUrl, required token, required function, params = const {}, cancelToken}) async {
              attempts++;
              throw MoodleException('fail', kind: kind);
            },
            baseUrl: 'https://lms.uni.edu',
            token: 'tok',
            function: 'mod_assign_get_assignments',
          ),
          throwsA(isA<MoodleException>()),
        );
        expect(attempts, 1, reason: '$kind must never retry');
      }

      // Pre-cancelled token skips retry cleanly
      final cancelled = CancelToken()..cancel('stop');
      var cancelCalls = 0;
      await expectLater(
        MoodleSyncTasks.callReadOnlyWithRetry(
          callWs: ({required baseUrl, required token, required function, params = const {}, cancelToken}) async {
            cancelCalls++;
            throw const MoodleException('timeout', kind: ConnectorErrorKind.tlsOrNetwork, errorCode: 'timeout');
          },
          baseUrl: 'https://lms.uni.edu',
          token: 'tok',
          function: 'mod_assign_get_assignments',
          cancelToken: cancelled,
        ),
        throwsA(isA<MoodleException>()),
      );
      expect(cancelCalls, 1);
    });

    test('per-course discovery isolates one failing course, deduplicates naive multi-course responses, and bounds concurrency <= 8', () async {
      var inFlight = 0;
      var peak = 0;
      final dueEpoch = DateTime.utc(2026, 12, 26, 21, 59).millisecondsSinceEpoch ~/ 1000;

      final dio = Dio()
        ..httpClientAdapter = _AsyncFnAdapter((opts) async {
          inFlight++;
          peak = math.max(peak, inFlight);
          await Future<void>.delayed(const Duration(milliseconds: 8));
          inFlight--;
          final body = opts.data as Map<String, dynamic>;
          final fn = body['wsfunction'] as String;
          switch (fn) {
            case 'core_enrol_get_users_courses':
              return _jsonResp([
                {'id': 1, 'shortname': 'CS101', 'fullname': 'Intro to CS'},
                {'id': 2, 'shortname': 'CS102', 'fullname': 'Algorithms'},
                {'id': 3, 'shortname': 'CS103', 'fullname': 'Operating Systems'},
              ]);
            case 'mod_assign_get_assignments':
              final cids = <int>{};
              for (var i = 0; body.containsKey('courseids[$i]'); i++) {
                final cid = (body['courseids[$i]'] as num?)?.toInt();
                if (cid != null) cids.add(cid);
              }
              if (cids.contains(2)) {
                return _jsonResp({'error': 'Bad gateway'}, status: 502);
              }
              // Intentionally return BOTH course 1 & 3 on every call to prove filtering/dedupe!
              return _jsonResp({
                'courses': [
                  {
                    'id': 1,
                    'assignments': [
                      for (var i = 1; i <= 6; i++)
                        {'id': 100 + i, 'cmid': 1000 + i, 'name': 'CS101 HW $i', 'duedate': dueEpoch},
                    ],
                  },
                  {
                    'id': 3,
                    'assignments': [
                      for (var i = 1; i <= 6; i++)
                        {'id': 300 + i, 'cmid': 3000 + i, 'name': 'CS103 Lab $i', 'duedate': dueEpoch},
                    ],
                  },
                ],
              });
            case 'mod_assign_get_submission_status':
              return _jsonResp({'lastattempt': {'submission': {'status': 'submitted'}}});
            case 'mod_quiz_get_quizzes_by_courses':
              return _jsonResp({'quizzes': []});
            case 'gradereport_user_get_grade_items':
              return _jsonResp({'usergrades': []});
            case 'mod_forum_get_forums_by_courses':
              return _jsonResp([]);
            default:
              return _jsonResp({});
          }
        });

      final payload = await MoodleClient(dio: dio).syncAll(
        baseUrl: 'https://lms.uni.edu',
        token: 'tok',
        existingSchedule: const ScheduleData(),
        nowUtc: DateTime.utc(2026, 12, 26),
        cachedUserId: 7,
      );

      expect(peak, lessThanOrEqualTo(MoodleSyncTasks.maxConcurrent));
      // Courses 1 and 3 synced cleanly with ZERO duplicates despite course 2 failing!
      expect(payload.assessments, hasLength(12));
      expect(payload.assessments.map((a) => a.id).toSet(), hasLength(12));
      expect(payload.errors, isNotEmpty);
      expect(payload.errors.single, contains('HTTP 502'));
    });

    test('mid-Wave-2 serverError circuit breaker short-circuits broken course and preserves previous status without raw errors', () async {
      final dueEpoch = DateTime.utc(2026, 12, 26, 21, 59).millisecondsSinceEpoch ~/ 1000;
      var brokenCourseSubCalls = 0;

      final dio = Dio()
        ..httpClientAdapter = _AsyncFnAdapter((opts) async {
          final body = opts.data as Map<String, dynamic>;
          final fn = body['wsfunction'] as String;
          switch (fn) {
            case 'core_enrol_get_users_courses':
              return _jsonResp([
                {'id': 10, 'shortname': 'SE101', 'fullname': 'Software Engineering'},
                {'id': 20, 'shortname': 'DB102', 'fullname': 'Database Systems'},
              ]);
            case 'mod_assign_get_assignments':
              final cids = <int>{};
              for (var i = 0; body.containsKey('courseids[$i]'); i++) {
                final cid = (body['courseids[$i]'] as num?)?.toInt();
                if (cid != null) cids.add(cid);
              }
              return _jsonResp({
                'courses': [
                  if (cids.contains(10))
                    {
                      'id': 10,
                      'assignments': [
                        for (var i = 1; i <= 12; i++)
                          {'id': 1000 + i, 'cmid': 5000 + i, 'name': 'SE HW $i', 'duedate': dueEpoch},
                      ],
                    },
                  if (cids.contains(20))
                    {
                      'id': 20,
                      'assignments': [
                        {'id': 2001, 'cmid': 6001, 'name': 'DB HW 1', 'duedate': dueEpoch},
                      ],
                    },
                ],
              });
            case 'gradereport_user_get_grade_items':
              // Gradebook succeeds (e.g., disabled or empty) so circuit breaker triggers mid-Wave-2!
              return _jsonResp({'usergrades': []});
            case 'mod_assign_get_submission_status':
              final aid = (body['assignid'] as num).toInt();
              if (aid >= 1000 && aid < 2000) {
                brokenCourseSubCalls++;
                await Future<void>.delayed(const Duration(milliseconds: 5));
                return _jsonResp({
                  'exception': 'Error',
                  'message': 'Attempt to modify property "grade_item" on bool',
                });
              }
              return _jsonResp({'lastattempt': {'submission': {'status': 'submitted'}}});
            case 'mod_quiz_get_quizzes_by_courses':
              return _jsonResp({'quizzes': []});
            case 'mod_forum_get_forums_by_courses':
              return _jsonResp([]);
            default:
              return _jsonResp({});
          }
        });

      final payload = await MoodleClient(dio: dio).syncAll(
        baseUrl: 'https://lms.uni.edu',
        token: 'tok',
        existingSchedule: const ScheduleData(),
        nowUtc: DateTime.utc(2026, 12, 26),
        cachedUserId: 7,
        previousSubmissionStatuses: const {'moodle:assign:1012': SubmissionStatus.submitted},
      );

      // Short-circuited before all 12 assignments could run (<= maxConcurrent in-flight)
      expect(brokenCourseSubCalls, lessThan(12));
      expect(payload.errors, isEmpty);
      expect(payload.notes, hasLength(1));
      expect(payload.notes.single, contains('Software Engineering'));
      expect(payload.notes.single, isNot(contains('grade_item')));
      // Healthy course 20 still enriched, and broken course preserved previous status
      expect(payload.assessments.firstWhere((a) => a.id == 'moodle:assign:2001').submissionStatus, SubmissionStatus.submitted);
      expect(payload.assessments.firstWhere((a) => a.id == 'moodle:assign:1012').submissionStatus, SubmissionStatus.submitted);
    });

    test('moduleDisabled on assignments, forums, and grades records calm notes with zero errors', () async {
      final dio = Dio()
        ..httpClientAdapter = _AsyncFnAdapter((opts) async {
          final fn = (opts.data as Map<String, dynamic>)['wsfunction'] as String;
          if (fn == 'core_enrol_get_users_courses') {
            return _jsonResp([{'id': 1, 'shortname': 'CS101', 'fullname': 'Intro to CS'}]);
          }
          return _jsonResp({
            'exception': 'webservice_access_exception',
            'errorcode': 'accessexception',
            'message': 'Access control exception',
          });
        });

      final payload = await MoodleClient(dio: dio).syncAll(
        baseUrl: 'https://lms.uni.edu',
        token: 'tok',
        existingSchedule: const ScheduleData(),
        nowUtc: DateTime.utc(2026, 12, 26),
        cachedUserId: 7,
      );
      expect(payload.errors, isEmpty);
      expect(payload.notes.length, greaterThanOrEqualTo(4));
      expect(payload.isAuthExpired, isFalse);
    });

    test('cooperative CancelToken aborts cleanly mid-sync without swallowing cancel', () async {
      final token = CancelToken();
      final dio = Dio()
        ..httpClientAdapter = _AsyncFnAdapter((opts) async {
          token.cancel('user_disconnected');
          return _jsonResp([{'id': 1, 'shortname': 'CS101', 'fullname': 'Intro to CS'}]);
        });

      await expectLater(
        MoodleClient(dio: dio).syncAll(
          baseUrl: 'https://lms.uni.edu',
          token: 'tok',
          existingSchedule: const ScheduleData(),
          nowUtc: DateTime.utc(2026, 12, 26),
          cachedUserId: 7,
          cancelToken: token,
        ),
        throwsA(isA<DioException>().having((e) => e.type, 'type', DioExceptionType.cancel)),
      );
    });
  });

  group('Course mapper, assignment types, extensions & quiz/gradebook enrichment', () {
    test('MoodleCourseMapper cleans code prefixes/suffixes, preserves non-code parentheticals, and skips noise tokens', () {
      expect(
        MoodleCourseMapper.cleanSubjectName('GSE211/MAT351 - Mathematical Analysis', fallback: 'GSE211'),
        'Mathematical Analysis',
      );
      expect(
        MoodleCourseMapper.cleanSubjectName('CSE452: Software Engineering', fallback: 'CSE452'),
        'Software Engineering',
      );
      expect(
        MoodleCourseMapper.cleanSubjectName('Data Structure (CSE334/CSE354/CSE261)', fallback: 'CSE354'),
        'Data Structure',
      );
      expect(
        MoodleCourseMapper.cleanSubjectName('Algorithms (Honors Track)', fallback: 'CS301'),
        'Algorithms (Honors Track)',
      );
      expect(MoodleCourseMapper.cleanSubjectName('CS101', fallback: 'CS101'), 'CS101');
      expect(MoodleCourseMapper.cleanSubjectName('   ', fallback: 'MOODLE-5'), 'MOODLE-5');

      expect(
        MoodleCourseMapper.extractAllCourseCodes('FALL 2026 ROOM 204 LAB 101 SEC 201 CSE354/cse354/CSE261'),
        ['CSE354', 'CSE261'],
      );
    });

    test('inferAssignmentType and applySubmissionStatus handle all real-world titles and cutoff ordering', () {
      expect(MoodleCourseMapper.inferAssignmentType('E-Portfolio (Quizzes)'), AssessmentType.assignment);
      expect(MoodleCourseMapper.inferAssignmentType('portfolio lab'), AssessmentType.assignment);
      expect(MoodleCourseMapper.inferAssignmentType('profolio quiz'), AssessmentType.assignment);
      expect(MoodleCourseMapper.inferAssignmentType('Final Lab'), AssessmentType.labAssessment);
      expect(MoodleCourseMapper.inferAssignmentType('Final Project Report'), AssessmentType.assignment);
      expect(MoodleCourseMapper.inferAssignmentType('Final Exam'), AssessmentType.finalExam);
      expect(MoodleCourseMapper.inferAssignmentType('Final Written Assessment'), AssessmentType.finalExam);
      expect(MoodleCourseMapper.inferAssignmentType('Midterm 1'), AssessmentType.midtermExam);
      expect(MoodleCourseMapper.inferAssignmentType('Experiment 7'), AssessmentType.labAssessment);
      expect(MoodleCourseMapper.inferAssignmentType('Online Quiz 2'), AssessmentType.onlineQuiz);

      // Extension EARLIER than cutoff preserves the later cutoff
      final dueEpoch = DateTime.utc(2026, 12, 20, 21, 59).millisecondsSinceEpoch ~/ 1000;
      final extEpoch = DateTime.utc(2026, 12, 22, 21, 59).millisecondsSinceEpoch ~/ 1000;
      final laterCutoffIso = DateTime.utc(2026, 12, 25, 21, 59).toIso8601String();
      final base = Assessment(
        id: 'moodle:assign:1',
        courseId: 'CS101',
        title: 'Lab 2',
        type: AssessmentType.labAssessment,
        source: AssessmentSource.moodle,
        dateIso: '2026-12-20',
        cutoffIso: laterCutoffIso,
        moodleAssignId: 1,
      );
      final keptCutoff = MoodleMappers.applySubmissionStatus(base, {
        'lastattempt': {'extensionduedate': extEpoch, 'submission': {'status': 'new'}},
      });
      expect(keptCutoff.cutoffIso, laterCutoffIso);

      // Extension LATER than cutoff clears stale cutoff
      final earlierCutoff = base.copyWith(
        cutoffIso: DateTime.fromMillisecondsSinceEpoch(dueEpoch * 1000, isUtc: true).toIso8601String(),
      );
      final clearedCutoff = MoodleMappers.applySubmissionStatus(earlierCutoff, {
        'lastattempt': {'extensionduedate': extEpoch, 'submission': {'status': 'new'}},
      });
      expect(clearedCutoff.cutoffIso, isNull);
    });

    test('classifyQuizAttempts prioritizes graded > submitted > draft > notSubmitted and gradebook cross-enriches old/unpolled items without resurrecting dismissed', () {
      expect(
        MoodleEnrichment.classifyQuizAttempts([
          {'state': 'abandoned'},
          {'state': 'inprogress'},
          {'state': 'finished', 'sumgrades': null},
        ]),
        SubmissionStatus.submitted,
      );
      expect(
        MoodleEnrichment.classifyQuizAttempts([
          {'state': 'inprogress'},
          {'state': 'finished', 'sumgrades': 9.5},
        ]),
        SubmissionStatus.graded,
      );
      expect(MoodleEnrichment.classifyQuizAttempts([{'state': 'inprogress'}]), SubmissionStatus.draft);
      expect(MoodleEnrichment.classifyQuizAttempts([{'state': 'abandoned'}]), SubmissionStatus.notSubmitted);
      expect(MoodleEnrichment.classifyQuizAttempts(const []), SubmissionStatus.notSubmitted);

      final enriched = MoodleEnrichment.applyGradebookToAssessments(
        assessments: const [
          Assessment(
            id: 'moodle:assign:50',
            courseId: 'CS101',
            title: 'Old HW',
            type: AssessmentType.assignment,
            source: AssessmentSource.moodle,
            dateIso: '2026-09-15',
            moodleAssignId: 50,
            submissionStatus: SubmissionStatus.unknown,
          ),
          Assessment(
            id: 'moodle:quiz:99',
            courseId: 'CS101',
            title: 'Dismissed Quiz',
            type: AssessmentType.onlineQuiz,
            source: AssessmentSource.moodle,
            lifecycleState: AssessmentLifecycleState.dismissed,
          ),
        ],
        grades: const [
          GradeItem(
            id: 'moodle:grade:500',
            courseId: 'CS101',
            moodleItemId: 500,
            moodleItemInstance: 50,
            itemModule: 'assign',
            name: 'Old HW',
            rawScore: 8.5,
            maxScore: 10,
            feedback: 'Solid proof.',
          ),
          GradeItem(
            id: 'moodle:grade:501',
            courseId: 'CS101',
            moodleItemId: 501,
            moodleItemInstance: 99,
            itemModule: 'quiz',
            name: 'Dismissed Quiz',
            rawScore: 10,
            maxScore: 10,
          ),
        ],
      );

      final oldHw = enriched.firstWhere((a) => a.id == 'moodle:assign:50');
      expect(oldHw.rawScore, 8.5);
      expect(oldHw.maxScore, 10);
      expect(oldHw.feedback, 'Solid proof.');
      expect(oldHw.submissionStatus, SubmissionStatus.graded);
      expect(oldHw.effectiveLifecycleState, AssessmentLifecycleState.graded);

      final dismissed = enriched.firstWhere((a) => a.id == 'moodle:quiz:99');
      expect(dismissed.effectiveLifecycleState, AssessmentLifecycleState.dismissed);
    });

    test('formatGradeItemScore and GradeItem JSON round-trip cover integers, decimals, scales, minScore, and unknowns', () {
      const g = GradeItem(
        id: 'moodle:grade:77',
        courseId: 'CSE241',
        moodleItemId: 77,
        moodleItemInstance: 404,
        itemModule: 'assign',
        name: 'Lab 4',
        rawScore: 1.66667,
        minScore: 1.0,
        maxScore: 5.0,
        formattedGrade: '1.67',
      );
      final roundTripped = GradeItem.fromJson(g.toJson());
      expect(roundTripped.moodleItemInstance, 404);
      expect(roundTripped.minScore, 1.0);
      expect(roundTripped.computedPercent, closeTo(16.67, 0.05));
      expect(formatGradeItemScore(roundTripped), '1.7 / 5');
      expect(
        formatGradeItemScore(const GradeItem(id: 'a', courseId: 'C', name: 'X', rawScore: 10, maxScore: 10)),
        '10 / 10',
      );
      expect(
        formatGradeItemScore(const GradeItem(id: 'b', courseId: 'C', name: 'X', formattedGrade: 'Satisfactory')),
        'Satisfactory',
      );
      expect(
        formatGradeItemScore(const GradeItem(id: 'c', courseId: 'C', name: 'X', formattedGrade: '-')),
        kUnknownDisplay,
      );

      // MoodleGradeMapper: skips hidden string '1' & dropped, preserves comma-decimal pct on cmid==null
      final mapped = MoodleGradeMapper.mapGrades(
        rawGrades: {
          'usergrades': [
            {
              'userid': 1,
              'gradeitems': [
                {'id': 1, 'itemtype': 'mod', 'itemname': 'Hidden String', 'gradeishidden': '1', 'graderaw': 5, 'grademax': 10},
                {'id': 2, 'itemtype': 'mod', 'itemname': 'Pct Only', 'percentageformatted': '91,25 %'},
              ],
            },
          ],
        },
        course: const Course(id: 'CSE241', name: 'EDA'),
        nowIso: '2026-12-26T00:00:00Z',
        userId: 1,
      );
      expect(mapped.map((e) => e.moodleItemId).toList(), [2]);
      expect(mapped.single.percentage, closeTo(91.25, 0.01));
    });
  });

  group('Announcement classifier & contextual date extractor edge cases', () {
    test('handles Final Exam vs Final Reminder/Project, Portfolio Submission, year rollover, and score rejection', () {
      const parser = AnnouncementParser();
      const schedule = ScheduleData(
        courses: [Course(id: 'CS301', name: 'Algorithms')],
      );
      final ref = DateTime.utc(2026, 12, 20);

      final res = parser.parseBatch(
        const [
          RawEmail(
            id: 'f_exam',
            subject: 'Final Written Exam',
            from: 'Dr. Ada',
            date: '2026-12-18T10:00:00Z',
            body: 'The final exam will be held by 05/01 in Hall A.',
            courseIdHint: 'CS301',
            source: AssessmentSource.moodle,
          ),
          RawEmail(
            id: 'f_portfolio',
            subject: 'Portfolio Submission',
            from: 'Dr. Ada',
            date: '2026-12-18T10:00:00Z',
            body: 'Upload your graded assignment and portfolio on 26th of Dec before midnight.',
            courseIdHint: 'CS301',
            source: AssessmentSource.moodle,
          ),
          RawEmail(
            id: 'f_ar',
            subject: 'كويز 2',
            from: 'Dr. Ada',
            date: '2026-12-10T10:00:00Z',
            body: 'الكويز يوم 14/12 في المحاضرة والدرجة 10/10 marks.',
            courseIdHint: 'CS301',
            source: AssessmentSource.moodle,
          ),
          RawEmail(
            id: 'f_score_only',
            subject: 'Quiz 3',
            from: 'Dr. Ada',
            date: '2026-12-18T10:00:00Z',
            body: 'Quiz 3 is worth 15/20 pts and counts for 5/10% of your grade. Date TBA.',
            courseIdHint: 'CS301',
            source: AssessmentSource.moodle,
          ),
        ],
        schedule: schedule,
        refDate: ref,
      );

      final exam = res.assessments.firstWhere((a) => a.id == 'f_exam');
      expect(exam.type, AssessmentType.finalExam);
      expect(exam.dateIso, '2027-01-05'); // Dec -> Jan year rollover!

      final portfolio = res.assessments.firstWhere((a) => a.id == 'f_portfolio');
      expect(portfolio.type, AssessmentType.assignment);
      expect(portfolio.dateIso, '2026-12-26');

      final arQuiz = res.assessments.firstWhere((a) => a.id == 'f_ar');
      expect(arQuiz.dateIso, '2026-12-14');

      final scoreOnly = res.assessments.firstWhere((a) => a.id == 'f_score_only');
      expect(scoreOnly.dateIso, isNull); // Rejects 15/20 pts and 5/10%!

      // MM/DD setting produces explicit MM/DD provenance note on ambiguous contextual date
      final usRes = parser.parseBatch(
        const [
          RawEmail(
            id: 'f_us',
            subject: 'Quiz 4',
            from: 'Dr. Ada',
            date: '2026-03-20T10:00:00Z',
            body: 'Quiz 4 is on 04/05 during lecture.',
            courseIdHint: 'CS301',
            source: AssessmentSource.moodle,
          ),
        ],
        schedule: schedule,
        refDate: DateTime.utc(2026, 3, 21),
        preferDayFirst: false,
      );
      expect(usRes.assessments.single.dateIso, '2026-04-05');
      expect(usRes.assessments.single.provenanceNote, contains('MM/DD'));
    });
  });
}
