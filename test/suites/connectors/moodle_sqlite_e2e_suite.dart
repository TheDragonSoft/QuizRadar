import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/connectors/moodle/moodle_client.dart';
import 'package:quizradar/core/db/in_memory_store.dart';
import 'package:quizradar/core/db/local_store.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/platform/notifications.dart';
import 'package:quizradar/platform/secure_store.dart';
import 'package:quizradar/state/app_controller.dart';
import 'package:quizradar/state/sync_health_policy.dart';
import 'package:quizradar/theme/tokens.dart';
import 'package:quizradar/ui/courses/course_grades_tab.dart';
import 'package:quizradar/ui/settings/settings_sync_diagnostics_card.dart';

class _MemSecrets extends SecureSecretStore {
  final _s = <String, String>{};
  @override Future<String?> readMoodleToken() async => _s['moodle'];
  @override Future<void> writeMoodleToken(String token) async => _s['moodle'] = token;
  @override Future<void> clearMoodleToken() async => _s.remove('moodle');
  @override Future<String?> readGmailAccessToken() async => null;
  @override Future<void> writeGmailAccessToken(String token) async {}
  @override Future<String?> readGmailRefreshToken() async => null;
  @override Future<void> writeGmailRefreshToken(String token) async {}
  @override Future<int?> readGmailExpiresAtEpoch() async => null;
  @override Future<void> writeGmailExpiresAtEpoch(int epochSeconds) async {}
  @override Future<void> clearGmailTokens() async {}
  @override Future<String?> readGeminiApiKey() async => null;
  @override Future<void> writeGeminiApiKey(String key) async {}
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

class _Moodle5FixtureServer implements HttpClientAdapter {
  _Moodle5FixtureServer({required this.nowUtc});

  final DateTime nowUtc;
  bool tokenExpired = false;
  bool phase2Updates = false;
  final List<String> wsCalls = [];

  int _epoch(Duration offset) => nowUtc.add(offset).millisecondsSinceEpoch ~/ 1000;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    ResponseBody ok(Object data) => ResponseBody.fromString(
      jsonEncode(data),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

    if (options.path.endsWith('/login/token.php')) {
      return ok({'token': 'secret_moodle_5_tok_xyz'});
    }

    final body = options.data as Map<String, dynamic>;
    final fn = body['wsfunction'] as String;
    wsCalls.add(fn);

    if (tokenExpired) {
      return ok({
        'exception': 'moodle_exception',
        'errorcode': 'invalidtoken',
        'message': 'Invalid token - token not found',
      });
    }

    final dueSoon = _epoch(const Duration(days: 2));
    final extSoon = _epoch(const Duration(days: 6));
    final oldDue = _epoch(const Duration(days: -90));
    final quizOpen = _epoch(const Duration(days: 4));
    final quizClose = _epoch(const Duration(days: 4, hours: 2));
    final postEpoch = _epoch(const Duration(days: -3));
    final longIntro = 'Required syllabus material and detailed instructions for students. ' * 9;

    switch (fn) {
      case 'core_webservice_get_site_info':
        return ok({
          'sitename': 'University E-Learning',
          'userid': 1001,
          'fullname': 'Demo Student',
          'username': 'demo_student',
          'siteurl': 'https://lms.example.edu',
        });

      case 'core_enrol_get_users_courses':
        return ok([
          {'id': 201, 'shortname': 'CSE354', 'fullname': 'Data Structure (CSE334/CSE354/CSE261)'},
          {'id': 202, 'shortname': 'GSE211', 'fullname': 'GSE211/MAT351 - Mathematical Analysis &amp; Numerical Methods'},
          {'id': 203, 'shortname': 'CSE452', 'fullname': 'Software Engineering (CSE452/CSE532/CSE262)'},
          {'id': 204, 'shortname': 'CSE241', 'fullname': 'Electronic Design Automation'},
          {'id': 9999, 'shortname': 'OLD101', 'fullname': 'Ignored Archived Course'},
        ]);

      case 'mod_assign_get_assignments':
        final cids = <int>{};
        for (var i = 0; body.containsKey('courseids[$i]'); i++) {
          final cid = (body['courseids[$i]'] as num?)?.toInt();
          if (cid != null) cids.add(cid);
        }
        return ok({
          'courses': [
            if (cids.contains(201))
              {
                'id': 201,
                'assignments': [
                  {'id': 11, 'cmid': 1101, 'name': 'PORTFOLIO Quizzes', 'duedate': dueSoon},
                  {'id': 12, 'cmid': 1102, 'name': 'Old Assignment 1', 'duedate': oldDue},
                ],
              },
            if (cids.contains(203))
              {
                'id': 203,
                'assignments': [
                  {'id': 31, 'cmid': 1301, 'name': 'Project Submission', 'duedate': dueSoon},
                  {'id': 32, 'cmid': 1302, 'name': 'E-Portfolio (Quizzes)', 'duedate': dueSoon},
                ],
              },
            if (cids.contains(204))
              {
                'id': 204,
                'assignments': [
                  {'id': 41, 'cmid': 1401, 'name': 'Final Lab', 'duedate': dueSoon, 'cutoffdate': dueSoon},
                ],
              },
          ],
        });

      case 'mod_quiz_get_quizzes_by_courses':
        return ok({
          'quizzes': [
            {
              'id': 701,
              'course': 202,
              'coursemodule': 2201,
              'name': 'Online Quiz 2',
              'timeopen': quizOpen,
              'timeclose': quizClose,
            },
          ],
        });

      case 'mod_quiz_get_user_attempts':
        return ok({
          'attempts': phase2Updates
              ? [{'state': 'finished', 'sumgrades': 9.0}]
              : <dynamic>[],
        });

      case 'gradereport_user_get_grade_items':
        final cid = (body['courseid'] as num).toInt();
        if (cid == 203) {
          // Real Moodle 5.0 server-side PHP gradebook bug on one course
          return ok({
            'exception': 'Error',
            'message': 'Attempt to modify property "grade_item" on bool',
          });
        }
        if (cid == 201) {
          return ok({
            'usergrades': [
              {
                'userid': 1001,
                'gradeitems': [
                  {'id': 5001, 'itemtype': 'course', 'itemname': 'Course total', 'graderaw': 90, 'grademax': 111},
                  {'id': 5002, 'itemtype': 'mod', 'itemmodule': 'assign', 'iteminstance': 12, 'cmid': 1102, 'itemname': 'Old Assignment 1', 'graderaw': 9, 'grademax': 10, 'feedback': '<p>Clean code</p>'},
                  {'id': 5003, 'itemtype': 'mod', 'itemmodule': 'attendance', 'cmid': 1105, 'itemname': 'Lecture Attendance', 'graderaw': phase2Updates ? 80 : 75, 'grademax': 100},
                  {'id': 5004, 'itemtype': 'mod', 'itemmodule': 'attendance', 'cmid': null, 'itemname': 'Orphan Ghost Attendance', 'graderaw': null, 'grademax': 5, 'gradeformatted': '-'},
                  {'id': 5005, 'itemtype': 'manual', 'itemname': 'Hidden Dropped Item', 'graderaw': null, 'grademax': 10, 'gradeishidden': true, 'status': 'dropped'},
                  {'id': 5006, 'itemtype': 'mod', 'itemmodule': 'assign', 'cmid': 1106, 'itemname': 'Experiment 1', 'grademin': 2, 'grademax': 10, 'graderaw': 6},
                  {'id': 5007, 'itemtype': 'mod', 'itemmodule': 'assign', 'cmid': 1107, 'itemname': 'Oral Rubric', 'graderaw': null, 'grademax': 4, 'gradeformatted': 'Demonstrates strong mastery'},
                ],
              },
            ],
          });
        }
        if (cid == 204) {
          return ok({
            'usergrades': [
              {
                'userid': 1001,
                'gradeitems': [
                  {
                    'id': 5401,
                    'itemtype': 'mod',
                    'itemmodule': 'assign',
                    'iteminstance': 41,
                    'cmid': 1401,
                    'itemname': 'Final Lab',
                    'graderaw': phase2Updates ? 10 : null,
                    'grademax': 10,
                    'feedback': phase2Updates ? '<p>Verified hardware run.</p>' : '',
                  },
                  if (phase2Updates)
                    {
                      'id': 5402,
                      'itemtype': 'manual',
                      'itemname': 'Class Quiz 2',
                      'graderaw': 9,
                      'grademax': 10,
                    },
                ],
              },
            ],
          });
        }
        return ok({'usergrades': []});

      case 'mod_assign_get_submission_status':
        final aid = (body['assignid'] as num).toInt();
        if (aid == 31 || aid == 32) {
          // Should be short-circuited by Wave 1 broken-gradebook circuit breaker!
          return ok({'exception': 'Error', 'message': 'Attempt to modify property "grade_item" on bool'});
        }
        if (aid == 41) {
          return ok({
            'lastattempt': {
              'submission': {'status': phase2Updates ? 'submitted' : 'new'},
              'gradingstatus': phase2Updates ? 'graded' : 'notgraded',
              'extensionduedate': phase2Updates ? extSoon : 0,
            },
          });
        }
        return ok({'lastattempt': {'submission': {'status': 'submitted'}, 'gradingstatus': 'notgraded'}});

      case 'mod_forum_get_forums_by_courses':
        return ok([
          {'id': 801, 'course': 202, 'name': 'Announcements'},
          {'id': 802, 'course': 201, 'name': 'Announcements'},
        ]);

      case 'mod_forum_get_forum_discussions':
        final fid = (body['forumid'] as num).toInt();
        if (fid == 801) {
          final quizDate = nowUtc.add(const Duration(days: 4));
          final isoDay = '${quizDate.year}-${quizDate.month.toString().padLeft(2, '0')}-${quizDate.day.toString().padLeft(2, '0')}';
          return ok({
            'discussions': [
              {
                'discussion': 9001,
                'subject': 'Online Quiz 2',
                'userfullname': 'Dr. Math',
                'timemodified': postEpoch,
                'message': '<p>Online Quiz 2 is scheduled for $isoDay.</p>',
              },
              {
                'discussion': 9002,
                'subject': 'Class Quiz 2',
                'userfullname': 'Dr. Math',
                'timemodified': postEpoch,
                'message': '<p>$longIntro Class Quiz 2 will take place on Sunday 20th of Dec during lecture.</p>',
              },
            ],
          });
        }
        return ok({
          'discussions': [
            {
              'discussion': 9101,
              'subject': 'Final Reminder: Project Team Registration Form',
              'userfullname': 'Dr. CS',
              'timemodified': postEpoch,
              'message': '<p>Please submit your registration form.</p>',
            },
            if (phase2Updates)
              {
                'discussion': 9102,
                'subject': 'Quiz 3 Schedule',
                'userfullname': 'Dr. CS',
                'timemodified': _epoch(const Duration(hours: -1)),
                'message': '<p>Quiz 3 will be held on Monday (14/12) during lecture.</p>',
              },
          ],
        });

      default:
        return ok({});
    }
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  group('Moodle 5.0 full SQLite E2E lifecycle (connect -> baseline -> incremental -> idempotent -> disconnect)', () {
    test('end-to-end 3-sync SQLite persistence, cross-listed alias linking, broken-course circuit breaker & safe disconnect', () async {
      final sqlite = await LocalStore.open(inMemory: true);
      addTearDown(sqlite.close);
      final secrets = _MemSecrets();
      final server = _Moodle5FixtureServer(nowUtc: DateTime.now().toUtc());
      final client = MoodleClient(dio: Dio()..httpClientAdapter = server);

      // Seed pre-existing timetable course registered under cross-listed alias CSE262,
      // a manual assessment, an ignored Moodle course (#9999), and a user-renamed course.
      await sqlite.saveCourses(const [
        Course(id: 'CSE262', name: 'Software Engineering (Timetable)'),
        Course(id: 'CSE241', name: 'My Custom EDA Name', moodleId: 204, nameOverridden: true),
      ]);
      await sqlite.saveSlot(const ScheduleSlot(
        id: 'slot_se_mon',
        courseId: 'CSE262',
        dayIndex: 1,
        startTime: '10:00',
        endTime: '11:30',
        room: 'Hall B',
      ));
      await sqlite.upsertAssessments(const [
        Assessment(
          id: 'manual:study:1',
          courseId: 'CSE262',
          title: 'Personal Midterm Prep',
          type: AssessmentType.midtermExam,
          source: AssessmentSource.manual,
          dateIso: '2026-12-30',
        ),
      ]);
      await sqlite.setIgnoredMoodleCourseIds({9999});

      final container = ProviderContainer(overrides: [
        localStoreProvider.overrideWithValue(sqlite),
        secureStoreProvider.overrideWithValue(secrets),
        notificationServiceProvider.overrideWithValue(_NoopNotifications()),
        moodleClientProvider.overrideWithValue(client),
        onlineCheckProvider.overrideWithValue(() async => true),
      ]);
      addTearDown(container.dispose);
      await container.read(appControllerProvider.future);

      // 1. Connect via password (token stays strictly in SecureStore, NEVER in SQLite kv!)
      await container.read(authNotifierProvider.notifier).connectMoodle(
        baseUrl: 'lms.example.edu/my/courses.php',
        username: 'demo_student',
        password: 'pw',
      );
      expect(await secrets.readMoodleToken(), 'secret_moodle_5_tok_xyz');
      expect(await sqlite.getConfig('moodle_url'), 'https://lms.example.edu');
      expect(await sqlite.getConfig('moodle_token'), isNull);

      // 2. Sync 1 (Baseline on real SQLite)
      await container.read(syncNotifierProvider.notifier).syncSingleSource('moodle');
      expect(await sqlite.getConfig('moodle_baseline_done'), '1');
      expect(await sqlite.loadChangeEvents(), isEmpty); // INV-06 zero baseline noise!

      final courses1 = await sqlite.loadCourses();
      expect(courses1.any((c) => c.moodleId == 9999), isFalse); // Ignored course skipped
      final se = courses1.firstWhere((c) => c.id == 'CSE262'); // Linked via cross-listed alias!
      expect(se.moodleId, 203);
      expect(se.aliases, containsAll(['CSE452', 'CSE532']));
      final ds = courses1.firstWhere((c) => c.id == 'CSE354');
      expect(ds.name, 'Data Structure');
      expect(ds.aliases, containsAll(['CSE334', 'CSE261']));
      final eda = courses1.firstWhere((c) => c.id == 'CSE241');
      expect(eda.name, 'My Custom EDA Name'); // nameOverridden honored!

      // Broken Course #203 short-circuited: 1 calm note, 0 raw PHP errors, 0 backoff
      final run1 = (await sqlite.loadSyncRuns(source: 'moodle')).first;
      expect(run1.status, SyncRunStatus.partialSuccess);
      expect(run1.errorMessage, isNot(contains('grade_item')));
      expect(run1.errorMessage, contains('Software Engineering'));
      expect(
        await SyncHealthPolicy(sqlite).shouldSkipForBackoff('moodle', DateTime.now().toUtc(), manual: false),
        isFalse,
      );

      // Verify SQLite-persisted assessments: types, old gradebook enrichment, forum dedupe & URLs
      final assess1 = await sqlite.loadAssessments();
      expect(assess1.firstWhere((a) => a.id == 'moodle:assign:11').type, AssessmentType.assignment);
      expect(assess1.firstWhere((a) => a.id == 'moodle:assign:41').type, AssessmentType.labAssessment);
      final oldAssign = assess1.firstWhere((a) => a.id == 'moodle:assign:12');
      expect(oldAssign.rawScore, 9.0);
      expect(oldAssign.feedback, 'Clean code');
      expect(oldAssign.submissionStatus, SubmissionStatus.graded);
      // Online Quiz 2 forum post deduped, while Class Quiz 2 forum post KEPT with full body & URL!
      expect(assess1.where((a) => a.id == 'moodle:forum_ann:9001'), isEmpty);
      final classQ2 = assess1.firstWhere((a) => a.id == 'moodle:forum_ann:9002');
      expect(classQ2.type, AssessmentType.classQuiz);
      expect(classQ2.sourceUrl, 'https://lms.example.edu/mod/forum/discuss.php?d=9002');
      // Final Reminder did NOT create a fake Final Exam
      expect(assess1.where((a) => a.id == 'moodle:forum_ann:9101' && a.type == AssessmentType.finalExam), isEmpty);

      // Verify SQLite-persisted grades: orphan/hidden/course totals stripped, minScore preserved!
      final grades1 = await sqlite.loadGradeItems();
      expect(grades1.any((g) => g.moodleItemId == 5001 || g.moodleItemId == 5004 || g.moodleItemId == 5005), isFalse);
      final exp1 = grades1.firstWhere((g) => g.moodleItemId == 5006);
      expect(exp1.minScore, 2.0);
      expect(exp1.computedPercent, closeTo(50.0, 0.01));

      // 3. Sync 2 (Incremental updates on real SQLite: grade added, deadline extended + stale cutoff cleared, attendance moved, quiz graded, new forum post)
      server.phase2Updates = true;
      await container.read(syncNotifierProvider.notifier).syncSingleSource('moodle');

      final assess2 = await sqlite.loadAssessments();
      final finalLab = assess2.firstWhere((a) => a.id == 'moodle:assign:41');
      expect(finalLab.cutoffIso, isNull); // Superseded cutoff cleared in SQLite!
      expect(finalLab.rawScore, 10.0);
      expect(finalLab.feedback, 'Verified hardware run.');
      expect(finalLab.submissionStatus, SubmissionStatus.graded);
      expect(finalLab.provenanceNote, contains('extended'));
      final onlineQ2 = assess2.firstWhere((a) => a.id == 'moodle:quiz:701');
      expect(onlineQ2.submissionStatus, SubmissionStatus.graded);

      final changes2 = await sqlite.loadChangeEvents();
      expect(changes2.any((c) => c.kind == ChangeKind.sourceConflict), isFalse);
      expect(changes2.any((c) => c.kind == ChangeKind.gradeAdded), isTrue);
      expect(changes2.any((c) => c.kind == ChangeKind.gradeChanged), isTrue);
      expect(changes2.any((c) => c.kind == ChangeKind.attendanceChanged), isTrue);
      expect(changes2.any((c) => c.kind == ChangeKind.deadlineExtended), isTrue);
      expect(changes2.any((c) => c.kind == ChangeKind.submissionChanged), isTrue);
      expect(changes2.any((c) => c.kind == ChangeKind.forumPost), isTrue);

      // 4. Sync 3 (Immediate re-sync idempotency on real SQLite: 0 new diffs, 0 conflicts!)
      final changeCountBefore3 = changes2.length;
      await container.read(syncNotifierProvider.notifier).syncSingleSource('moodle');
      expect((await sqlite.loadChangeEvents()).length, changeCountBefore3);

      // 5. Disconnect with cleanup preserves manual items & timetable slots!
      final removed = await container.read(authNotifierProvider.notifier).disconnectMoodle(
        removeMoodleOnlyItems: true,
      );
      expect(removed, greaterThan(0));
      expect(await secrets.readMoodleToken(), isNull);
      final afterDisconnect = await sqlite.loadAssessments();
      expect(afterDisconnect.map((a) => a.id).toList(), ['manual:study:1']);
      expect(await sqlite.loadSlots(), hasLength(1));
    });

    test('AuthExpired pauses automatic background sync, preserves cached SQLite data, and recovers on reconnect', () async {
      final sqlite = await LocalStore.open(inMemory: true);
      addTearDown(sqlite.close);
      final secrets = _MemSecrets();
      final server = _Moodle5FixtureServer(nowUtc: DateTime.now().toUtc());
      final client = MoodleClient(dio: Dio()..httpClientAdapter = server);

      final container = ProviderContainer(overrides: [
        localStoreProvider.overrideWithValue(sqlite),
        secureStoreProvider.overrideWithValue(secrets),
        notificationServiceProvider.overrideWithValue(_NoopNotifications()),
        moodleClientProvider.overrideWithValue(client),
        onlineCheckProvider.overrideWithValue(() async => true),
      ]);
      addTearDown(container.dispose);
      await container.read(appControllerProvider.future);

      await container.read(authNotifierProvider.notifier).connectMoodleWithToken(
        baseUrl: 'https://lms.example.edu',
        token: 'tok_v1',
      );
      await container.read(syncNotifierProvider.notifier).syncSingleSource('moodle');
      final cachedCount = (await sqlite.loadAssessments()).length;
      expect(cachedCount, greaterThan(0));

      // Token expires on Moodle
      server.tokenExpired = true;
      await container.read(syncNotifierProvider.notifier).syncAllSources(manual: false);
      expect(await SyncHealthPolicy(sqlite).isAuthExpired('moodle'), isTrue);
      expect((await sqlite.loadAssessments()).length, cachedCount); // 100% cached data preserved!
      final authAlerts = (await sqlite.loadChangeEvents()).where((c) => c.kind == ChangeKind.authExpired).toList();
      expect(authAlerts, hasLength(1));

      // Subsequent automatic background sync skips cleanly without hammering Moodle!
      final callsBeforeAuto = server.wsCalls.length;
      await container.read(syncNotifierProvider.notifier).syncAllSources(manual: false);
      expect(server.wsCalls.length, callsBeforeAuto);

      // Reconnect with fresh token clears authExpired and resumes sync
      server.tokenExpired = false;
      await container.read(authNotifierProvider.notifier).connectMoodleWithToken(
        baseUrl: 'https://lms.example.edu',
        token: 'tok_v2',
      );
      expect(await SyncHealthPolicy(sqlite).isAuthExpired('moodle'), isFalse);
      await container.read(syncNotifierProvider.notifier).syncAllSources(manual: false);
      expect(server.wsCalls.length, greaterThan(callsBeforeAuto));
    });

    testWidgets('CourseGradesTab and SettingsSyncDiagnosticsCard render real Moodle 5.0 data cleanly at 360x800 in Dawn & Night', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = InMemoryStore();
      addTearDown(store.close);
      final secrets = _MemSecrets();
      final server = _Moodle5FixtureServer(nowUtc: DateTime.now().toUtc());
      final client = MoodleClient(dio: Dio()..httpClientAdapter = server);
      final container = ProviderContainer(overrides: [
        localStoreProvider.overrideWithValue(store),
        secureStoreProvider.overrideWithValue(secrets),
        notificationServiceProvider.overrideWithValue(_NoopNotifications()),
        moodleClientProvider.overrideWithValue(client),
        onlineCheckProvider.overrideWithValue(() async => true),
      ]);
      addTearDown(container.dispose);

      final dsGrades = await tester.runAsync(() async {
        await secrets.writeMoodleToken('tok');
        await store.setConfig('moodle_url', 'https://lms.example.edu');
        await store.setConfig('moodle_site_name', 'University E-Learning');
        await store.setConfig('moodle_user_id', '1001');
        await container.read(appControllerProvider.future);
        await container.read(syncNotifierProvider.notifier).syncSingleSource('moodle');
        final grades = await store.loadGradeItems();
        return grades.where((g) => g.courseId == 'CSE354').toList();
      });
      expect(dsGrades, isNotNull);

      for (final mode in [AppThemeMode.solarDawn, AppThemeMode.obsidianNight]) {
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              key: ValueKey(mode),
              theme: buildObservatoryTheme(mode),
              home: Scaffold(
                body: Column(
                  children: [
                    SettingsSyncDiagnosticsCard(onStatus: (_) {}),
                    Expanded(
                      child: CourseGradesTab(
                        course: const Course(id: 'CSE354', name: 'Data Structure'),
                        grades: dsGrades!,
                        isReadOnly: false,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'Zero overflow in ${mode.name}');
        expect(find.text('Lecture Attendance'), findsOneWidget);
        expect(find.textContaining('grade_item'), findsNothing);
        await tester.scrollUntilVisible(
          find.text('Demonstrates strong mastery'),
          120,
          scrollable: find.byType(Scrollable).last,
        );
        expect(find.text('Demonstrates strong mastery'), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'Zero overflow after scroll in ${mode.name}');
      }
    });
  });
}
