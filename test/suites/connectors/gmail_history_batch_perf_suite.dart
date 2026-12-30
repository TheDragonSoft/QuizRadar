import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/connectors/connector.dart';
import 'package:quizradar/connectors/gmail/gmail_batch_transport.dart';
import 'package:quizradar/connectors/gmail/gmail_client.dart';
import 'package:quizradar/core/db/in_memory_store.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/core/util/async_mutex.dart';
import 'package:quizradar/platform/notifications.dart';
import 'package:quizradar/platform/secure_store.dart';
import 'package:quizradar/state/auth_notifier.dart';
import 'package:quizradar/state/providers.dart';
import 'package:quizradar/state/sync_source_runners.dart';

class _RecordingAdapter implements HttpClientAdapter {
  _RecordingAdapter(this.handler);

  final ({String body, int status, String contentType}) Function(
    RequestOptions options,
    String requestBody,
  )
  handler;

  final List<RequestOptions> requests = [];
  final List<String> requestBodies = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final chunks = <int>[];
    if (requestStream != null) {
      await for (final c in requestStream) {
        chunks.addAll(c);
      }
    }
    final bodyStr = chunks.isEmpty ? '' : utf8.decode(chunks);
    requests.add(options);
    requestBodies.add(bodyStr);
    final res = handler(options, bodyStr);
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

class _TestSecrets extends SecureSecretStore {
  final Map<String, String> _m = {};
  @override Future<String?> readMoodleToken() async => _m['moodle'];
  @override Future<void> writeMoodleToken(String t) async => _m['moodle'] = t;
  @override Future<void> clearMoodleToken() async => _m.remove('moodle');
  @override Future<String?> readGmailAccessToken() async => _m['gmail'];
  @override Future<void> writeGmailAccessToken(String t) async => _m['gmail'] = t;
  @override Future<String?> readGmailRefreshToken() async => _m['gmail_ref'];
  @override Future<void> writeGmailRefreshToken(String t) async => _m['gmail_ref'] = t;
  @override Future<int?> readGmailExpiresAtEpoch() async => null;
  @override Future<void> writeGmailExpiresAtEpoch(int e) async {}
  @override Future<void> clearGmailTokens() async {
    _m.remove('gmail');
    _m.remove('gmail_ref');
  }
  @override Future<String?> readGeminiApiKey() async => _m['gemini'];
  @override Future<void> writeGeminiApiKey(String k) async => _m['gemini'] = k;
  @override Future<void> clearGeminiApiKey() async => _m.remove('gemini');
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

String _b64(String s) => base64Url.encode(utf8.encode(s));

Map<String, dynamic> _msgJson(
  String id, {
  String historyId = '2001',
  String subject = 'CS312 Quiz 2 Date',
  String body = 'CS312 Quiz 2 will be on November 18, 2026 at 10:00 in Room B204.',
}) => {
  'id': id,
  'threadId': 'thr_$id',
  'historyId': historyId,
  'labelIds': ['INBOX'],
  'snippet': body,
  'payload': {
    'mimeType': 'text/plain',
    'headers': [
      {'name': 'From', 'value': 'Dr. Salma <dr.salma@msa.edu.eg>'},
      {'name': 'Subject', 'value': subject},
      {'name': 'Date', 'value': 'Tue, 10 Nov 2026 09:00:00 +0000'},
    ],
    'body': {'data': _b64(body)},
  },
};

String _multipartBatchResponse(
  String boundary,
  List<({int index, int status, String statusText, String jsonBody})> parts,
) {
  final sb = StringBuffer();
  for (final p in parts) {
    sb.write('--$boundary\r\n');
    sb.write('Content-Type: application/http\r\n');
    sb.write('Content-ID: <response-item-${p.index}>\r\n');
    sb.write('\r\n');
    sb.write('HTTP/1.1 ${p.status} ${p.statusText}\r\n');
    sb.write('Content-Type: application/json; charset=UTF-8\r\n');
    sb.write('\r\n');
    sb.write('${p.jsonBody}\r\n');
  }
  sb.write('--$boundary--\r\n');
  return sb.toString();
}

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

  Dio makeDio(_RecordingAdapter adapter) => Dio(
    BaseOptions(baseUrl: 'https://gmail.googleapis.com/gmail/v1/users/me'),
  )..httpClientAdapter = adapter;

  group('Gmail History API, Batch Transport & Pre-Fetch Dedupe (UC-06.3)', () {
    test('history.list 0-change steady-state sync completes in 1 HTTP call', () async {
      final adapter = _RecordingAdapter((opts, _) {
        if (opts.path == '/history') {
          return (
            body: jsonEncode({'historyId': '5009'}),
            status: 200,
            contentType: Headers.jsonContentType,
          );
        }
        return (body: '{}', status: 404, contentType: Headers.jsonContentType);
      });
      final client = GmailClient(dio: makeDio(adapter));

      final res = await client.syncAcademic(
        accessToken: 'tok',
        schedule: schedule,
        nowUtc: DateTime.utc(2026, 11, 10, 12),
        lastCheckedEpoch: 1700000000,
        lastHistoryId: '5000',
        previousSeenIds: const ['m1', 'm2'],
        isBaseline: false,
      );

      expect(adapter.requests, hasLength(1));
      expect(adapter.requests.single.path, '/history');
      expect(adapter.requests.single.queryParameters['startHistoryId'], '5000');
      expect(adapter.requests.single.queryParameters['historyTypes'], 'messageAdded');
      expect(adapter.requests.single.queryParameters['fields'], contains('messagesAdded'));
      expect(res.historyId, '5009');
      expect(res.advanceCursor, isTrue);
      expect(res.payload.errors, isEmpty);
      expect(res.payload.assessments, isEmpty);
    });

    test('history.list paginates incremental messages and falls back to /messages on 404', () async {
      // 1) Incremental with nextPageToken
      final incAdapter = _RecordingAdapter((opts, _) {
        if (opts.path == '/history') {
          if (opts.queryParameters['pageToken'] == null) {
            return (
              body: jsonEncode({
                'history': [
                  {
                    'messagesAdded': [
                      {'message': {'id': 'h1', 'threadId': 'thr_h1'}},
                    ],
                  },
                ],
                'nextPageToken': 'pg2',
                'historyId': '6001',
              }),
              status: 200,
              contentType: Headers.jsonContentType,
            );
          }
          return (
            body: jsonEncode({
              'history': [
                {
                  'messagesAdded': [
                    {'message': {'id': 'h2', 'threadId': 'thr_h2'}},
                  ],
                },
              ],
              'historyId': '6005',
            }),
            status: 200,
            contentType: Headers.jsonContentType,
          );
        }
        if (opts.path == GmailBatchTransport.batchEndpoint) {
          const b = 'batch_resp_1';
          return (
            body: _multipartBatchResponse(b, [
              (index: 0, status: 200, statusText: 'OK', jsonBody: jsonEncode(_msgJson('h1', historyId: '6002', subject: 'CS312 Quiz 1', body: 'CS312 Quiz 1 on November 15, 2026.'))),
              (index: 1, status: 200, statusText: 'OK', jsonBody: jsonEncode(_msgJson('h2', historyId: '6005', subject: 'CS312 Quiz 2', body: 'CS312 Quiz 2 on November 20, 2026.'))),
            ]),
            status: 200,
            contentType: 'multipart/mixed; boundary=$b',
          );
        }
        return (body: '{}', status: 404, contentType: Headers.jsonContentType);
      });

      final incRes = await GmailClient(dio: makeDio(incAdapter)).syncAcademic(
        accessToken: 'tok',
        schedule: schedule,
        nowUtc: DateTime.utc(2026, 11, 10, 12),
        lastCheckedEpoch: 1700000000,
        lastHistoryId: '6000',
        isBaseline: false,
      );
      expect(incRes.historyId, '6005');
      expect(incRes.seenIds, containsAll(['h1', 'h2']));
      expect(incRes.newChangeEvents.map((e) => e.id), ['chg:gmail:h1', 'chg:gmail:h2']);
      expect(incAdapter.requests.where((r) => r.path == '/history'), hasLength(2));
      expect(incAdapter.requests.where((r) => r.path == GmailBatchTransport.batchEndpoint), hasLength(1));

      // 2) Expired historyId -> 404 fallback to /messages
      final fallbackAdapter = _RecordingAdapter((opts, _) {
        if (opts.path == '/history') {
          return (
            body: '{"error":{"code":404,"message":"Requested entity was not found."}}',
            status: 404,
            contentType: Headers.jsonContentType,
          );
        }
        if (opts.path == '/messages') {
          return (
            body: jsonEncode({'messages': [{'id': 'fb1'}]}),
            status: 200,
            contentType: Headers.jsonContentType,
          );
        }
        if (opts.path == '/messages/fb1') {
          return (
            body: jsonEncode(_msgJson('fb1', historyId: '9001')),
            status: 200,
            contentType: Headers.jsonContentType,
          );
        }
        return (body: '{}', status: 404, contentType: Headers.jsonContentType);
      });

      final fbRes = await GmailClient(dio: makeDio(fallbackAdapter)).syncAcademic(
        accessToken: 'tok',
        schedule: schedule,
        nowUtc: DateTime.utc(2026, 11, 10, 12),
        lastCheckedEpoch: 1700000000,
        lastHistoryId: '100',
        isBaseline: false,
      );
      expect(fbRes.payload.errors, isEmpty);
      expect(fbRes.historyId, '9001');
      expect(fbRes.seenIds, ['fb1']);
      expect(fallbackAdapter.requests.map((r) => r.path), ['/history', '/messages', '/messages/fb1']);
    });

    test('pre-fetch seenIds dedupe skips already-processed message IDs BEFORE HTTP fetch', () async {
      final fetchedPaths = <String>[];
      final adapter = _RecordingAdapter((opts, _) {
        fetchedPaths.add(opts.path);
        if (opts.path == '/messages') {
          return (
            body: jsonEncode({
              'messages': [
                for (var i = 1; i <= 50; i++) {'id': 'seen_$i'},
              ],
            }),
            status: 200,
            contentType: Headers.jsonContentType,
          );
        }
        if (opts.path == '/profile') {
          return (
            body: jsonEncode({'historyId': '7777'}),
            status: 200,
            contentType: Headers.jsonContentType,
          );
        }
        return (body: '{}', status: 404, contentType: Headers.jsonContentType);
      });

      final res = await GmailClient(dio: makeDio(adapter)).syncAcademic(
        accessToken: 'tok',
        schedule: schedule,
        nowUtc: DateTime.utc(2026, 11, 10, 12),
        lastCheckedEpoch: 1700000000,
        previousSeenIds: [for (var i = 1; i <= 50; i++) 'seen_$i'],
      );

      expect(fetchedPaths.where((p) => p.startsWith('/messages/')), isEmpty);
      expect(fetchedPaths.where((p) => p == GmailBatchTransport.batchEndpoint), isEmpty);
      expect(res.payload.errors, isEmpty);
      expect(res.historyId, '7777');
    });

    test('multipart batch fetches 50 messages in 1 HTTP call and handles 401/429/fallback', () async {
      // 1) 50 messages in 1 batch POST
      final batchAdapter = _RecordingAdapter((opts, reqBody) {
        if (opts.path == '/messages') {
          return (
            body: jsonEncode({
              'messages': [for (var i = 0; i < 50; i++) {'id': 'm$i'}],
            }),
            status: 200,
            contentType: Headers.jsonContentType,
          );
        }
        if (opts.path == GmailBatchTransport.batchEndpoint) {
          expect(opts.method, 'POST');
          expect(opts.headers['Content-Type'].toString(), startsWith('multipart/mixed; boundary='));
          expect(reqBody, contains('fields='));
          const b = 'batch_50';
          return (
            body: _multipartBatchResponse(b, [
              for (var i = 0; i < 50; i++)
                (
                  index: i,
                  status: 200,
                  statusText: 'OK',
                  jsonBody: jsonEncode(_msgJson(
                    'm$i',
                    historyId: '${8000 + i}',
                    subject: 'CS312 Quiz $i',
                    body: 'CS312 Quiz $i on November ${(i % 20) + 1}, 2026.',
                  )),
                ),
            ]),
            status: 200,
            contentType: 'multipart/mixed; boundary=$b',
          );
        }
        return (body: '{}', status: 404, contentType: Headers.jsonContentType);
      });

      final batchRes = await GmailClient(dio: makeDio(batchAdapter)).syncAcademic(
        accessToken: 'tok',
        schedule: schedule,
        nowUtc: DateTime.utc(2026, 11, 10, 12),
        isBaseline: false,
      );
      expect(batchAdapter.requests.where((r) => r.path == GmailBatchTransport.batchEndpoint), hasLength(1));
      expect(batchRes.seenIds, hasLength(50));
      expect(batchRes.historyId, '8049');
      expect(batchRes.newChangeEvents, hasLength(50));

      // 2) Per-part 401 -> AuthExpired
      final authAdapter = _RecordingAdapter((opts, _) {
        if (opts.path == '/messages') {
          return (
            body: jsonEncode({'messages': [{'id': 'a1'}, {'id': 'a2'}]}),
            status: 200,
            contentType: Headers.jsonContentType,
          );
        }
        const b = 'batch_401';
        return (
          body: _multipartBatchResponse(b, [
            (index: 0, status: 401, statusText: 'Unauthorized', jsonBody: '{"error":{"code":401}}'),
            (index: 1, status: 200, statusText: 'OK', jsonBody: jsonEncode(_msgJson('a2'))),
          ]),
          status: 200,
          contentType: 'multipart/mixed; boundary=$b',
        );
      });
      final authRes = await GmailClient(dio: makeDio(authAdapter)).syncAcademic(
        accessToken: 'expired',
        schedule: schedule,
        nowUtc: DateTime.utc(2026, 11, 10, 12),
        lastCheckedEpoch: 1700000000,
        lastHistoryId: '500',
      );
      expect(authRes.isAuthExpired, isTrue);
      expect(authRes.advanceCursor, isFalse);

      // 3) Per-part 429 -> partial results preserved, cursor not advanced
      final rateAdapter = _RecordingAdapter((opts, _) {
        if (opts.path == '/messages') {
          return (
            body: jsonEncode({'messages': [{'id': 'r1'}, {'id': 'r2'}]}),
            status: 200,
            contentType: Headers.jsonContentType,
          );
        }
        const b = 'batch_429';
        return (
          body: _multipartBatchResponse(b, [
            (index: 0, status: 200, statusText: 'OK', jsonBody: jsonEncode(_msgJson('r1'))),
            (index: 1, status: 429, statusText: 'Too Many Requests', jsonBody: '{"error":{"code":429}}'),
          ]),
          status: 200,
          contentType: 'multipart/mixed; boundary=$b',
        );
      });
      final rateRes = await GmailClient(dio: makeDio(rateAdapter)).syncAcademic(
        accessToken: 'tok',
        schedule: schedule,
        nowUtc: DateTime.utc(2026, 11, 10, 12),
        lastCheckedEpoch: 1700000000,
      );
      expect(rateRes.errorKind, ConnectorErrorKind.rateLimited);
      expect(rateRes.advanceCursor, isFalse);
      expect(rateRes.payload.assessments, hasLength(1));
      expect(rateRes.payload.assessments.single.sourceUrl, 'https://mail.google.com/mail/u/0/#inbox/thr_r1');

      // 4) Batch endpoint unsupported -> seamless fallback to bounded GETs with fields mask
      final fbAdapter = _RecordingAdapter((opts, _) {
        if (opts.path == '/messages') {
          return (
            body: jsonEncode({'messages': [{'id': 'u1'}, {'id': 'u2'}]}),
            status: 200,
            contentType: Headers.jsonContentType,
          );
        }
        if (opts.path == GmailBatchTransport.batchEndpoint) {
          return (body: 'Not Found', status: 404, contentType: 'text/plain');
        }
        final id = opts.path.split('/').last;
        return (
          body: jsonEncode(_msgJson(id)),
          status: 200,
          contentType: Headers.jsonContentType,
        );
      });
      final fbRes = await GmailClient(dio: makeDio(fbAdapter)).syncAcademic(
        accessToken: 'tok',
        schedule: schedule,
        nowUtc: DateTime.utc(2026, 11, 10, 12),
      );
      expect(fbRes.payload.errors, isEmpty);
      expect(fbRes.seenIds, ['u1', 'u2']);
      final getReqs = fbAdapter.requests.where((r) => r.path.startsWith('/messages/')).toList();
      expect(getReqs, hasLength(2));
      for (final req in getReqs) {
        expect(req.queryParameters['fields'], GmailBatchTransport.messageFieldsMask);
      }
    });

    test('paginates /messages up to maxPages = 3 with fields projection', () async {
      var listCalls = 0;
      final adapter = _RecordingAdapter((opts, _) {
        if (opts.path == '/messages') {
          listCalls++;
          return (
            body: jsonEncode({
              'messages': [{'id': 'p${listCalls}_1'}],
              'nextPageToken': 'token_${listCalls + 1}',
            }),
            status: 200,
            contentType: Headers.jsonContentType,
          );
        }
        if (opts.path == GmailBatchTransport.batchEndpoint) {
          const b = 'batch_pg';
          return (
            body: _multipartBatchResponse(b, [
              (index: 0, status: 200, statusText: 'OK', jsonBody: jsonEncode(_msgJson('p1_1', historyId: '9101'))),
              (index: 1, status: 200, statusText: 'OK', jsonBody: jsonEncode(_msgJson('p2_1', historyId: '9102'))),
              (index: 2, status: 200, statusText: 'OK', jsonBody: jsonEncode(_msgJson('p3_1', historyId: '9103'))),
            ]),
            status: 200,
            contentType: 'multipart/mixed; boundary=$b',
          );
        }
        return (body: '{}', status: 404, contentType: Headers.jsonContentType);
      });

      final res = await GmailClient(dio: makeDio(adapter)).syncAcademic(
        accessToken: 'tok',
        schedule: schedule,
        nowUtc: DateTime.utc(2026, 11, 10, 12),
        isBaseline: true,
      );

      expect(listCalls, 3);
      expect(res.seenIds, ['p1_1', 'p2_1', 'p3_1']);
      final listReq = adapter.requests.first;
      expect(listReq.queryParameters['fields'], contains('nextPageToken'));
    });

    test('SyncSourceRunners persists gmail_history_id and AuthNotifier.disconnectGoogle clears it', () async {
      final db = InMemoryStore();
      final secrets = _TestSecrets();
      await secrets.writeGmailAccessToken('tok_live');
      await db.setConfig('gmail_email', 'student@msa.edu.eg');

      final adapter = _RecordingAdapter((opts, _) {
        if (opts.path == '/messages') {
          return (
            body: jsonEncode({'messages': [{'id': 'm1'}]}),
            status: 200,
            contentType: Headers.jsonContentType,
          );
        }
        if (opts.path == '/messages/m1') {
          return (
            body: jsonEncode(_msgJson('m1', historyId: '424242')),
            status: 200,
            contentType: Headers.jsonContentType,
          );
        }
        return (body: '{}', status: 404, contentType: Headers.jsonContentType);
      });

      final runners = SyncSourceRunners(
        db: db,
        secrets: secrets,
        mutex: AsyncMutex(),
        gmail: GmailClient(dio: makeDio(adapter)),
      );
      final errors = <String>[];
      final changes = <ChangeEvent>[];
      await runners.syncGmail(
        activeSemId: 'sem_default',
        auth: const AuthState(gmailConnected: true, gmailEmail: 'student@msa.edu.eg'),
        getAccessToken: () async => 'tok_live',
        isStillConnected: () => true,
        nowUtc: DateTime.utc(2026, 11, 10, 12),
        epochAtStart: 0,
        manual: true,
        errors: errors,
        newChanges: changes,
      );
      expect(errors, isEmpty);
      expect(await db.getConfig('gmail_history_id'), '424242');

      final container = ProviderContainer(
        overrides: [
          localStoreProvider.overrideWithValue(db),
          secureStoreProvider.overrideWithValue(secrets),
          notificationServiceProvider.overrideWithValue(_NoopNotifications()),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authNotifierProvider.future);
      await container.read(authNotifierProvider.notifier).disconnectGoogle();

      expect(await db.getConfig('gmail_history_id'), isNull);
      expect(await db.getConfig('gmail_last_epoch'), isNull);
      expect(await db.getConfig('gmail_seen_ids'), isNull);
    });

    test('history truncation falls back to /messages and top-level batch 429 aborts without GET burst', () async {
      // 1) Truncated history pagination (> maxHistoryPages) falls back cleanly
      var histPages = 0;
      final truncAdapter = _RecordingAdapter((opts, _) {
        if (opts.path == '/history') {
          histPages++;
          return (
            body: jsonEncode({
              'history': [
                {'messagesAdded': [{'message': {'id': 'h_$histPages'}}]},
              ],
              'nextPageToken': 'more_$histPages',
              'historyId': '9999',
            }),
            status: 200,
            contentType: Headers.jsonContentType,
          );
        }
        if (opts.path == '/messages') {
          return (
            body: jsonEncode({'messages': [{'id': 'fb_trunc'}]}),
            status: 200,
            contentType: Headers.jsonContentType,
          );
        }
        return (
          body: jsonEncode(_msgJson('fb_trunc', historyId: '9999')),
          status: 200,
          contentType: Headers.jsonContentType,
        );
      });
      final truncRes = await GmailClient(dio: makeDio(truncAdapter)).syncAcademic(
        accessToken: 'tok',
        schedule: schedule,
        nowUtc: DateTime.utc(2026, 11, 10, 12),
        lastCheckedEpoch: 1700000000,
        lastHistoryId: '5000',
        isBaseline: false,
      );
      expect(histPages, 5);
      expect(truncRes.seenIds, ['fb_trunc']);
      expect(truncAdapter.requests.any((r) => r.path == '/messages'), isTrue);

      // 2) Top-level HTTP 429 on chunk 0 aborts immediately without GET fallback burst
      final top429Adapter = _RecordingAdapter((opts, _) {
        if (opts.path == '/messages') {
          return (
            body: jsonEncode({'messages': [{'id': 'b1'}, {'id': 'b2'}]}),
            status: 200,
            contentType: Headers.jsonContentType,
          );
        }
        if (opts.path == GmailBatchTransport.batchEndpoint) {
          return (
            body: '{"error":{"code":429,"message":"Rate Limit Exceeded"}}',
            status: 429,
            contentType: Headers.jsonContentType,
          );
        }
        return (body: '{}', status: 500, contentType: Headers.jsonContentType);
      });
      final top429Res = await GmailClient(dio: makeDio(top429Adapter)).syncAcademic(
        accessToken: 'tok',
        schedule: schedule,
        nowUtc: DateTime.utc(2026, 11, 10, 12),
        lastCheckedEpoch: 1700000000,
      );
      expect(top429Res.errorKind, ConnectorErrorKind.rateLimited);
      expect(top429Res.advanceCursor, isFalse);
      expect(top429Adapter.requests.where((r) => r.path.startsWith('/messages/')), isEmpty);
    });
  });
}
