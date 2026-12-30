import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/connectors/gmail/gmail_client.dart';
import 'package:quizradar/connectors/ics/ics_client.dart';
import 'package:quizradar/connectors/moodle/moodle_client.dart';
import 'package:quizradar/core/models/models.dart';

import 'perf_benchmark_reporter.dart';
import 'perf_fixture_factory.dart';

class _CountingAdapter implements HttpClientAdapter {
  _CountingAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;
  int requestCount = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    requestCount++;
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonResponse(Object payload, {int status = 200, Map<String, List<String>>? extraHeaders}) {
  return ResponseBody.fromString(
    jsonEncode(payload),
    status,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
      ...?extraHeaders,
    },
  );
}

void main() {
  group('Performance Benchmarks — Sync & Connectors', () {
    final courses = PerfFixtureFactory.buildCourses(count: 8);
    final schedule = ScheduleData(
      semester: 'Fall 2026',
      courses: courses,
      slots: PerfFixtureFactory.buildSlots(courses, slotsPerCourse: 3),
    );
    final nowUtc = PerfFixtureFactory.refNow;

    test('Moodle sync RPC counts (8 courses, 32 assignments, 16 quizzes, 8 forums)', () async {
      final courseList = [
        for (final c in courses)
          {
            'id': c.moodleId,
            'shortname': c.id,
            'fullname': '${c.id} - ${c.name}',
            'enddate': (nowUtc.millisecondsSinceEpoch ~/ 1000) + 86400 * 60,
          },
      ];

      final dueEpoch = (nowUtc.millisecondsSinceEpoch ~/ 1000) + 86400 * 7;
      final gradedDueEpoch = (nowUtc.millisecondsSinceEpoch ~/ 1000) - 86400 * 5;

      final adapter = _CountingAdapter((opts) async {
        final data = opts.data;
        final fn = (data is Map ? data['wsfunction'] : opts.queryParameters['wsfunction']) as String? ?? '';
        switch (fn) {
          case 'core_webservice_get_site_info':
            return _jsonResponse({'userid': 42, 'sitename': 'Uni Moodle', 'fullname': 'Student'});
          case 'core_enrol_get_users_courses':
            return _jsonResponse(courseList);
          case 'mod_assign_get_assignments':
            final requestedIds = <int>[];
            if (data is Map) {
              data.forEach((k, v) {
                if (k.toString().startsWith('courseids[')) {
                  requestedIds.add(int.parse(v.toString()));
                }
              });
            }
            final targetIds = requestedIds.isEmpty
                ? courses.map((c) => c.moodleId!).toList()
                : requestedIds;
            return _jsonResponse({
              'courses': [
                for (final cid in targetIds)
                  {
                    'id': cid,
                    'assignments': [
                      for (var j = 0; j < 4; j++)
                        {
                          'id': cid * 10 + j,
                          'cmid': cid * 100 + j,
                          'name': 'Assignment ${j + 1}',
                          'duedate': j < 2 ? gradedDueEpoch : dueEpoch,
                        },
                    ],
                  },
              ],
            });
          case 'mod_quiz_get_quizzes_by_courses':
            return _jsonResponse({
              'quizzes': [
                for (final c in courses)
                  for (var j = 0; j < 2; j++)
                    {
                      'id': c.moodleId! * 10 + j,
                      'course': c.moodleId,
                      'coursemodule': c.moodleId! * 200 + j,
                      'name': 'Quiz ${j + 1}',
                      'timeclose': j == 0 ? gradedDueEpoch : dueEpoch,
                    },
              ],
            });
          case 'gradereport_user_get_grade_items':
            final cid = int.tryParse((data is Map ? data['courseid'] : '0').toString()) ?? 0;
            return _jsonResponse({
              'usergrades': [
                {
                  'courseid': cid,
                  'gradeitems': [
                    for (var j = 0; j < 2; j++)
                      {
                        'id': cid * 1000 + j,
                        'itemname': 'Assignment ${j + 1}',
                        'itemmodule': 'assign',
                        'iteminstance': cid * 10 + j,
                        'cmid': cid * 100 + j,
                        'graderaw': 18.0,
                        'grademax': 20.0,
                      },
                  ],
                },
              ],
            });
          case 'mod_assign_get_submission_status':
            return _jsonResponse({
              'lastattempt': {
                'submission': {'status': 'submitted'},
                'gradingstatus': 'graded',
              },
            });
          case 'mod_quiz_get_user_attempts':
            return _jsonResponse({
              'attempts': [
                {'state': 'finished', 'sumgrades': 9.0},
              ],
            });
          case 'mod_forum_get_forums_by_courses':
            return _jsonResponse([
              for (final c in courses)
                {
                  'id': c.moodleId! * 5,
                  'course': c.moodleId,
                  'name': 'Announcements',
                  'type': 'news',
                  'timemodified': 1700000000,
                },
            ]);
          case 'mod_forum_get_forum_discussions':
            return _jsonResponse({'discussions': const []});
          default:
            return _jsonResponse({});
        }
      });

      final dio = Dio()..httpClientAdapter = adapter;
      final client = MoodleClient(dio: dio);

      // Incremental sync with half of items already known graded
      final prevStatuses = <String, SubmissionStatus>{};
      for (final c in courses) {
        for (var j = 0; j < 2; j++) {
          prevStatuses['moodle_assign_${c.moodleId! * 10 + j}'] = SubmissionStatus.graded;
        }
      }

      final sw = Stopwatch()..start();
      final payload = await client.syncAll(
        baseUrl: 'https://moodle.uni.edu',
        token: 'tok',
        existingSchedule: schedule,
        nowUtc: nowUtc,
        cachedUserId: 42,
        previousSubmissionStatuses: prevStatuses,
      );
      sw.stop();

      expect(payload.assessments.length, greaterThanOrEqualTo(48));
      PerfBenchReporter.reportValue(
        'sync.moodle_rpc_count',
        domain: 'sync',
        value: adapter.requestCount,
        unit: 'rpcs',
      );
      PerfBenchReporter.reportValue(
        'sync.moodle_mock_latency',
        domain: 'sync',
        value: sw.elapsedMicroseconds / 1000.0,
        unit: 'ms',
      );
    });

    test('Gmail incremental sync HTTP GET count with already-seen overlap IDs', () async {
      final seenIds = List<String>.generate(25, (i) => 'msg_$i');
      final allIds = [...seenIds, 'msg_new_1', 'msg_new_2'];
      final encodedBody = base64Url.encode(
        utf8.encode('CSE210 Quiz 4 is on 2026-10-22 at 10:30 in Hall 101.'),
      );

      final adapter = _CountingAdapter((opts) async {
        if (opts.path == '/messages') {
          return _jsonResponse({
            'messages': [for (final id in allIds) {'id': id}],
          });
        }
        final id = opts.path.split('/').last;
        return _jsonResponse({
          'id': id,
          'threadId': 't_$id',
          'payload': {
            'mimeType': 'text/plain',
            'headers': [
              {'name': 'Subject', 'value': 'CSE210 Quiz 4'},
              {'name': 'From', 'value': 'prof@uni.edu'},
              {'name': 'Date', 'value': 'Thu, 15 Oct 2026 09:00:00 +0000'},
            ],
            'body': {'data': encodedBody},
          },
        });
      });

      final dio = Dio(
        BaseOptions(baseUrl: 'https://gmail.googleapis.com/gmail/v1/users/me'),
      )..httpClientAdapter = adapter;
      final client = GmailClient(dio: dio);

      final res = await client.syncAcademic(
        accessToken: 'tok',
        schedule: schedule,
        nowUtc: nowUtc,
        lastCheckedEpoch: (nowUtc.millisecondsSinceEpoch ~/ 1000) - 600,
        previousSeenIds: seenIds,
      );

      expect(res.payload.assessments, isNotEmpty);
      PerfBenchReporter.reportValue(
        'sync.gmail_incremental_http_calls',
        domain: 'sync',
        value: adapter.requestCount,
        unit: 'calls',
      );
    });

    test('ICS repeat sync conditional 304 vs full download & parse', () async {
      final icsBody = PerfFixtureFactory.buildStressIcsFeed(courses, eventCount: 150);
      var serveNotModified = false;
      var fullBodiesServed = 0;

      final adapter = _CountingAdapter((opts) async {
        final inm = opts.headers['If-None-Match'] ?? opts.headers['if-none-match'];
        if (serveNotModified && inm == '"v1-etag"') {
          return ResponseBody.fromString('', 304);
        }
        fullBodiesServed++;
        return ResponseBody.fromString(
          icsBody,
          200,
          headers: {
            Headers.contentTypeHeader: ['text/calendar'],
            'etag': ['"v1-etag"'],
          },
        );
      });

      final dio = Dio(BaseOptions(responseType: ResponseType.plain))
        ..httpClientAdapter = adapter;
      final client = IcsFeedClient(dio: dio);

      final sub = const IcsFeedSubscription(
        id: 'ics_1',
        url: 'https://uni.edu/cal.ics',
        label: 'Uni Calendar',
      );

      // Sync #1 (cold)
      final first = await client.syncSubscriptions(
        subscriptions: [sub],
        schedule: schedule,
      );
      expect(first.payload.assessments, isNotEmpty);

      // Sync #2 (unmodified feed on server)
      serveNotModified = true;
      final sw = Stopwatch()..start();
      await client.syncSubscriptions(
        subscriptions: first.updatedSubscriptions,
        schedule: schedule,
      );
      sw.stop();

      PerfBenchReporter.reportValue(
        'sync.ics_repeat_full_bodies_served',
        domain: 'sync',
        value: fullBodiesServed,
        unit: 'downloads',
      );
      PerfBenchReporter.reportValue(
        'sync.ics_repeat_latency',
        domain: 'sync',
        value: sw.elapsedMicroseconds / 1000.0,
        unit: 'ms',
      );
    });
  });
}
