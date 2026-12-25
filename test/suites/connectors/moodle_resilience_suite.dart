import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/connectors/connector.dart';
import 'package:quizradar/connectors/moodle/moodle_client.dart';
import 'package:quizradar/core/models/models.dart';

class _FnAdapter implements HttpClientAdapter {
  _FnAdapter(this.handler);
  final ({String body, int status, String contentType}) Function(RequestOptions o) handler;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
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

void main() {
  group('MoodleClient resilience & security (UC-05.1, UC-05.5, UC-05.6)', () {
    test('rejects HTML captive portal response cleanly without crashing', () async {
      final dio = Dio()
        ..httpClientAdapter = _FnAdapter((_) => (
          body: '<!DOCTYPE html><html><body>Campus Wi-Fi Login</body></html>',
          status: 200,
          contentType: 'text/html',
        ));
      final client = MoodleClient(dio: dio);

      expect(
        () => client.fetchSiteInfo(
          baseUrl: 'https://lms.msa.edu.eg',
          token: 'secret_tok_999',
        ),
        throwsA(
          isA<MoodleException>().having(
            (e) => e.kind,
            'kind',
            ConnectorErrorKind.htmlOrCaptivePortal,
          ),
        ),
      );
    });

    test('sends wstoken strictly in POST form body and never in URL query', () async {
      final adapter = _FnAdapter((_) => (
        body: jsonEncode({
          'sitename': 'University LMS',
          'userid': 7,
          'fullname': 'Ada',
          'username': 'ada',
          'siteurl': 'https://lms.uni.edu',
        }),
        status: 200,
        contentType: Headers.jsonContentType,
      ));
      final client = MoodleClient(dio: Dio()..httpClientAdapter = adapter);

      final info = await client.fetchSiteInfo(
        baseUrl: 'https://lms.uni.edu',
        token: 'super_secret_token_abc',
      );
      expect(info.userId, 7);
      expect(adapter.requests.single.method, 'POST');
      expect(adapter.requests.single.uri.toString(), isNot(contains('super_secret_token_abc')));
      expect(adapter.requests.single.queryParameters, isEmpty);
    });

    test('aborts immediately on invalidtoken without hammering subsequent endpoints', () async {
      final adapter = _FnAdapter((_) => (
        body: jsonEncode({
          'exception': 'moodle_exception',
          'errorcode': 'invalidtoken',
          'message': 'Invalid token - token not found',
        }),
        status: 200,
        contentType: Headers.jsonContentType,
      ));
      final client = MoodleClient(dio: Dio()..httpClientAdapter = adapter);

      final payload = await client.syncAll(
        baseUrl: 'https://lms.uni.edu',
        token: 'expired_tok',
        existingSchedule: const ScheduleData(),
        nowUtc: DateTime.utc(2026, 11, 1),
        cachedUserId: 7,
      );

      expect(payload.isAuthExpired, isTrue);
      expect(payload.errorKind, ConnectorErrorKind.invalidToken);
      expect(adapter.requests.length, 1); // Aborted immediately!
    });

    test('partial module tolerance: disabled quiz API still syncs assignments, undated duedate=0, and respects nameOverridden', () async {
      final adapter = _FnAdapter((opts) {
        final fn = (opts.data as Map<String, dynamic>)['wsfunction'] as String;
        switch (fn) {
          case 'core_enrol_get_users_courses':
            return (
              body: jsonEncode([
                {'id': 10, 'shortname': 'CS312', 'fullname': 'Moodle Raw Name'},
              ]),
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
                      {'id': 1, 'cmid': 11, 'name': 'Open Project', 'duedate': 0},
                    ],
                  },
                ],
              }),
              status: 200,
              contentType: Headers.jsonContentType,
            );
          case 'mod_assign_get_submission_status':
            return (
              body: jsonEncode({'lastattempt': {'submission': {'status': 'submitted'}}}),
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
            return (body: jsonEncode([]), status: 200, contentType: Headers.jsonContentType);
          default:
            return (body: '{}', status: 200, contentType: Headers.jsonContentType);
        }
      });

      final client = MoodleClient(dio: Dio()..httpClientAdapter = adapter);
      final payload = await client.syncAll(
        baseUrl: 'https://lms.uni.edu',
        token: 'good_tok',
        existingSchedule: const ScheduleData(
          courses: [
            Course(
              id: 'CS312',
              name: 'My Custom Database Name',
              moodleId: 10,
              nameOverridden: true,
            ),
          ],
        ),
        nowUtc: DateTime.utc(2026, 11, 1),
        cachedUserId: 7,
      );

      expect(payload.isAuthExpired, isFalse);
      expect(payload.errors, isEmpty);
      expect(payload.notes, isNotEmpty); // Quiz disabled note recorded
      expect(payload.courses.single.name, 'My Custom Database Name');
      expect(payload.assessments.single.dateIso, isNull); // duedate == 0 -> null!
      expect(payload.assessments.single.effectiveLifecycleState, AssessmentLifecycleState.undated);
    });
  });
}
