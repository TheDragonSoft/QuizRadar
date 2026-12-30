import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/connectors/connector.dart';
import 'package:quizradar/connectors/gmail/gmail_client.dart';
import 'package:quizradar/connectors/gmail/gmail_message_filter.dart';
import 'package:quizradar/connectors/ics/ics_client.dart';
import 'package:quizradar/core/models/models.dart';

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

String _b64(String s) => base64Url.encode(utf8.encode(s));

void main() {
  const schedule = ScheduleData(
    courses: [
      Course(
        id: 'CS312',
        name: 'Database Systems',
        instructorEmail: 'dr.salma@msa.edu.eg',
      ),
    ],
  );

  group('GmailClient & GmailMessageFilter (UC-06.3)', () {
    test('strips English and Arabic quoted reply chains cleanly', () {
      const enBody =
          'CS312 Quiz 2 is moved to Nov 18 in room B204.\n\nOn Mon, Nov 2, 2026 at 10:00 AM Dr. Salma wrote:\n> CS312 Quiz 1 on Oct 12 in A101.';
      expect(GmailMessageFilter.stripQuotedReply(enBody), isNot(contains('Oct 12')));

      const arBody =
          'تم تأجيل كويز CS312 ليوم الخميس.\n-----الرسالة الأصلية-----\nامتحان قديم يوم الاثنين.';
      expect(GmailMessageFilter.stripQuotedReply(arBody), isNot(contains('امتحان قديم')));
    });

    test('maps HTTP 401 to AuthExpired without advancing cursor', () async {
      final dio = Dio()
        ..httpClientAdapter = _StubAdapter((_) => (
          body: '{"error":{"code":401,"message":"Invalid Credentials"}}',
          status: 401,
          contentType: Headers.jsonContentType,
        ));
      final client = GmailClient(dio: dio);
      final res = await client.syncAcademic(
        accessToken: 'expired',
        schedule: schedule,
        nowUtc: DateTime.utc(2026, 11, 10),
        lastCheckedEpoch: 1700000000,
      );
      expect(res.isAuthExpired, isTrue);
      expect(res.advanceCursor, isFalse);
      expect(res.checkedEpoch, 1700000000);
    });

    test('handles HTTP 429 rate limit with partial results and preserves cursor', () async {
      final dio = Dio(BaseOptions(baseUrl: 'https://gmail.googleapis.com/gmail/v1/users/me'))
        ..httpClientAdapter = _StubAdapter((opts) {
          if (opts.path == '/messages') {
            return (
              body: jsonEncode({
                'messages': [
                  {'id': 'm1'},
                  {'id': 'm2'},
                ],
              }),
              status: 200,
              contentType: Headers.jsonContentType,
            );
          }
          if (opts.path == '/messages/m1') {
            return (
              body: jsonEncode({
                'id': 'm1',
                'threadId': 'thr_99',
                'labelIds': ['INBOX'],
                'payload': {
                  'headers': [
                    {'name': 'From', 'value': 'Dr. Salma <dr.salma@msa.edu.eg>'},
                    {'name': 'Subject', 'value': 'CS312 Quiz 2 Date'},
                    {'name': 'Date', 'value': 'Tue, 10 Nov 2026 09:00:00 +0000'},
                  ],
                  'mimeType': 'text/plain',
                  'body': {'data': _b64('CS312 Quiz 2 will be on November 18, 2026 at 10:00 in Room B204.')},
                },
              }),
              status: 200,
              contentType: Headers.jsonContentType,
            );
          }
          if (opts.path == '/messages/m2') {
            return (
              body: '{"error":{"code":429,"message":"Rate Limit Exceeded"}}',
              status: 429,
              contentType: Headers.jsonContentType,
            );
          }
          return (
            body: '{"error":{"code":404,"message":"Not Found"}}',
            status: 404,
            contentType: Headers.jsonContentType,
          );
        });

      final client = GmailClient(dio: dio);
      final res = await client.syncAcademic(
        accessToken: 'ok_tok',
        schedule: schedule,
        nowUtc: DateTime.utc(2026, 11, 10, 12),
        lastCheckedEpoch: 1700000000,
      );
      expect(res.errorKind, ConnectorErrorKind.rateLimited);
      expect(res.advanceCursor, isFalse);
      expect(res.checkedEpoch, 1700000000);
      expect(res.payload.assessments, hasLength(1));
      expect(res.payload.assessments.single.sourceUrl, 'https://mail.google.com/mail/u/0/#inbox/thr_99');
    });
  });

  group('IcsFeedClient (UC-06.4–06.5)', () {
    test('normalizes webcal:// to https://, rejects http://, and strips query tokens for display', () {
      expect(
        IcsFeedClient.normalizeFeedUrl('webcal://lms.msa.edu.eg/cal.php?authtoken=secret123'),
        'https://lms.msa.edu.eg/cal.php?authtoken=secret123',
      );
      expect(
        () => IcsFeedClient.normalizeFeedUrl('http://lms.msa.edu.eg/cal.ics'),
        throwsArgumentError,
      );
      const sub = IcsFeedSubscription(
        id: 'f1',
        label: 'Moodle Calendar',
        url: 'https://lms.msa.edu.eg/cal.php?authtoken=secret123&userid=5',
      );
      expect(sub.safeDisplayUrl, 'https://lms.msa.edu.eg/cal.php');
      expect(sub.safeDisplayUrl, isNot(contains('secret123')));
    });

    test('rejects HTML page cleanly and marks subscription error', () async {
      final dio = Dio()
        ..httpClientAdapter = _StubAdapter((_) => (
          body: '<html><body>Not a calendar</body></html>',
          status: 200,
          contentType: 'text/html',
        ));
      final client = IcsFeedClient(dio: dio);
      final res = await client.syncSubscriptions(
        subscriptions: const [
          IcsFeedSubscription(
            id: 'f1',
            label: 'Bad Feed',
            url: 'https://example.edu/export.ics?token=abc',
          ),
        ],
        schedule: schedule,
      );
      expect(res.payload.assessments, isEmpty);
      expect(res.payload.errors, hasLength(1));
      expect(res.payload.errors.single, isNot(contains('token=abc')));
      expect(res.updatedSubscriptions.single.lastError, contains('valid calendar'));
    });

    test('redacts generic token= and secret= in SyncRun and maps DioException cleanly', () async {
      expect(
        SyncRun.sanitizeErrorMessage('GET https://cal.edu/feed.ics?token=topsecret99&secret=abc123 failed'),
        isNot(contains('topsecret99')),
      );
      expect(
        SyncRun.sanitizeErrorMessage('GET https://cal.edu/feed.ics?token=topsecret99&secret=abc123 failed'),
        isNot(contains('abc123')),
      );

      final dio = Dio()
        ..httpClientAdapter = _StubAdapter((_) => (
          body: 'Not Found',
          status: 404,
          contentType: 'text/plain',
        ));
      final client = IcsFeedClient(dio: dio);
      final res = await client.syncSubscriptions(
        subscriptions: const [
          IcsFeedSubscription(
            id: 'f2',
            label: 'Private Feed',
            url: 'https://example.edu/cal.ics?token=secret_xyz',
          ),
        ],
        schedule: schedule,
      );
      expect(res.payload.errors.single, 'Private Feed: Calendar feed not found. Check the link.');
      expect(res.payload.errors.single, isNot(contains('secret_xyz')));
    });
  });
}
