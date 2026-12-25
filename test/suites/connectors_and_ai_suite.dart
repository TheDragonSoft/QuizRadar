import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/connectors/drive_sync/drive_backup.dart';
import 'package:quizradar/connectors/gmail/gmail_client.dart';
import 'package:quizradar/connectors/ics/ics_client.dart';
import 'package:quizradar/core/ai/vision_extractor.dart';
import 'package:quizradar/core/models/models.dart';

class _CapturedRequest {
  _CapturedRequest(this.options, this.bodyText);

  final RequestOptions options;
  final String bodyText;
}

class _MockResponse {
  const _MockResponse({
    this.body = '',
    this.statusCode = 200,
    this.contentType = Headers.jsonContentType,
  });

  factory _MockResponse.json(Object? data, {int statusCode = 200}) =>
      _MockResponse(
        body: jsonEncode(data),
        statusCode: statusCode,
        contentType: Headers.jsonContentType,
      );

  final String body;
  final int statusCode;
  final String contentType;
}

class _MockAdapter implements HttpClientAdapter {
  _MockAdapter(this.handler);

  final FutureOr<_MockResponse> Function(RequestOptions options, String body)
      handler;
  final List<_CapturedRequest> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final bodyText = await _readBody(options, requestStream);
    requests.add(_CapturedRequest(options, bodyText));
    final res = await handler(options, bodyText);
    return ResponseBody.fromString(
      res.body,
      res.statusCode,
      headers: {
        Headers.contentTypeHeader: [res.contentType],
      },
    );
  }

  Future<String> _readBody(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
  ) async {
    if (requestStream != null) {
      final chunks = <int>[];
      await for (final chunk in requestStream) {
        chunks.addAll(chunk);
      }
      if (chunks.isNotEmpty) {
        return utf8.decode(chunks, allowMalformed: true);
      }
    }
    final data = options.data;
    if (data == null) return '';
    if (data is String) return data;
    if (data is Map || data is List) return jsonEncode(data);
    return data.toString();
  }

  @override
  void close({bool force = false}) {}
}

String _b64Url(String text) =>
    base64Url.encode(utf8.encode(text)).replaceAll('=', '');

Map<String, dynamic> _gmailMessage({
  required String id,
  required String from,
  required String subject,
  required String body,
  String date = 'Mon, 21 Dec 2026 09:00:00 +0000',
  List<String> labelIds = const ['INBOX'],
}) => {
  'id': id,
  'labelIds': labelIds,
  'snippet': subject,
  'payload': {
    'mimeType': 'multipart/alternative',
    'headers': [
      {'name': 'From', 'value': from},
      {'name': 'Subject', 'value': subject},
      {'name': 'Date', 'value': date},
    ],
    'parts': [
      {
        'mimeType': 'text/plain',
        'body': {'data': _b64Url(body)},
      },
    ],
  },
};

void main() {
  const testSchedule = ScheduleData(
    semester: 'Fall 2026',
    courses: [
      Course(
        id: 'CSE241',
        name: 'Digital Systems',
        instructorName: 'Dr. Ada',
        instructorEmail: 'ada@external.example',
      ),
    ],
    slots: [
      ScheduleSlot(
        id: 's1',
        courseId: 'CSE241',
        dayIndex: 1,
        startTime: '09:00',
        endTime: '10:30',
        room: 'B204',
        slotType: 'Lecture',
      ),
    ],
  );

  group('GmailClient', () {
    test('uses after: overlap window and deduplicates seenIds', () async {
      final nowUtc = DateTime.utc(2026, 12, 23, 12, 0);
      final lastEpoch = nowUtc.millisecondsSinceEpoch ~/ 1000 - 3600;
      final adapter = _MockAdapter((opts, _) {
        if (opts.path == '/messages') {
          return _MockResponse.json({
            'messages': [
              {'id': 'seen-1'},
              {'id': 'new-1'},
            ],
          });
        }
        if (opts.path == '/messages/seen-1') {
          return _MockResponse.json(
            _gmailMessage(
              id: 'seen-1',
              from: 'Prof. Smith <smith@msa.edu.eg>',
              subject: 'CSE241 Quiz 1 reminder',
              body: 'Quiz 1 is tomorrow.',
            ),
          );
        }
        if (opts.path == '/messages/new-1') {
          return _MockResponse.json(
            _gmailMessage(
              id: 'new-1',
              from: 'Prof. Smith <smith@msa.edu.eg>',
              subject: 'CSE241 Lab 4 rescheduled',
              body: 'Lab 4 moved to Wednesday.',
            ),
          );
        }
        return const _MockResponse(statusCode: 404);
      });

      final dio = Dio(BaseOptions(baseUrl: 'https://gmail.googleapis.com/gmail/v1/users/me'));
      dio.httpClientAdapter = adapter;
      final client = GmailClient(dio: dio);

      final result = await client.syncAcademic(
        accessToken: 'tok-123',
        schedule: testSchedule,
        nowUtc: nowUtc,
        universityDomain: 'msa.edu.eg',
        lastCheckedEpoch: lastEpoch,
        previousSeenIds: const ['seen-1'],
        isBaseline: false,
      );

      final listReq = adapter.requests.first.options;
      expect(listReq.headers['Authorization'], 'Bearer tok-123');
      expect(listReq.queryParameters['q'], startsWith('after:${lastEpoch - 300} '));
      expect(result.payload.errors, isEmpty);
      expect(result.seenIds, containsAll(['seen-1', 'new-1']));
      expect(result.seenIds.length, 2);
      expect(result.newChangeEvents.map((e) => e.id), ['chg:gmail:new-1']);
      expect(result.newChangeEvents.single.kind, ChangeKind.professorEmail);
    });

    test('skips self-sent emails and non-university promos/social mail', () async {
      final nowUtc = DateTime.utc(2026, 12, 23, 12, 0);
      final adapter = _MockAdapter((opts, _) {
        if (opts.path == '/messages') {
          return _MockResponse.json({
            'messages': [
              {'id': 'self-1'},
              {'id': 'promo-1'},
              {'id': 'social-1'},
              {'id': 'uni-promo-1'},
            ],
          });
        }
        switch (opts.path) {
          case '/messages/self-1':
            return _MockResponse.json(
              _gmailMessage(
                id: 'self-1',
                from: 'student@msa.edu.eg',
                subject: 'Re: quiz question',
                body: 'Sent by myself.',
              ),
            );
          case '/messages/promo-1':
            return _MockResponse.json(
              _gmailMessage(
                id: 'promo-1',
                from: 'deals@shop.example',
                subject: 'Quiz night discount!',
                body: 'Buy now.',
                labelIds: const ['INBOX', 'CATEGORY_PROMOTIONS'],
              ),
            );
          case '/messages/social-1':
            return _MockResponse.json(
              _gmailMessage(
                id: 'social-1',
                from: 'alerts@social.example',
                subject: 'Exam group invite',
                body: 'Join our social group.',
                labelIds: const ['INBOX', 'CATEGORY_SOCIAL'],
              ),
            );
          case '/messages/uni-promo-1':
            return _MockResponse.json(
              _gmailMessage(
                id: 'uni-promo-1',
                from: 'Dr. Ada <ada@external.example>',
                subject: 'CSE241 makeup quiz notice',
                body: 'Makeup quiz on Thursday.',
                labelIds: const ['INBOX', 'CATEGORY_PROMOTIONS'],
              ),
            );
          default:
            return const _MockResponse(statusCode: 404);
        }
      });

      final dio = Dio(BaseOptions(baseUrl: 'https://gmail.googleapis.com/gmail/v1/users/me'));
      dio.httpClientAdapter = adapter;
      final client = GmailClient(dio: dio);

      final result = await client.syncAcademic(
        accessToken: 'tok-123',
        schedule: testSchedule,
        nowUtc: nowUtc,
        studentEmail: 'student@msa.edu.eg',
        universityDomain: 'msa.edu.eg',
        isBaseline: false,
      );

      expect(result.payload.errors, isEmpty);
      expect(result.newChangeEvents.length, 1);
      expect(result.newChangeEvents.single.entityId, 'gmail:uni-promo-1');
      expect(result.newChangeEvents.single.summary, 'From Dr. Ada');
    });

    test('strips quoted replies from email body', () async {
      final nowUtc = DateTime.utc(2026, 12, 23, 12, 0);
      final adapter = _MockAdapter((opts, _) {
        if (opts.path == '/messages') {
          return _MockResponse.json({
            'messages': [
              {'id': 'q-on-wrote'},
              {'id': 'q-orig-msg'},
            ],
          });
        }
        if (opts.path == '/messages/q-on-wrote') {
          return _MockResponse.json(
            _gmailMessage(
              id: 'q-on-wrote',
              from: 'Dr. Smith <smith@msa.edu.eg>',
              subject: 'Re: CSE241 Quiz',
              body:
                  'Please bring a calculator.\r\n> earlier quoted line\r\nOn Mon, Dec 21, 2026 at 9:00 AM Student wrote:\r\nSecret old thread text.',
            ),
          );
        }
        return _MockResponse.json(
          _gmailMessage(
            id: 'q-orig-msg',
            from: 'Dr. Smith <smith@msa.edu.eg>',
            subject: 'FW: CSE241 Lab',
            body:
                'Lab report is due Sunday.\n-----Original Message-----\nFrom: someone@msa.edu.eg\nOld text should be dropped.',
          ),
        );
      });

      final dio = Dio(BaseOptions(baseUrl: 'https://gmail.googleapis.com/gmail/v1/users/me'));
      dio.httpClientAdapter = adapter;
      final client = GmailClient(dio: dio);

      final result = await client.syncAcademic(
        accessToken: 'tok-123',
        schedule: testSchedule,
        nowUtc: nowUtc,
        universityDomain: 'msa.edu.eg',
        isBaseline: false,
      );

      final onWroteEvent =
          result.newChangeEvents.firstWhere((e) => e.id == 'chg:gmail:q-on-wrote');
      expect(onWroteEvent.detail, 'Please bring a calculator.');
      expect(onWroteEvent.detail, isNot(contains('> earlier quoted line')));
      expect(onWroteEvent.detail, isNot(contains('Secret old thread text')));

      final origEvent =
          result.newChangeEvents.firstWhere((e) => e.id == 'chg:gmail:q-orig-msg');
      expect(origEvent.detail, 'Lab report is due Sunday.');
      expect(origEvent.detail, isNot(contains('Original Message')));
      expect(origEvent.detail, isNot(contains('Old text should be dropped')));
    });

    test('emits 0 change events when isBaseline is true', () async {
      final nowUtc = DateTime.utc(2026, 12, 23, 12, 0);
      final adapter = _MockAdapter((opts, _) {
        if (opts.path == '/messages') {
          return _MockResponse.json({
            'messages': [
              {'id': 'base-1'},
            ],
          });
        }
        return _MockResponse.json(
          _gmailMessage(
            id: 'base-1',
            from: 'Dr. Smith <smith@msa.edu.eg>',
            subject: 'CSE241 Midterm schedule',
            body: 'Midterm is next Tuesday.',
          ),
        );
      });

      final dio = Dio(BaseOptions(baseUrl: 'https://gmail.googleapis.com/gmail/v1/users/me'));
      dio.httpClientAdapter = adapter;
      final client = GmailClient(dio: dio);

      final result = await client.syncAcademic(
        accessToken: 'tok-123',
        schedule: testSchedule,
        nowUtc: nowUtc,
        universityDomain: 'msa.edu.eg',
        isBaseline: true,
      );

      expect(result.payload.errors, isEmpty);
      expect(result.newChangeEvents, isEmpty);
      expect(result.seenIds, ['base-1']);
    });
  });

  group('DriveAppDataSync', () {
    const samplePayload = PersonalBackupPayload(
      schemaVersion: PersonalBackupPayload.currentSchema,
      updatedAtIso: '2026-12-23T12:00:00Z',
      schedule: testSchedule,
      completedTopicKeys: ['CSE241:logic-gates', 'CSE241:flip-flops'],
      customEvents: [
        CustomCalendarEvent(
          id: 'ev-1',
          title: 'Study session',
          dateIso: '2026-12-24',
          startTime: '18:00',
          endTime: '20:00',
          room: 'Library',
          notes: 'Review chapter 3',
        ),
      ],
      themeMode: AppThemeMode.obsidianNight,
    );

    test('uses multipart POST create when no existing file is found', () async {
      final adapter = _MockAdapter((opts, _) {
        if (opts.method == 'GET') {
          return _MockResponse.json({'files': <dynamic>[]});
        }
        return const _MockResponse(statusCode: 200);
      });
      final dio = Dio();
      dio.httpClientAdapter = adapter;
      final sync = DriveAppDataSync(dio: dio);

      await sync.push(accessToken: 'drive-tok', payload: samplePayload);

      expect(adapter.requests.length, 2);
      final findReq = adapter.requests[0].options;
      expect(findReq.method, 'GET');
      expect(findReq.queryParameters['spaces'], 'appDataFolder');
      expect(findReq.headers['Authorization'], 'Bearer drive-tok');

      final createReq = adapter.requests[1];
      expect(createReq.options.method, 'POST');
      expect(
        createReq.options.path,
        'https://www.googleapis.com/upload/drive/v3/files',
      );
      expect(createReq.options.queryParameters['uploadType'], 'multipart');
      expect(
        createReq.options.headers['Content-Type']?.toString(),
        startsWith('multipart/related; boundary=quizradar_v7_'),
      );
      expect(createReq.bodyText, contains(DriveAppDataSync.backupFileName));
      expect(createReq.bodyText, contains('"parents":["appDataFolder"]'));
      expect(createReq.bodyText, contains('"themeMode":"obsidianNight"'));
    });

    test('uses media PATCH when existing file is found', () async {
      final adapter = _MockAdapter((opts, _) {
        if (opts.method == 'GET') {
          return _MockResponse.json({
            'files': [
              {'id': 'existing-file-42', 'modifiedTime': '2026-12-22T10:00:00Z'},
            ],
          });
        }
        return const _MockResponse(statusCode: 200);
      });
      final dio = Dio();
      dio.httpClientAdapter = adapter;
      final sync = DriveAppDataSync(dio: dio);

      await sync.push(accessToken: 'drive-tok', payload: samplePayload);

      expect(adapter.requests.length, 2);
      final patchReq = adapter.requests[1];
      expect(patchReq.options.method, 'PATCH');
      expect(
        patchReq.options.path,
        'https://www.googleapis.com/upload/drive/v3/files/existing-file-42',
      );
      expect(patchReq.options.queryParameters['uploadType'], 'media');
      expect(patchReq.options.headers['Authorization'], 'Bearer drive-tok');
      expect(
        patchReq.options.headers['Content-Type'],
        'application/json; charset=UTF-8',
      );
      final decoded = jsonDecode(patchReq.bodyText) as Map<String, dynamic>;
      expect(decoded['schemaVersion'], PersonalBackupPayload.currentSchema);
      expect(decoded['completedTopicKeys'], samplePayload.completedTopicKeys);
    });

    test('pull and JSON round-trip contain zero secrets or feed URLs', () async {
      final encoded = jsonEncode(samplePayload.toJson());
      final adapter = _MockAdapter((opts, _) {
        if (opts.queryParameters['alt'] == 'media') {
          return _MockResponse(body: encoded, contentType: 'text/plain');
        }
        return _MockResponse.json({
          'files': [
            {'id': 'file-99'},
          ],
        });
      });
      final dio = Dio();
      dio.httpClientAdapter = adapter;
      final sync = DriveAppDataSync(dio: dio);

      final pulled = await sync.pull(accessToken: 'drive-tok');
      expect(pulled, isNotNull);
      expect(pulled!.schemaVersion, samplePayload.schemaVersion);
      expect(pulled.updatedAtIso, samplePayload.updatedAtIso);
      expect(pulled.schedule.semester, 'Fall 2026');
      expect(pulled.schedule.courses.single.id, 'CSE241');
      expect(pulled.completedTopicKeys, ['CSE241:logic-gates', 'CSE241:flip-flops']);
      expect(pulled.customEvents.single.title, 'Study session');
      expect(pulled.themeMode, AppThemeMode.obsidianNight);
      expect(AppThemeMode.fromString('pitchBlack'), AppThemeMode.obsidianNight);

      final roundTripJson = jsonEncode(pulled.toJson());
      final roundTripMap = jsonDecode(roundTripJson) as Map<String, dynamic>;
      expect(
        roundTripMap.keys.toSet(),
        {
          'schemaVersion',
          'updatedAtIso',
          'schedule',
          'completedTopicKeys',
          'customEvents',
          'themeMode',
        },
      );
      for (final forbidden in [
        'token',
        'password',
        'apiKey',
        'gemini',
        'oauth',
        'feedUrl',
        'ics',
        'secret',
      ]) {
        expect(roundTripJson.toLowerCase(), isNot(contains(forbidden.toLowerCase())));
      }
    });

    test('pull returns null when no backup file exists', () async {
      final adapter = _MockAdapter((opts, _) => _MockResponse.json({'files': []}));
      final dio = Dio();
      dio.httpClientAdapter = adapter;
      final sync = DriveAppDataSync(dio: dio);

      expect(await sync.pull(accessToken: 'drive-tok'), isNull);
    });

    test('translates 403 accessNotConfigured and insufficientPermissions cleanly', () async {
      for (final (reason, expectedText) in [
        ('accessNotConfigured', 'Google Drive API is disabled'),
        ('insufficientPermissions', 'Drive backup permission was not granted'),
      ]) {
        final dio = Dio()
          ..httpClientAdapter = _MockAdapter(
            (_, __) => _MockResponse(
              statusCode: 403,
              body: jsonEncode({
                'error': {
                  'code': 403,
                  'message': 'Forbidden',
                  'errors': [{'reason': reason}],
                },
              }),
              contentType: 'application/json',
            ),
          );
        final sync = DriveAppDataSync(dio: dio);
        await expectLater(
          () => sync.pull(accessToken: 'drive-tok'),
          throwsA(
            isA<DriveSyncException>().having(
              (e) => e.message,
              'message',
              contains(expectedText),
            ),
          ),
        );
      }
    });
  });

  group('IcsFeedClient', () {
    const sampleIcs = '''
BEGIN:VCALENDAR
VERSION:2.0
PRODID:-//QuizRadar Test//EN
BEGIN:VEVENT
UID:ics-evt-1
DTSTART:20261228T100000Z
DTEND:20261228T110000Z
SUMMARY:CSE241 Quiz 3
DESCRIPTION:Covers sequential logic
LOCATION:Hall C
END:VEVENT
END:VCALENDAR
''';

    test('rejects non-HTTPS feeds and enforces maxFeeds = 10', () async {
      final adapter = _MockAdapter((opts, _) {
        return const _MockResponse(
          body: sampleIcs,
          contentType: 'text/calendar',
        );
      });
      final dio = Dio(BaseOptions(responseType: ResponseType.plain));
      dio.httpClientAdapter = adapter;
      final client = IcsFeedClient(dio: dio);

      final urls = [
        'http://insecure.example/cal.ics',
        'ftp://other.example/cal.ics',
        'webcal://legacy.example/cal.ics',
        for (var i = 1; i <= 12; i++) 'https://cal.example/feed-$i.ics',
      ];

      final payload = await client.syncFeeds(feedUrls: urls, schedule: testSchedule);

      expect(adapter.requests.length, IcsFeedClient.maxFeeds);
      expect(IcsFeedClient.maxFeeds, 10);
      for (final req in adapter.requests) {
        expect(req.options.path, startsWith('https://'));
      }
      expect(
        adapter.requests.map((r) => r.options.path),
        isNot(contains('https://cal.example/feed-11.ics')),
      );
      expect(
        adapter.requests.map((r) => r.options.path),
        isNot(contains('https://cal.example/feed-12.ics')),
      );
      expect(payload.errors, isEmpty);
      expect(payload.assessments.length, 10);
    });

    test('parses valid .ics and surfaces HTTP errors into payload.errors', () async {
      final adapter = _MockAdapter((opts, _) {
        if (opts.path.contains('broken')) {
          return const _MockResponse(body: 'Server Error', statusCode: 500);
        }
        return const _MockResponse(
          body: sampleIcs,
          contentType: 'text/calendar',
        );
      });
      final dio = Dio(BaseOptions(responseType: ResponseType.plain));
      dio.httpClientAdapter = adapter;
      final client = IcsFeedClient(dio: dio);

      final payload = await client.syncFeeds(
        feedUrls: const [
          'https://cal.example/good.ics',
          'https://cal.example/broken.ics',
        ],
        schedule: testSchedule,
      );

      expect(payload.assessments.length, 1);
      final assessment = payload.assessments.single;
      expect(assessment.courseId, 'CSE241');
      expect(assessment.title, 'CSE241 Quiz 3');
      expect(assessment.room, 'Hall C');
      expect(payload.errors.length, 1);
      expect(payload.errors.single, contains('https://cal.example/broken.ics'));
    });
  });

  group('VisionExtractor', () {
    final dummyBytes = Uint8List.fromList([137, 80, 78, 71]);

    test('rejects AiBackendMode.off', () async {
      final extractor = VisionExtractor(dio: Dio());
      await expectLater(
        () => extractor.extractTimetable(
          bytes: dummyBytes,
          mimeType: 'image/png',
          mode: AiBackendMode.off,
        ),
        throwsA(isA<StateError>()),
      );
    });

    test('Gemini BYOK rejects empty key', () async {
      final extractor = VisionExtractor(dio: Dio());
      await expectLater(
        () => extractor.extractTimetable(
          bytes: dummyBytes,
          mimeType: 'image/png',
          mode: AiBackendMode.geminiByok,
          geminiApiKey: '   ',
        ),
        throwsA(isA<StateError>()),
      );
    });

    test(
      'Gemini BYOK sends x-goog-api-key, falls through 404/503 ladder, and drops malformed rows',
      () async {
        final adapter = _MockAdapter((opts, _) {
          if (opts.path.contains('gemini-2.5-flash-lite')) {
            return _MockResponse.json({'error': 'not found'}, statusCode: 404);
          }
          if (opts.path.contains('gemini-2.5-flash')) {
            return _MockResponse.json({'error': 'unavailable'}, statusCode: 503);
          }
          final modelPayload = {
            'semester': 'Fall 2026',
            'courses': [
              {'id': 'CSE241', 'name': 'Digital Systems', 'colorHex': '#2563EB'},
              {'id': '', 'name': 'Missing ID'},
              'not-a-map',
            ],
            'slots': [
              {
                'id': 's1',
                'courseId': 'CSE241',
                'dayIndex': 0,
                'startTime': '09:00',
                'endTime': '10:30',
                'room': 'A101',
                'slotType': 'Lecture',
              },
              {
                'id': 'bad-time',
                'courseId': 'CSE241',
                'dayIndex': 1,
                'startTime': '9am',
                'endTime': '10:30',
              },
              {
                'id': 'bad-cid',
                'courseId': '',
                'dayIndex': 2,
                'startTime': '11:00',
                'endTime': '12:00',
              },
              42,
            ],
          };
          return _MockResponse.json({
            'candidates': [
              {
                'content': {
                  'parts': [
                    {'text': jsonEncode(modelPayload)},
                  ],
                },
              },
            ],
          });
        });

        final dio = Dio();
        dio.httpClientAdapter = adapter;
        final extractor = VisionExtractor(dio: dio);

        final result = await extractor.extractTimetable(
          bytes: dummyBytes,
          mimeType: 'image/png',
          mode: AiBackendMode.geminiByok,
          geminiApiKey: 'test-gemini-key',
        );

        expect(adapter.requests.length, 3);
        for (final req in adapter.requests) {
          expect(req.options.headers['x-goog-api-key'], 'test-gemini-key');
        }
        expect(adapter.requests[0].options.path, contains('gemini-2.5-flash-lite'));
        expect(adapter.requests[1].options.path, contains('gemini-2.5-flash'));
        expect(adapter.requests[2].options.path, contains('gemini-flash-latest'));

        expect(result.modelUsed, 'gemini-flash-latest');
        expect(result.schedule.semester, 'Fall 2026');
        expect(result.schedule.courses.length, 1);
        expect(result.schedule.slots.length, 1);
        // 2 malformed courses + 3 malformed slots = 5 dropped rows
        expect(result.droppedRows, 5);
      },
    );

    test('Local OpenAI mode calls /chat/completions and parses markdown-fenced JSON', () async {
      final adapter = _MockAdapter((opts, _) {
        final fenced = '''```json
{
  "semester": "Spring 2027",
  "courses": [{"id": "MAT101", "name": "Calculus I", "colorHex": "#10B981"}],
  "slots": [{"courseId": "MAT101", "dayIndex": 2, "startTime": "12:00", "endTime": "13:30", "room": null, "slotType": "Lecture", "group": null}]
}
```''';
        return _MockResponse.json({
          'choices': [
            {
              'message': {'content': fenced},
            },
          ],
        });
      });

      final dio = Dio();
      dio.httpClientAdapter = adapter;
      final extractor = VisionExtractor(dio: dio);

      final result = await extractor.extractTimetable(
        bytes: dummyBytes,
        mimeType: 'image/png',
        mode: AiBackendMode.localOpenAi,
        localBaseUrl: 'http://localhost:11434/v1///',
        localModel: 'qwen2.5vl:3b',
      );

      expect(adapter.requests.length, 1);
      final req = adapter.requests.single;
      expect(req.options.method, 'POST');
      expect(req.options.path, 'http://localhost:11434/v1/chat/completions');
      final body = jsonDecode(req.bodyText) as Map<String, dynamic>;
      expect(body['model'], 'qwen2.5vl:3b');

      expect(result.modelUsed, 'qwen2.5vl:3b');
      expect(result.droppedRows, 0);
      expect(result.schedule.semester, 'Spring 2027');
      expect(result.schedule.courses.single.id, 'MAT101');
      expect(result.schedule.slots.single.id, 'slot-1');
      expect(result.schedule.slots.single.room, isNull);
    });
  });
}
