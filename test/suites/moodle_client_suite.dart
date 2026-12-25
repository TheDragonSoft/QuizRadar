import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/connectors/moodle/moodle_client.dart';
import 'package:quizradar/core/models/models.dart';

class _MockAdapter implements HttpClientAdapter {
  _MockAdapter(this.handler);

  final Map<String, dynamic> Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final result = handler(options);
    final status = (result['_status'] as int?) ?? 200;
    final payload = result['_raw'] ?? result;
    return ResponseBody.fromString(
      jsonEncode(payload),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test('MoodleClient login + full sync parses courses, submissions, feedback, attendance, forums', () async {
    final dio = Dio();
    dio.httpClientAdapter = _MockAdapter((opts) {
      if (opts.path.endsWith('/login/token.php')) {
        return {'token': 'mock_wstoken_123'};
      }
      final body = opts.data as Map<String, dynamic>;
      final fn = body['wsfunction'] as String;
      switch (fn) {
        case 'core_webservice_get_site_info':
          return {
            'sitename': 'MSA E-Learning',
            'userid': 42,
            'fullname': 'Student Demo',
            'username': 'demo',
            'siteurl': 'https://e-learning.msa.edu.eg',
          };
        case 'core_enrol_get_users_courses':
          return {
            '_raw': [
              {
                'id': 1743,
                'shortname': 'CSE452-F26',
                'fullname': 'CSE452 Software Engineering',
              },
            ],
          };
        case 'mod_assign_get_assignments':
          return {
            'courses': [
              {
                'id': 1743,
                'assignments': [
                  {
                    'id': 50527,
                    'cmid': 901,
                    'name': 'In-Class Assignment 3',
                    'duedate': 1798063140,
                    'cutoffdate': 1798063140,
                    'intro': '<p>Upload your <b>scanned</b> sheet.</p>',
                  },
                ],
              },
            ],
          };
        case 'mod_assign_get_submission_status':
          return {
            'lastattempt': {
              'submission': {'status': 'new'},
              'gradingstatus': 'notgraded',
            },
          };
        case 'mod_quiz_get_quizzes_by_courses':
          return {'quizzes': <dynamic>[]};
        case 'gradereport_user_get_grade_items':
          return {
            'usergrades': [
              {
                'gradeitems': [
                  {
                    'id': 1,
                    'itemtype': 'course',
                    'itemname': 'Course total',
                    'graderaw': 68,
                    'grademax': 111,
                  },
                  {
                    'id': 10,
                    'itemtype': 'mod',
                    'itemmodule': 'assign',
                    'itemname': 'Lab 6',
                    'graderaw': 5,
                    'grademax': 10,
                    'feedback': '<p>Run ISE locally and rewrite report.</p>',
                  },
                  {
                    'id': 11,
                    'itemtype': 'mod',
                    'itemmodule': 'attendance',
                    'itemname': 'Lecture Attendance',
                    'graderaw': 66.67,
                    'grademax': 100,
                    'percentageformatted': '66.67 %',
                  },
                ],
              },
            ],
          };
        case 'mod_forum_get_forums_by_courses':
          return {
            '_raw': [
              {'id': 55, 'course': 1743, 'name': 'Announcements'},
            ],
          };
        case 'mod_forum_get_forum_discussions':
          return {
            'discussions': [
              {
                'discussion': 777,
                'subject': 'Portfolio deadline postponed',
                'userfullname': 'Dr. Instructor',
                'timemodified': 1797860000,
                'numreplies': 1,
                'message': '<p>Extended until tomorrow night.</p>',
              },
            ],
          };
        default:
          return {'exception': 'unknown', 'message': 'Unexpected $fn'};
      }
    });

    final client = MoodleClient(dio: dio);
    final token = await client.loginWithPassword(
      baseUrl: 'e-learning.msa.edu.eg',
      username: 'demo',
      password: 'secret',
    );
    expect(token, 'mock_wstoken_123');

    // Existing schedule uses registration code CSE262 aliased to Moodle's CSE452.
    const existing = ScheduleData(
      courses: [
        Course(
          id: 'CSE262',
          name: 'Software Engineering',
          aliases: ['CSE452'],
        ),
      ],
    );

    final payload = await client.syncAll(
      baseUrl: 'https://e-learning.msa.edu.eg',
      token: token,
      existingSchedule: existing,
      nowUtc: DateTime.utc(2026, 12, 23),
    );

    expect(payload.errors, isEmpty);
    expect(payload.courses.single.id, 'CSE262');
    expect(payload.courses.single.moodleId, 1743);

    expect(payload.assessments.length, 1);
    expect(payload.assessments.single.submissionStatus, SubmissionStatus.notSubmitted);
    expect(payload.assessments.single.courseId, 'CSE262');

    // Distorted course total (id=1) MUST be skipped; Lab 6 + Attendance kept.
    expect(payload.grades.length, 2);
    final lab = payload.grades.firstWhere((g) => g.name == 'Lab 6');
    expect(lab.rawScore, 5);
    expect(lab.feedback, 'Run ISE locally and rewrite report.');

    final att = payload.grades.firstWhere((g) => g.isAttendance);
    expect(att.computedPercent, closeTo(66.67, 0.01));

    expect(payload.forumPosts.single.subject, 'Portfolio deadline postponed');
  });
}
