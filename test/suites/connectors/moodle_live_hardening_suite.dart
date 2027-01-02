import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/connectors/connector.dart';
import 'package:quizradar/connectors/moodle/moodle_api_transport.dart';
import 'package:quizradar/connectors/moodle/moodle_client.dart';
import 'package:quizradar/connectors/moodle/moodle_enrichment.dart';
import 'package:quizradar/connectors/moodle/moodle_grade_mapper.dart';
import 'package:quizradar/connectors/moodle/moodle_mappers.dart';
import 'package:quizradar/core/db/in_memory_store.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/core/parse/announcement_parser.dart';
import 'package:quizradar/platform/notifications.dart';
import 'package:quizradar/platform/secure_store.dart';
import 'package:quizradar/state/app_controller.dart';
import 'package:quizradar/state/sync_health_policy.dart';
import 'package:quizradar/theme/tokens.dart';
import 'package:quizradar/ui/courses/course_grade_cards.dart';
import 'package:quizradar/ui/courses/course_grades_tab.dart';

class _FnAdapter implements HttpClientAdapter {
  _FnAdapter(this.handler);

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
      headers: {
        Headers.contentTypeHeader: [res.contentType],
      },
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

({String body, int status, String contentType}) _json(Object payload, {int status = 200}) =>
    (body: jsonEncode(payload), status: status, contentType: Headers.jsonContentType);

void main() {
  group('Moodle 5.0 URL normalization & server-bug error classification', () {
    test('normalizeBaseUrl strips pasted Moodle subpaths while preserving /my-moodle subdirectories', () {
      expect(
        MoodleApiTransport.normalizeBaseUrl('https://e-learning.msa.edu.eg/webservice/rest/server.php'),
        'https://e-learning.msa.edu.eg',
      );
      expect(
        MoodleApiTransport.normalizeBaseUrl('https://e-learning.msa.edu.eg/mod/assign/view.php?id=901'),
        'https://e-learning.msa.edu.eg',
      );
      expect(
        MoodleApiTransport.normalizeBaseUrl('https://e-learning.msa.edu.eg/grade/report/user/index.php?id=1743'),
        'https://e-learning.msa.edu.eg',
      );
      expect(
        MoodleApiTransport.normalizeBaseUrl('https://e-learning.msa.edu.eg/my/courses.php'),
        'https://e-learning.msa.edu.eg',
      );
      expect(
        MoodleApiTransport.normalizeBaseUrl('https://uni.edu/my-moodle/course/view.php?id=4'),
        'https://uni.edu/my-moodle',
      );
      expect(
        MoodleApiTransport.normalizeBaseUrl('https://uni.edu/moodle-courses/'),
        'https://uni.edu/moodle-courses',
      );
    });

    test('classifies Moodle 5.0 PHP Error and namespaced coding_exception as serverError', () async {
      for (final rawErr in [
        {'exception': 'Error', 'message': 'Attempt to modify property "grade_item" on bool'},
        {'exception': r'core\exception\coding_exception', 'errorcode': 'codingerror', 'message': 'Coding error'},
        {'exception': 'dml_missing_record_exception', 'errorcode': 'invalidrecord', 'message': 'Missing row'},
      ]) {
        final dio = Dio()..httpClientAdapter = _FnAdapter((_) async => _json(rawErr));
        await expectLater(
          MoodleClient(dio: dio).callWs(
            baseUrl: 'https://e-learning.msa.edu.eg',
            token: 'tok',
            function: 'gradereport_user_get_grade_items',
          ),
          throwsA(
            isA<MoodleException>()
                .having((e) => e.kind, 'kind', ConnectorErrorKind.serverError)
                .having((e) => e.isServerError, 'isServerError', isTrue),
          ),
        );
      }
    });
  });

  group('Per-course discovery, broken-gradebook circuit breaker & baseline guard', () {
    test('short-circuits submission status for a broken Moodle 5.0 course without spamming raw PHP errors or backoff', () async {
      final subStatusCalls = <int>[];
      final assignCallsByCourse = <int>[];
      final dueEpoch = DateTime.utc(2026, 12, 26, 21, 59).millisecondsSinceEpoch ~/ 1000;

      final dio = Dio()
        ..httpClientAdapter = _FnAdapter((opts) async {
          final body = opts.data as Map<String, dynamic>;
          final fn = body['wsfunction'] as String;
          switch (fn) {
            case 'core_enrol_get_users_courses':
              return _json([
                {'id': 1686, 'shortname': 'GSE211', 'fullname': 'GSE211/MAT351 - Mathematical Analysis'},
                {'id': 1743, 'shortname': 'CSE452', 'fullname': 'Software Engineering (CSE452/CSE532/CSE262)'},
              ]);
            case 'mod_assign_get_assignments':
              final cids = <int>{};
              for (var i = 0; body.containsKey('courseids[$i]'); i++) {
                final cid = (body['courseids[$i]'] as num?)?.toInt();
                if (cid != null) {
                  cids.add(cid);
                  assignCallsByCourse.add(cid);
                }
              }
              return _json({
                'courses': [
                  if (cids.contains(1686))
                    {
                      'id': 1686,
                      'assignments': [
                        {'id': 101, 'cmid': 201, 'name': 'Upload Assignment 1', 'duedate': dueEpoch},
                      ],
                    },
                  if (cids.contains(1743))
                    {
                      'id': 1743,
                      'assignments': [
                        for (var i = 1; i <= 5; i++)
                          {'id': 500 + i, 'cmid': 900 + i, 'name': 'SE Task $i', 'duedate': dueEpoch},
                      ],
                    },
                ],
              });
            case 'gradereport_user_get_grade_items':
              final cid = (body['courseid'] as num).toInt();
              if (cid == 1743) {
                return _json({
                  'exception': 'Error',
                  'message': 'Attempt to modify property "grade_item" on bool',
                });
              }
              return _json({
                'usergrades': [
                  {
                    'userid': 42,
                    'gradeitems': [
                      {
                        'id': 10,
                        'itemtype': 'mod',
                        'itemmodule': 'assign',
                        'iteminstance': 101,
                        'cmid': 201,
                        'itemname': 'Upload Assignment 1',
                        'graderaw': 10,
                        'grademax': 10,
                        'feedback': '<p>Great work</p>',
                      },
                    ],
                  },
                ],
              });
            case 'mod_assign_get_submission_status':
              final aid = (body['assignid'] as num).toInt();
              subStatusCalls.add(aid);
              if (aid >= 500) {
                return _json({
                  'exception': 'Error',
                  'message': 'Attempt to modify property "grade_item" on bool',
                });
              }
              return _json({
                'lastattempt': {
                  'submission': {'status': 'submitted'},
                  'gradingstatus': 'graded',
                },
              });
            case 'mod_quiz_get_quizzes_by_courses':
              return _json({'quizzes': []});
            case 'mod_forum_get_forums_by_courses':
              return _json([]);
            default:
              return _json({});
          }
        });

      final db = InMemoryStore();
      final secrets = _MemSecrets();
      await secrets.writeMoodleToken('tok');
      await db.setConfig('moodle_url', 'https://e-learning.msa.edu.eg');
      await db.setConfig('moodle_user_id', '42');

      final container = ProviderContainer(overrides: [
        localStoreProvider.overrideWithValue(db),
        secureStoreProvider.overrideWithValue(secrets),
        notificationServiceProvider.overrideWithValue(_NoopNotifications()),
        moodleClientProvider.overrideWithValue(MoodleClient(dio: dio)),
        onlineCheckProvider.overrideWithValue(() async => true),
      ]);
      addTearDown(container.dispose);
      await container.read(appControllerProvider.future);

      await container.read(syncNotifierProvider.notifier).syncAllSources(manual: true);

      // Batched assignment discovery covered both courses.
      expect(assignCallsByCourse.toSet(), {1686, 1743});
      // Course 1743's 5 assignments were short-circuited after its gradebook server error,
      // and Assignment 101 was short-circuited by gradebook-first pre-enrichment!
      expect(subStatusCalls, isEmpty);

      // Zero raw PHP error messages in errors, exactly 1 calm note in SyncRun, no backoff, baseline done!
      final run = (await db.loadSyncRuns(source: 'moodle')).first;
      expect(run.status, SyncRunStatus.partialSuccess);
      expect(run.errorMessage, isNot(contains('grade_item')));
      expect(run.errorMessage, contains('Software Engineering'));
      expect(await db.getConfig('moodle_baseline_done'), '1');
      expect(
        await SyncHealthPolicy(db).shouldSkipForBackoff('moodle', DateTime.now().toUtc(), manual: false),
        isFalse,
      );

      // All 6 assignments from both courses still synced, and Assignment 101 got gradebook score enrichment!
      final saved = await db.loadAssessments();
      expect(saved, hasLength(6));
      final a101 = saved.firstWhere((a) => a.moodleAssignId == 101);
      expect(a101.rawScore, 10.0);
      expect(a101.maxScore, 10.0);
      expect(a101.feedback, 'Great work');
      expect(a101.submissionStatus, SubmissionStatus.graded);
    });

    test('transient discovery failure keeps moodle_baseline_done unset so recovery sync emits 0 spam diffs', () async {
      var failAssigns = true;
      final dueEpoch = DateTime.utc(2026, 12, 26, 21, 59).millisecondsSinceEpoch ~/ 1000;

      final dio = Dio()
        ..httpClientAdapter = _FnAdapter((opts) async {
          final body = opts.data as Map<String, dynamic>;
          final fn = body['wsfunction'] as String;
          switch (fn) {
            case 'core_enrol_get_users_courses':
              return _json([{'id': 1686, 'shortname': 'GSE211', 'fullname': 'Numerical Methods'}]);
            case 'mod_assign_get_assignments':
              if (failAssigns) {
                return _json({'error': 'Gateway timeout'}, status: 504);
              }
              return _json({
                'courses': [
                  {
                    'id': 1686,
                    'assignments': [
                      {'id': 101, 'cmid': 201, 'name': 'HW 1', 'duedate': dueEpoch},
                      {'id': 102, 'cmid': 202, 'name': 'HW 2', 'duedate': dueEpoch},
                    ],
                  },
                ],
              });
            case 'mod_assign_get_submission_status':
              return _json({'lastattempt': {'submission': {'status': 'new'}}});
            case 'mod_quiz_get_quizzes_by_courses':
              return _json({'quizzes': []});
            case 'gradereport_user_get_grade_items':
              return _json({'usergrades': []});
            case 'mod_forum_get_forums_by_courses':
              return _json([]);
            default:
              return _json({});
          }
        });

      final db = InMemoryStore();
      final secrets = _MemSecrets();
      await secrets.writeMoodleToken('tok');
      await db.setConfig('moodle_url', 'https://e-learning.msa.edu.eg');
      await db.setConfig('moodle_user_id', '42');
      await db.setConfig('moodle_auth_expired', '1');

      final container = ProviderContainer(overrides: [
        localStoreProvider.overrideWithValue(db),
        secureStoreProvider.overrideWithValue(secrets),
        notificationServiceProvider.overrideWithValue(_NoopNotifications()),
        moodleClientProvider.overrideWithValue(MoodleClient(dio: dio)),
        onlineCheckProvider.overrideWithValue(() async => true),
      ]);
      addTearDown(container.dispose);
      await container.read(appControllerProvider.future);

      // Run 1: assignments discovery fails with 504 -> authExpired cleared (courses worked), baseline NOT set!
      await container.read(syncNotifierProvider.notifier).syncAllSources(manual: true);
      expect(await db.getConfig('moodle_baseline_done'), isNull);
      expect(await SyncHealthPolicy(db).isAuthExpired('moodle'), isFalse);

      // Run 2: assignments recover -> baseline completes with ZERO spam ChangeEvents!
      failAssigns = false;
      await container.read(syncNotifierProvider.notifier).syncAllSources(manual: true);
      expect(await db.getConfig('moodle_baseline_done'), '1');
      expect(await db.loadAssessments(), hasLength(2));
      expect(await db.loadChangeEvents(), isEmpty);
    });
  });

  group('Course aliases, clean names, assignment types, extensions & quiz attempts', () {
    test('mapCourses extracts all cross-listed aliases, cleans subject names, and links timetable alias courses', () {
      const existing = ScheduleData(
        courses: [
          Course(id: 'CSE262', name: 'Software Engineering'),
        ],
      );
      final mapped = MoodleMappers.mapCourses(
        rawCourses: [
          {'id': 2956, 'shortname': 'CSE354', 'fullname': 'Data Structure (CSE334/CSE354/CSE261)'},
          {'id': 1686, 'shortname': 'GSE211', 'fullname': 'GSE211/MAT351 - Mathematical Analysis &amp; Numerical Methods'},
          {'id': 1743, 'shortname': 'CSE452', 'fullname': 'Software Engineering (CSE452/CSE532/CSE262)'},
          {'id': 9999, 'shortname': 'CS101', 'fullname': 'CS101'},
        ],
        existingSchedule: existing,
      );

      final ds = mapped.byMoodleId[2956]!;
      expect(ds.id, 'CSE354');
      expect(ds.name, 'Data Structure');
      expect(ds.aliases, containsAll(['CSE334', 'CSE261']));

      final math = mapped.byMoodleId[1686]!;
      expect(math.id, 'GSE211');
      expect(math.name, 'Mathematical Analysis & Numerical Methods');
      expect(math.aliases, contains('MAT351'));

      // Existing timetable course CSE262 matched via cross-listed alias in Moodle fullname!
      final se = mapped.byMoodleId[1743]!;
      expect(se.id, 'CSE262');
      expect(se.moodleId, 1743);
      expect(se.aliases, containsAll(['CSE452', 'CSE532']));

      // Course whose fullname is only a code never produces an empty name.
      expect(mapped.byMoodleId[9999]!.name, 'CS101');
    });

    test('mapAssignment classifies E-Portfolio Quizzes and Final Lab honestly and applySubmissionStatus updates provenance & stale cutoff', () {
      const course = Course(id: 'CSE241', name: 'Electronic Design Automation', moodleId: 2628);
      final dueEpoch = DateTime(2026, 12, 20, 23, 59).millisecondsSinceEpoch ~/ 1000;
      final extEpoch = DateTime(2026, 12, 25, 23, 59).millisecondsSinceEpoch ~/ 1000;

      final portfolioQuiz = MoodleMappers.mapAssignment(
        raw: {'id': 1, 'cmid': 10, 'name': 'E-Portfolio (Quizzes)', 'duedate': dueEpoch},
        course: course,
        cleanBase: 'https://e-learning.msa.edu.eg',
        nowIso: '2026-12-26T00:00:00Z',
      )!;
      expect(portfolioQuiz.type, AssessmentType.assignment);

      final finalLab = MoodleMappers.mapAssignment(
        raw: {'id': 2, 'cmid': 11, 'name': 'Final Lab', 'duedate': dueEpoch, 'cutoffdate': dueEpoch},
        course: course,
        cleanBase: 'https://e-learning.msa.edu.eg',
        nowIso: '2026-12-26T00:00:00Z',
      )!;
      expect(finalLab.type, AssessmentType.labAssessment);

      final extended = MoodleMappers.applySubmissionStatus(finalLab, {
        'lastattempt': {
          'submission': {'status': 'new'},
          'gradingstatus': 'notgraded',
          'extensionduedate': extEpoch,
        },
      });
      expect(extended.dateIso, '2026-12-25');
      expect(extended.provenanceNote, contains('extended'));
      expect(extended.cutoffIso, isNull); // Stale earlier cutoff cleared cleanly!
    });

    test('enriches Moodle quizzes with mod_quiz_get_user_attempts and gradebook scores', () async {
      final openEpoch = DateTime.utc(2026, 12, 20, 18, 0).millisecondsSinceEpoch ~/ 1000;
      final closeEpoch = DateTime.utc(2026, 12, 20, 21, 59).millisecondsSinceEpoch ~/ 1000;
      final dio = Dio()
        ..httpClientAdapter = _FnAdapter((opts) async {
          final body = opts.data as Map<String, dynamic>;
          final fn = body['wsfunction'] as String;
          switch (fn) {
            case 'core_enrol_get_users_courses':
              return _json([{'id': 1686, 'shortname': 'GSE211', 'fullname': 'Numerical Methods'}]);
            case 'mod_assign_get_assignments':
              return _json({'courses': []});
            case 'mod_quiz_get_quizzes_by_courses':
              return _json({
                'quizzes': [
                  {'id': 3077, 'course': 1686, 'coursemodule': 107438, 'name': 'Online Quiz 1', 'timeopen': openEpoch, 'timeclose': closeEpoch},
                  {'id': 3078, 'course': 1686, 'coursemodule': 107440, 'name': 'Online Quiz 2', 'timeopen': openEpoch, 'timeclose': closeEpoch},
                  {'id': 3079, 'course': 1686, 'coursemodule': 107441, 'name': 'Online Quiz 3', 'timeopen': openEpoch, 'timeclose': closeEpoch},
                ],
              });
            case 'mod_quiz_get_user_attempts':
              final qid = (body['quizid'] as num).toInt();
              if (qid == 3077) {
                return _json({'attempts': [{'state': 'finished', 'sumgrades': 10}]});
              }
              if (qid == 3078) {
                return _json({'attempts': [{'state': 'finished', 'sumgrades': null}]});
              }
              return _json({'attempts': []});
            case 'gradereport_user_get_grade_items':
              return _json({
                'usergrades': [
                  {
                    'userid': 42,
                    'gradeitems': [
                      {
                        'id': 37663,
                        'itemtype': 'mod',
                        'itemmodule': 'quiz',
                        'iteminstance': 3077,
                        'cmid': 107438,
                        'itemname': 'Online Quiz 1',
                        'graderaw': 10,
                        'grademax': 10,
                      },
                    ],
                  },
                ],
              });
            case 'mod_forum_get_forums_by_courses':
              return _json([]);
            default:
              return _json({});
          }
        });

      final payload = await MoodleClient(dio: dio).syncAll(
        baseUrl: 'https://e-learning.msa.edu.eg',
        token: 'tok',
        existingSchedule: const ScheduleData(),
        nowUtc: DateTime.utc(2026, 12, 26),
        cachedUserId: 42,
      );

      final q1 = payload.assessments.firstWhere((a) => a.id == 'moodle:quiz:3077');
      final q2 = payload.assessments.firstWhere((a) => a.id == 'moodle:quiz:3078');
      final q3 = payload.assessments.firstWhere((a) => a.id == 'moodle:quiz:3079');
      expect(q1.submissionStatus, SubmissionStatus.graded);
      expect(q1.rawScore, 10.0);
      expect(q1.maxScore, 10.0);
      expect(q2.submissionStatus, SubmissionStatus.submitted);
      expect(q3.submissionStatus, SubmissionStatus.notSubmitted);
    });
  });

  group('Gradebook hygiene, scale grades & coursework bundling', () {
    test('skips hidden, dropped, and orphaned deleted-module ghosts while preserving manual, scale, and grademin!=0 grades', () {
      const course = Course(id: 'GSE211', name: 'Numerical Methods');
      final grades = MoodleGradeMapper.mapGrades(
        rawGrades: {
          'usergrades': [
            {
              'userid': 42,
              'gradeitems': [
                {'id': 1, 'itemtype': 'mod', 'itemmodule': 'assign', 'cmid': 10, 'itemname': 'Dropped Project', 'graderaw': null, 'grademax': 15, 'gradeishidden': true, 'status': 'dropped'},
                {'id': 2, 'itemtype': 'manual', 'itemname': 'Hidden Int Flag', 'graderaw': 5, 'grademax': 10, 'gradeishidden': 1},
                {'id': 3, 'itemtype': 'mod', 'itemmodule': 'attendance', 'cmid': null, 'itemname': 'Orphan Attendance', 'graderaw': null, 'grademax': 5, 'gradeformatted': '-'},
                {'id': 4, 'itemtype': 'mod', 'itemmodule': 'turnitintooltwo', 'cmid': null, 'itemname': 'M26', 'graderaw': null, 'grademax': 100, 'gradeformatted': '-'},
                {'id': 5, 'itemtype': 'manual', 'itemname': 'Class Quiz 1', 'graderaw': 7, 'grademax': 10, 'gradeformatted': '7.00'},
                {'id': 6, 'itemtype': 'mod', 'itemmodule': 'assign', 'cmid': null, 'itemname': 'Scale Rubric', 'graderaw': null, 'grademax': 4, 'gradeformatted': 'Satisfactory'},
                {'id': 7, 'itemtype': 'mod', 'itemmodule': 'assign', 'cmid': 12, 'itemname': 'Shifted Range', 'grademin': 2, 'grademax': 10, 'graderaw': 6, 'gradeformatted': '6.00'},
              ],
            },
          ],
        },
        course: course,
        nowIso: '2026-12-26T00:00:00Z',
        userId: 42,
      );

      expect(grades.map((g) => g.moodleItemId).toList(), [5, 6, 7]);
      final shifted = grades.firstWhere((g) => g.moodleItemId == 7);
      expect(shifted.computedPercent, closeTo(50.0, 0.01));
      expect(isBundledCourseworkItem(const GradeItem(id: 'e1', courseId: 'CSE252', name: 'Experiment 3')), isTrue);
      expect(isBundledCourseworkItem(const GradeItem(id: 'p1', courseId: 'CSE354', name: 'Participation 4')), isTrue);
    });
  });

  group('Forum announcement parsing, deduplication & parser accuracy', () {
    test('deduplicates forum announcements against authoritative Moodle quizzes, preserves URL, and parses full body', () async {
      final quizOpen = DateTime.utc(2026, 12, 20, 18, 0).millisecondsSinceEpoch ~/ 1000;
      final quizClose = DateTime.utc(2026, 12, 20, 21, 59).millisecondsSinceEpoch ~/ 1000;
      final postEpoch = DateTime.utc(2026, 12, 10, 12, 0).millisecondsSinceEpoch ~/ 1000;
      final padding = 'Course preparation instructions and required reading details. ' * 9; // > 500 chars!

      final dio = Dio()
        ..httpClientAdapter = _FnAdapter((opts) async {
          final body = opts.data as Map<String, dynamic>;
          final fn = body['wsfunction'] as String;
          switch (fn) {
            case 'core_enrol_get_users_courses':
              return _json([{'id': 1686, 'shortname': 'GSE211', 'fullname': 'Numerical Methods'}]);
            case 'mod_assign_get_assignments':
              return _json({'courses': []});
            case 'mod_quiz_get_quizzes_by_courses':
              return _json({
                'quizzes': [
                  {'id': 3078, 'course': 1686, 'coursemodule': 107440, 'name': 'Online Quiz 2', 'timeopen': quizOpen, 'timeclose': quizClose},
                ],
              });
            case 'mod_quiz_get_user_attempts':
              return _json({'attempts': []});
            case 'gradereport_user_get_grade_items':
              return _json({'usergrades': []});
            case 'mod_forum_get_forums_by_courses':
              return _json([{'id': 3454, 'course': 1686, 'name': 'Announcements'}]);
            case 'mod_forum_get_forum_discussions':
              return _json({
                'discussions': [
                  {
                    'discussion': 177089,
                    'subject': 'Online Quiz 2',
                    'userfullname': 'Dr. Instructor',
                    'timemodified': postEpoch,
                    'message': '<p>Online Quiz 2 will be held on Sunday, December 20, 2026.</p>',
                  },
                  {
                    'discussion': 175689,
                    'subject': 'Class Quiz 3',
                    'userfullname': 'Dr. Instructor',
                    'timemodified': postEpoch,
                    'message': '<p>$padding The quiz will be held on Monday (14/12) during lecture.</p>',
                  },
                ],
              });
            default:
              return _json({});
          }
        });

      final payload = await MoodleClient(dio: dio).syncAll(
        baseUrl: 'https://e-learning.msa.edu.eg',
        token: 'tok',
        existingSchedule: const ScheduleData(),
        nowUtc: DateTime.utc(2026, 12, 12),
        cachedUserId: 42,
        parseForumAnnouncements: true,
      );

      // Online Quiz 2 forum post was deduplicated against authoritative moodle:quiz:3078!
      expect(payload.assessments.where((a) => a.title.contains('Quiz 2')), hasLength(1));
      expect(payload.assessments.firstWhere((a) => a.title.contains('Quiz 2')).id, 'moodle:quiz:3078');

      // Class Quiz 3 parsed full body past char 400, extracted Monday (14/12), clean ID, and preserved forum URL!
      final q3 = payload.assessments.firstWhere((a) => a.id == 'moodle:forum_ann:175689');
      expect(q3.dateIso, '2026-12-14');
      expect(q3.sourceUrl, 'https://e-learning.msa.edu.eg/mod/forum/discuss.php?d=175689');
    });

    test('AssessmentClassifier and DateTimeExtractor fix Final Reminder false positives, "20th of Dec", and contextual dd/mm without matching scores', () {
      const parser = AnnouncementParser();
      const schedule = ScheduleData(
        courses: [Course(id: 'CSE354', name: 'Data Structure')],
      );
      final ref = DateTime.utc(2026, 12, 12);

      final res = parser.parseBatch(
        [
          const RawEmail(
            id: 'e1',
            subject: 'Final Reminder: Project Team Registration Form',
            from: 'Dr. Ada',
            date: '2026-12-06T12:00:00Z',
            body: 'Please submit your team registration form by 7 Nov 2026. Final project groups are 10/10 marks.',
            courseIdHint: 'CSE354',
            source: AssessmentSource.moodle,
          ),
          const RawEmail(
            id: 'e2',
            subject: 'In-Class Assignment 4',
            from: 'Dr. Ada',
            date: '2026-12-14T12:00:00Z',
            body: 'Deadline is Sunday 20th of Dec at 2:00 PM. Worth 10/10 marks.',
            courseIdHint: 'CSE354',
            source: AssessmentSource.moodle,
          ),
          const RawEmail(
            id: 'e3',
            subject: 'Quiz 2',
            from: 'Dr. Ada',
            date: '2026-12-07T18:00:00Z',
            body: 'There will be a quiz worth 8/10 points with date TBA.',
            courseIdHint: 'CSE354',
            source: AssessmentSource.moodle,
          ),
        ],
        schedule: schedule,
        refDate: ref,
      );

      // e1 must NOT be classified as a Final Exam!
      expect(res.assessments.where((a) => a.type == AssessmentType.finalExam), isEmpty);

      // e2 extracts "20th of Dec" cleanly as 2026-12-20.
      final a2 = res.assessments.firstWhere((a) => a.id == 'e2');
      expect(a2.dateIso, '2026-12-20');

      // e3 does NOT fabricate a date from "8/10 points".
      final a3 = res.assessments.firstWhere((a) => a.id == 'e3');
      expect(a3.dateIso, isNull);
    });

    test('incremental sync persists newly graded scores/feedback, clears superseded cutoffIso without diff loops, and avoids 1970 forum dates', () async {
      final baseDue = DateTime.utc(2026, 12, 20, 21, 59).millisecondsSinceEpoch ~/ 1000;
      final extDue = DateTime.utc(2026, 12, 25, 21, 59).millisecondsSinceEpoch ~/ 1000;
      var graded = false;
      var extended = false;

      final dio = Dio()
        ..httpClientAdapter = _FnAdapter((opts) async {
          final body = opts.data as Map<String, dynamic>;
          final fn = body['wsfunction'] as String;
          switch (fn) {
            case 'core_enrol_get_users_courses':
              return _json([{'id': 2628, 'shortname': 'CSE241', 'fullname': 'Electronic Design Automation'}]);
            case 'mod_assign_get_assignments':
              return _json({
                'courses': [
                  {
                    'id': 2628,
                    'assignments': [
                      {'id': 57034, 'cmid': 404750, 'name': 'Lab 1', 'duedate': baseDue, 'cutoffdate': baseDue},
                    ],
                  },
                ],
              });
            case 'mod_assign_get_submission_status':
              return _json({
                'lastattempt': {
                  'submission': {'status': graded ? 'submitted' : 'new'},
                  'gradingstatus': graded ? 'graded' : 'notgraded',
                  'extensionduedate': extended ? extDue : 0,
                },
              });
            case 'gradereport_user_get_grade_items':
              return _json({
                'usergrades': [
                  {
                    'userid': 42,
                    'gradeitems': [
                      {
                        'id': 9001,
                        'itemtype': 'mod',
                        'itemmodule': 'assign',
                        'iteminstance': 57034,
                        'cmid': 404750,
                        'itemname': 'Lab 1',
                        'graderaw': graded ? 9.5 : null,
                        'grademax': 10,
                        'feedback': graded ? '<p>Clean timing diagram.</p>' : '',
                      },
                    ],
                  },
                ],
              });
            case 'mod_quiz_get_quizzes_by_courses':
              return _json({'quizzes': []});
            case 'mod_forum_get_forums_by_courses':
              return _json([]);
            default:
              return _json({});
          }
        });

      final db = InMemoryStore();
      final secrets = _MemSecrets();
      await secrets.writeMoodleToken('tok');
      await db.setConfig('moodle_url', 'https://e-learning.msa.edu.eg');
      await db.setConfig('moodle_user_id', '42');

      final container = ProviderContainer(overrides: [
        localStoreProvider.overrideWithValue(db),
        secureStoreProvider.overrideWithValue(secrets),
        notificationServiceProvider.overrideWithValue(_NoopNotifications()),
        moodleClientProvider.overrideWithValue(MoodleClient(dio: dio)),
        onlineCheckProvider.overrideWithValue(() async => true),
      ]);
      addTearDown(container.dispose);
      await container.read(appControllerProvider.future);

      // Sync 1 (baseline): ungraded with cutoffdate == baseDue
      await container.read(syncNotifierProvider.notifier).syncAllSources(manual: true);
      final after1 = (await db.loadAssessments()).single;
      expect(after1.cutoffIso, isNotNull);
      expect(after1.rawScore, isNull);

      // Sync 2: instructor extends deadline AND grades Lab 1
      extended = true;
      graded = true;
      await container.read(syncNotifierProvider.notifier).syncAllSources(manual: true);
      final after2 = (await db.loadAssessments()).single;
      expect(after2.cutoffIso, isNull); // Cleared in SQLite, not resurrected!
      expect(after2.rawScore, 9.5);
      expect(after2.maxScore, 10.0);
      expect(after2.feedback, 'Clean timing diagram.');
      expect(after2.provenanceNote, contains('extended'));

      // Sync 3: identical state -> ZERO duplicate diffs (strict idempotency!)
      final changesAfter2 = (await db.loadChangeEvents()).length;
      await container.read(syncNotifierProvider.notifier).syncAllSources(manual: true);
      expect((await db.loadChangeEvents()).length, changesAfter2);

      // Forum post with missing timestamp never anchors to 1970-01-01.
      final emails = MoodleMappers.forumPostsToRawEmails(
        const [
          ForumPost(
            id: 'moodle:forum:99',
            courseId: 'CSE241',
            forumName: 'News',
            subject: 'Quiz 2',
            modifiedEpoch: 0,
            message: 'Quiz 2 next week',
          ),
        ],
        fallbackNowUtc: DateTime.utc(2026, 12, 26),
      );
      expect(emails.single.date, startsWith('2026-12-26'));
    });

    test('deduplicateForumAssessments never drops distinct Class Quiz vs Online Quiz or Project 1 vs Assignment 1', () {
      final kept = MoodleEnrichment.deduplicateForumAssessments(
        forumAssessments: const [
          Assessment(
            id: 'moodle:forum_ann:1',
            courseId: 'GSE211',
            title: 'Quiz 2: GSE211',
            type: AssessmentType.classQuiz,
            source: AssessmentSource.moodle,
            dateIso: '2026-12-18',
          ),
          Assessment(
            id: 'moodle:forum_ann:2',
            courseId: 'GSE211',
            title: 'Project 1',
            type: AssessmentType.assignment,
            source: AssessmentSource.moodle,
            dateIso: '2026-12-18',
          ),
          Assessment(
            id: 'moodle:forum_ann:3',
            courseId: 'GSE211',
            title: 'Quiz 2: GSE211',
            type: AssessmentType.onlineQuiz,
            source: AssessmentSource.moodle,
            dateIso: '2026-12-20',
          ),
        ],
        authoritative: const [
          Assessment(
            id: 'moodle:quiz:3078',
            courseId: 'GSE211',
            title: 'Online Quiz 2',
            type: AssessmentType.onlineQuiz,
            source: AssessmentSource.moodle,
            dateIso: '2026-12-20',
          ),
          Assessment(
            id: 'moodle:assign:101',
            courseId: 'GSE211',
            title: 'Assignment 1',
            type: AssessmentType.assignment,
            source: AssessmentSource.moodle,
            dateIso: '2026-12-18',
          ),
        ],
      );
      expect(kept.map((a) => a.id).toList(), ['moodle:forum_ann:1', 'moodle:forum_ann:2']);
    });

    testWidgets('CourseGradesTab renders long Moodle scale labels without overflow at 360x800', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildObservatoryTheme(AppThemeMode.obsidianNight),
          home: const Scaffold(
            body: CourseGradesTab(
              course: Course(id: 'CSE354', name: 'Data Structure'),
              isReadOnly: false,
              grades: [
                GradeItem(
                  id: 'g1',
                  courseId: 'CSE354',
                  name: 'Oral Defense Evaluation Rubric',
                  formattedGrade: 'Demonstrates outstanding competence',
                ),
                GradeItem(
                  id: 'g2',
                  courseId: 'CSE354',
                  name: 'Experiment 1 Scale Rubric',
                  formattedGrade: 'Not yet competent in lab setup',
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Demonstrates outstanding competence'), findsOneWidget);

      await tester.tap(find.text('Labs, Quizzes & Portfolio'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Not yet competent in lab setup'), findsOneWidget);
    });
  });
}
