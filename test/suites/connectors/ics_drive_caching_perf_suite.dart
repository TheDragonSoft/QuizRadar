import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/connectors/drive_sync/drive_backup.dart';
import 'package:quizradar/connectors/ics/ics_client.dart';
import 'package:quizradar/core/backup/backup_payload.dart';
import 'package:quizradar/core/db/app_store.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/core/parse/ics_parser.dart';
import 'package:quizradar/core/util/async_mutex.dart';
import 'package:quizradar/state/sync_health_policy.dart';
import 'package:quizradar/state/sync_reconcile_helper.dart';
import 'package:quizradar/state/sync_run_recorder.dart';

class _CapturedCall {
  _CapturedCall(this.options, this.bytes);
  final RequestOptions options;
  final Uint8List bytes;
}

class _BytesResponse {
  const _BytesResponse({
    this.bytes = const [],
    this.statusCode = 200,
    this.headers = const {},
  });

  factory _BytesResponse.text(
    String body, {
    int statusCode = 200,
    String contentType = 'text/plain',
    Map<String, List<String>> extraHeaders = const {},
  }) => _BytesResponse(
    bytes: utf8.encode(body),
    statusCode: statusCode,
    headers: {
      Headers.contentTypeHeader: [contentType],
      ...extraHeaders,
    },
  );

  factory _BytesResponse.json(Object? data, {int statusCode = 200}) =>
      _BytesResponse.text(
        jsonEncode(data),
        statusCode: statusCode,
        contentType: Headers.jsonContentType,
      );

  final List<int> bytes;
  final int statusCode;
  final Map<String, List<String>> headers;
}

class _SpyAdapter implements HttpClientAdapter {
  _SpyAdapter(this.handler);

  final FutureOr<_BytesResponse> Function(RequestOptions options, Uint8List body) handler;
  final List<_CapturedCall> calls = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final buf = BytesBuilder(copy: false);
    if (requestStream != null) {
      await for (final chunk in requestStream) {
        buf.add(chunk);
      }
    } else if (options.data is String) {
      buf.add(utf8.encode(options.data as String));
    } else if (options.data is List<int>) {
      buf.add(options.data as List<int>);
    }
    final bytes = buf.takeBytes();
    calls.add(_CapturedCall(options, bytes));
    final res = await handler(options, bytes);
    return ResponseBody.fromBytes(res.bytes, res.statusCode, headers: res.headers);
  }

  @override
  void close({bool force = false}) {}
}

class _CountingIcsParser extends IcsParser {
  _CountingIcsParser();
  int parseCalls = 0;
  int totalBytesParsed = 0;

  @override
  IcsParseResult parseDetailed(
    String rawIcs, {
    required ScheduleData schedule,
    AssessmentSource source = AssessmentSource.ics,
    String? fallbackUrl,
    bool importRecurringSlots = false,
    DateTime? windowStart,
    DateTime? windowEnd,
  }) {
    parseCalls++;
    totalBytesParsed += utf8.encode(rawIcs).length;
    return super.parseDetailed(
      rawIcs,
      schedule: schedule,
      source: source,
      fallbackUrl: fallbackUrl,
      importRecurringSlots: importRecurringSlots,
      windowStart: windowStart,
      windowEnd: windowEnd,
    );
  }
}

class _CountingStore extends InMemoryStore {
  int loadAssessmentsCalls = 0;
  int upsertAssessmentsCalls = 0;
  int loadEvidenceCalls = 0;
  int upsertEvidenceCalls = 0;
  int saveSlotCalls = 0;
  int saveSlotsBatchCalls = 0;

  void resetCounts() {
    loadAssessmentsCalls = 0;
    upsertAssessmentsCalls = 0;
    loadEvidenceCalls = 0;
    upsertEvidenceCalls = 0;
    saveSlotCalls = 0;
    saveSlotsBatchCalls = 0;
  }

  @override
  Future<List<Assessment>> loadAssessments({String? semesterId}) {
    loadAssessmentsCalls++;
    return super.loadAssessments(semesterId: semesterId);
  }

  @override
  Future<void> upsertAssessments(List<Assessment> list) {
    upsertAssessmentsCalls++;
    return super.upsertAssessments(list);
  }

  @override
  Future<List<AssessmentEvidence>> loadEvidence({String? assessmentId}) {
    loadEvidenceCalls++;
    return super.loadEvidence(assessmentId: assessmentId);
  }

  @override
  Future<void> upsertEvidence(List<AssessmentEvidence> items) {
    upsertEvidenceCalls++;
    return super.upsertEvidence(items);
  }

  @override
  Future<void> saveSlot(ScheduleSlot slot) {
    saveSlotCalls++;
    return super.saveSlot(slot);
  }

  @override
  Future<void> saveSlots(List<ScheduleSlot> slots) {
    saveSlotsBatchCalls++;
    return super.saveSlots(slots);
  }
}

String _buildLargeIcs(int eventCount, {String suffix = ''}) {
  final sb = StringBuffer()
    ..writeln('BEGIN:VCALENDAR')
    ..writeln('VERSION:2.0')
    ..writeln('PRODID:-//QuizRadar Perf//EN');
  for (var i = 0; i < eventCount; i++) {
    final day = (i % 28) + 1;
    final dayStr = day.toString().padLeft(2, '0');
    sb
      ..writeln('BEGIN:VEVENT')
      ..writeln('UID:perf-evt-$i$suffix')
      ..writeln('DTSTART:202611${dayStr}T090000Z')
      ..writeln('DTEND:202611${dayStr}T100000Z')
      ..writeln('SUMMARY:CS312 Quiz ${i + 1}$suffix')
      ..writeln('DESCRIPTION:Covers lecture module ${i + 1} for Database Systems')
      ..writeln('LOCATION:Hall ${(i % 5) + 1}')
      ..writeln('END:VEVENT');
  }
  sb.writeln('END:VCALENDAR');
  return sb.toString();
}

BackupPayloadV2 _buildBackupPayload({
  required String updatedAtIso,
  int assessmentCount = 40,
  String titleSuffix = '',
}) => BackupPayloadV2(
  updatedAtIso: updatedAtIso,
  semesters: const [
    Semester(id: 'sem_1', name: 'Fall 2026', isActive: true),
  ],
  courses: const [
    Course(id: 'CS312', name: 'Database Systems', semesterId: 'sem_1'),
    Course(id: 'CS315', name: 'Operating Systems', semesterId: 'sem_1'),
  ],
  slots: const [],
  assessments: [
    for (var i = 0; i < assessmentCount; i++)
      Assessment(
        id: 'a_$i',
        semesterId: 'sem_1',
        courseId: i.isEven ? 'CS312' : 'CS315',
        title: 'Quiz ${i + 1}$titleSuffix',
        type: AssessmentType.classQuiz,
        source: AssessmentSource.moodle,
        dateIso: '2026-11-${((i % 28) + 1).toString().padLeft(2, '0')}',
        startTime: '10:00',
        room: 'B204',
        provenanceNote: 'Detailed syllabus notes for module ${i + 1} in Database Systems',
      ),
  ],
  completedTopicKeys: [for (var i = 0; i < 20; i++) 'CS312:topic_$i'],
);

void main() {
  const schedule = ScheduleData(
    courses: [Course(id: 'CS312', name: 'Database Systems', semesterId: 'sem_1')],
  );

  group('ICS HTTP conditional caching & reconciliation skip (UC-06.4–06.6)', () {
    test('sends If-None-Match/If-Modified-Since and skips parse + reconciliation on HTTP 304', () async {
      final icsBody = _buildLargeIcs(15);
      final parser = _CountingIcsParser();
      var return304 = false;
      final adapter = _SpyAdapter((opts, _) {
        if (return304) {
          return const _BytesResponse(
            statusCode: 304,
            headers: {
              'etag': ['"etag-v1"'],
              'last-modified': ['Tue, 10 Nov 2026 08:00:00 GMT'],
            },
          );
        }
        return _BytesResponse.text(
          icsBody,
          contentType: 'text/calendar',
          extraHeaders: {
            'etag': ['"etag-v1"'],
            'last-modified': ['Tue, 10 Nov 2026 08:00:00 GMT'],
          },
        );
      });
      final dio = Dio(BaseOptions(responseType: ResponseType.plain))
        ..httpClientAdapter = adapter;
      final client = IcsFeedClient(dio: dio, parser: parser);

      const initialSub = IcsFeedSubscription(
        id: 'sub_1',
        label: 'Moodle Calendar',
        url: 'https://lms.example.edu/cal.ics?token=secret123',
      );

      final store = _CountingStore();
      await store.saveSemester(const Semester(id: 'sem_1', name: 'Fall 2026', isActive: true));
      await store.saveCourse(const Course(id: 'CS312', name: 'Database Systems', semesterId: 'sem_1'));
      final recorder = SyncRunRecorder(store, SyncHealthPolicy(store));
      final mutex = AsyncMutex();
      const reconciler = SyncReconcileHelper();

      // Cold sync: HTTP 200 -> parses & reconciles.
      final errors1 = <String>[];
      final changes1 = <ChangeEvent>[];
      final after1 = await recorder.runIcsSync(
        ics: client,
        mutex: mutex,
        reconciler: reconciler,
        activeSemId: 'sem_1',
        subscriptions: const [initialSub],
        nowUtc: DateTime.utc(2026, 11, 10, 9),
        epochAtStart: mutex.mutationEpoch,
        errors: errors1,
        newChanges: changes1,
      );
      expect(errors1, isEmpty);
      expect(parser.parseCalls, 1);
      expect(after1.single.etag, '"etag-v1"');
      expect(after1.single.lastModified, 'Tue, 10 Nov 2026 08:00:00 GMT');
      expect(after1.single.contentSha256, isNotNull);
      expect(after1.single.lastItemCount, 15);
      expect(store.upsertAssessmentsCalls, greaterThan(0));

      // Warm sync: HTTP 304 -> 0 bytes parsed, 0 DB assessment/evidence reads & writes.
      return304 = true;
      store.resetCounts();
      final bytesBefore = parser.totalBytesParsed;
      final direct304 = await client.syncSubscriptions(
        subscriptions: after1,
        schedule: schedule,
      );
      expect(direct304.unchangedFeedCount, 1);
      expect(direct304.payload.assessments, isEmpty);
      expect(direct304.updatedSubscriptions.single.lastItemCount, 15);
      expect(direct304.updatedSubscriptions.single.etag, '"etag-v1"');
      expect(direct304.updatedSubscriptions.single.lastError, isNull);

      final warmReqHeaders = adapter.calls.last.options.headers;
      expect(warmReqHeaders['If-None-Match'], '"etag-v1"');
      expect(warmReqHeaders['If-Modified-Since'], 'Tue, 10 Nov 2026 08:00:00 GMT');
      expect(warmReqHeaders['Accept-Encoding'], 'gzip');

      final errors2 = <String>[];
      final changes2 = <ChangeEvent>[];
      await recorder.runIcsSync(
        ics: client,
        mutex: mutex,
        reconciler: reconciler,
        activeSemId: 'sem_1',
        subscriptions: after1,
        nowUtc: DateTime.utc(2026, 11, 10, 10),
        epochAtStart: mutex.mutationEpoch,
        errors: errors2,
        newChanges: changes2,
      );
      expect(errors2, isEmpty);
      expect(parser.parseCalls, 1);
      expect(parser.totalBytesParsed, bytesBefore);
      expect(store.loadAssessmentsCalls, 0);
      expect(store.upsertAssessmentsCalls, 0);
      expect(store.loadEvidenceCalls, 0);
      expect(store.upsertEvidenceCalls, 0);
    });

    test('short-circuits parsing via SHA-256 on HTTP 200 without ETag and re-parses when body changes', () async {
      var body = _buildLargeIcs(10, suffix: '-a');
      final parser = _CountingIcsParser();
      final adapter = _SpyAdapter((_, __) => _BytesResponse.text(body, contentType: 'text/calendar'));
      final dio = Dio(BaseOptions(responseType: ResponseType.plain))
        ..httpClientAdapter = adapter;
      final client = IcsFeedClient(dio: dio, parser: parser);

      const sub = IcsFeedSubscription(
        id: 'sub_no_etag',
        label: 'No-ETag Feed',
        url: 'https://cal.example.edu/noetag.ics',
      );

      // Sync 1: parses and stores SHA-256.
      final res1 = await client.syncSubscriptions(subscriptions: const [sub], schedule: schedule);
      expect(parser.parseCalls, 1);
      expect(res1.unchangedFeedCount, 0);
      final hash1 = res1.updatedSubscriptions.single.contentSha256;
      expect(hash1, isNotNull);

      // Sync 2: HTTP 200 with identical body -> SHA-256 skip (0 parses!).
      final res2 = await client.syncSubscriptions(
        subscriptions: res1.updatedSubscriptions,
        schedule: schedule,
      );
      expect(parser.parseCalls, 1);
      expect(res2.unchangedFeedCount, 1);
      expect(res2.payload.assessments, isEmpty);
      expect(res2.updatedSubscriptions.single.lastItemCount, 10);

      // Sync 3: Body changes -> immediately re-parses!
      body = _buildLargeIcs(12, suffix: '-b');
      final res3 = await client.syncSubscriptions(
        subscriptions: res2.updatedSubscriptions,
        schedule: schedule,
      );
      expect(parser.parseCalls, 2);
      expect(res3.unchangedFeedCount, 0);
      expect(res3.payload.assessments, hasLength(12));
      expect(res3.updatedSubscriptions.single.contentSha256, isNot(hash1));
      expect(res3.updatedSubscriptions.single.lastItemCount, 12);

      // JSON round-trip preserves cache fields and keeps backward compatibility.
      final jsonRoundTrip = IcsFeedSubscription.fromJson(
        jsonDecode(jsonEncode(res3.updatedSubscriptions.single.toJson())) as Map<String, dynamic>,
      );
      expect(jsonRoundTrip.contentSha256, res3.updatedSubscriptions.single.contentSha256);
    });

    test('batches recurring slots via saveSlots instead of per-slot writes', () async {
      const recurringIcs = '''
BEGIN:VCALENDAR
VERSION:2.0
BEGIN:VEVENT
UID:rec-1
DTSTART:20261102T090000Z
DTEND:20261102T103000Z
RRULE:FREQ=WEEKLY;BYDAY=MO,WE;COUNT=4
SUMMARY:CS312 Lecture
LOCATION:B204
END:VEVENT
END:VCALENDAR
''';
      final adapter = _SpyAdapter((_, __) => _BytesResponse.text(recurringIcs, contentType: 'text/calendar'));
      final dio = Dio(BaseOptions(responseType: ResponseType.plain))
        ..httpClientAdapter = adapter;
      final client = IcsFeedClient(dio: dio);
      final store = _CountingStore();
      await store.saveSemester(const Semester(id: 'sem_1', name: 'Fall 2026', isActive: true));
      await store.saveCourse(const Course(id: 'CS312', name: 'Database Systems', semesterId: 'sem_1'));
      final recorder = SyncRunRecorder(store, SyncHealthPolicy(store));
      final mutex = AsyncMutex();

      await recorder.runIcsSync(
        ics: client,
        mutex: mutex,
        reconciler: const SyncReconcileHelper(),
        activeSemId: 'sem_1',
        subscriptions: const [
          IcsFeedSubscription(
            id: 'rec_sub',
            label: 'Classes',
            url: 'https://cal.example.edu/classes.ics',
            importRecurringSlots: true,
          ),
        ],
        nowUtc: DateTime.utc(2026, 11, 1),
        epochAtStart: mutex.mutationEpoch,
        errors: [],
        newChanges: [],
      );
      expect(store.saveSlotCalls, 0);
      expect(store.saveSlotsBatchCalls, 1);
      expect((await store.loadSlots(semesterId: 'sem_1')).length, 2);
    });
  });

  group('DriveAppDataSync metadata cache, gzip & MD5 short-circuit (UC-11.2)', () {
    test('caches fileId to skip LIST, recovers on 404, skips unchanged upload, and round-trips gzip + plain JSON', () async {
      var remoteBytes = <int>[];
      var remoteFileId = 'file-v2-1';
      var remoteMd5 = 'md5-v1';
      var failCachedIdWith404 = false;

      final adapter = _SpyAdapter((opts, body) {
        if (opts.method == 'GET' && opts.path == 'https://www.googleapis.com/drive/v3/files') {
          return _BytesResponse.json({
            'files': remoteBytes.isEmpty
                ? <dynamic>[]
                : [
                    {'id': remoteFileId, 'modifiedTime': '2026-12-30T01:00:00Z', 'md5Checksum': remoteMd5},
                  ],
          });
        }
        if (opts.method == 'POST' && opts.path == 'https://www.googleapis.com/upload/drive/v3/files') {
          // Extract gzip payload bytes from multipart body.
          final sep = utf8.encode('\r\n\r\n');
          var idx = 0;
          var found = 0;
          for (var i = 0; i <= body.length - sep.length; i++) {
            if (body[i] == 13 && body[i + 1] == 10 && body[i + 2] == 13 && body[i + 3] == 10) {
              found++;
              if (found == 2) {
                idx = i + 4;
                break;
              }
            }
          }
          // Strip trailing \r\n--boundary--
          final endBoundary = utf8.encode('\r\n--quizradar_v7_');
          var endIdx = body.length;
          for (var i = idx; i <= body.length - endBoundary.length; i++) {
            var match = true;
            for (var j = 0; j < endBoundary.length; j++) {
              if (body[i + j] != endBoundary[j]) {
                match = false;
                break;
              }
            }
            if (match) {
              endIdx = i;
              break;
            }
          }
          remoteBytes = body.sublist(idx, endIdx);
          return _BytesResponse.json({
            'id': remoteFileId,
            'modifiedTime': '2026-12-30T01:00:00Z',
            'md5Checksum': remoteMd5,
          });
        }
        if (opts.method == 'PATCH' && opts.path.startsWith('https://www.googleapis.com/upload/drive/v3/files/')) {
          if (failCachedIdWith404 && opts.path.endsWith('/file-v2-1')) {
            return _BytesResponse.json({'error': {'code': 404, 'message': 'Not Found'}}, statusCode: 404);
          }
          remoteBytes = body;
          remoteMd5 = 'md5-v2';
          return _BytesResponse.json({
            'id': remoteFileId,
            'modifiedTime': '2026-12-30T02:00:00Z',
            'md5Checksum': remoteMd5,
          });
        }
        if (opts.method == 'GET' && opts.queryParameters['alt'] == 'media') {
          return _BytesResponse(bytes: remoteBytes, statusCode: 200);
        }
        if (opts.method == 'GET' && opts.path.startsWith('https://www.googleapis.com/drive/v3/files/')) {
          return _BytesResponse.json({
            'id': remoteFileId,
            'modifiedTime': '2026-12-30T02:00:00Z',
            'md5Checksum': remoteMd5,
          });
        }
        return const _BytesResponse(statusCode: 404);
      });

      final dio = Dio()..httpClientAdapter = adapter;
      final sync = DriveAppDataSync(dio: dio);

      final payload1 = _buildBackupPayload(updatedAtIso: '2026-12-30T01:00:00Z');
      final rawJsonLen = utf8.encode(jsonEncode(payload1.toJson())).length;

      // 1. Cold push: LIST + multipart POST (gzip compressed).
      final push1 = await sync.pushV2(accessToken: 'tok', payload: payload1);
      expect(push1.skipped, isFalse);
      expect(push1.cache.v2FileId, 'file-v2-1');
      expect(push1.cache.lastRemoteMd5, 'md5-v1');
      expect(push1.bytesUploaded, lessThan(rawJsonLen ~/ 2));
      expect(remoteBytes.length >= 2 && remoteBytes[0] == 0x1f && remoteBytes[1] == 0x8b, isTrue);
      expect(adapter.calls.length, 2);

      // 2. Unchanged content (different updatedAtIso only) -> 0 HTTP calls!
      adapter.calls.clear();
      final payloadSameContent = _buildBackupPayload(updatedAtIso: '2026-12-30T01:59:59Z');
      final push2 = await sync.pushV2(
        accessToken: 'tok',
        payload: payloadSameContent,
        cache: push1.cache,
      );
      expect(push2.skipped, isTrue);
      expect(push2.bytesUploaded, 0);
      expect(adapter.calls, isEmpty);

      // 3. Modified content with cached fileId -> 1 direct PATCH (0 LIST calls!).
      final payloadChanged = _buildBackupPayload(
        updatedAtIso: '2026-12-30T02:00:00Z',
        titleSuffix: ' Updated',
      );
      final push3 = await sync.pushV2(
        accessToken: 'tok',
        payload: payloadChanged,
        cache: push2.cache,
      );
      expect(push3.skipped, isFalse);
      expect(adapter.calls.length, 1);
      expect(adapter.calls.single.options.method, 'PATCH');

      // 4. Cached fileId returns 404 -> auto re-lookup via LIST + PATCH to new fileId.
      adapter.calls.clear();
      failCachedIdWith404 = true;
      remoteFileId = 'file-v2-recreated';
      final payload404 = _buildBackupPayload(
        updatedAtIso: '2026-12-30T03:00:00Z',
        titleSuffix: ' Recovered',
      );
      final push4 = await sync.pushV2(
        accessToken: 'tok',
        payload: payload404,
        cache: push3.cache,
      );
      expect(push4.skipped, isFalse);
      expect(push4.cache.v2FileId, 'file-v2-recreated');
      expect(adapter.calls.map((c) => c.options.method), ['PATCH', 'GET', 'PATCH']);

      // 5. Pull with matching MD5 -> 1 tiny metadata GET, 0 media downloads!
      adapter.calls.clear();
      final pullUnchanged = await sync.pullV2Cached(
        accessToken: 'tok',
        cache: push4.cache,
      );
      expect(pullUnchanged.unchanged, isTrue);
      expect(pullUnchanged.payload, isNull);
      expect(adapter.calls.length, 1);
      expect(adapter.calls.single.options.queryParameters['alt'], isNull);

      // 6. Pull with changed MD5 -> downloads gzip bytes and decodes losslessly.
      adapter.calls.clear();
      remoteMd5 = 'md5-v3';
      final pullGzip = await sync.pullV2Cached(
        accessToken: 'tok',
        cache: pullUnchanged.cache,
      );
      expect(pullGzip.unchanged, isFalse);
      expect(pullGzip.payload, isNotNull);
      expect(pullGzip.payload!.assessments.length, 40);
      expect(pullGzip.payload!.assessments.first.title, 'Quiz 1 Recovered');
      expect(pullGzip.cache.lastRemoteMd5, 'md5-v3');

      // 7. Backward compatibility: plain uncompressed UTF-8 JSON on Drive decodes cleanly.
      remoteBytes = utf8.encode(jsonEncode(payload1.toJson()));
      remoteMd5 = 'md5-legacy-plain';
      final pullPlain = await sync.pullV2Cached(
        accessToken: 'tok',
        cache: pullGzip.cache,
      );
      expect(pullPlain.unchanged, isFalse);
      expect(pullPlain.payload!.assessments.first.title, 'Quiz 1');
    });

    test('measures steady-state ICS & Drive caching speedup metrics', () async {
      // ICS benchmark: 200 VEVENTs cold vs warm 304
      final largeIcs = _buildLargeIcs(200);
      final rawIcsBytes = utf8.encode(largeIcs).length;
      final parser = _CountingIcsParser();
      var serve304 = false;
      final icsDio = Dio(BaseOptions(responseType: ResponseType.plain))
        ..httpClientAdapter = _SpyAdapter((_, __) {
          if (serve304) return const _BytesResponse(statusCode: 304);
          return _BytesResponse.text(
            largeIcs,
            contentType: 'text/calendar',
            extraHeaders: {'etag': ['"bench-v1"']},
          );
        });
      final icsClient = IcsFeedClient(dio: icsDio, parser: parser);
      const sub = IcsFeedSubscription(id: 'b1', label: 'Bench', url: 'https://bench.edu/cal.ics');

      final swColdIcs = Stopwatch()..start();
      final coldRes = await icsClient.syncSubscriptions(subscriptions: const [sub], schedule: schedule);
      swColdIcs.stop();

      serve304 = true;
      final swWarmIcs = Stopwatch()..start();
      final warmRes = await icsClient.syncSubscriptions(
        subscriptions: coldRes.updatedSubscriptions,
        schedule: schedule,
      );
      swWarmIcs.stop();

      expect(warmRes.unchangedFeedCount, 1);
      expect(parser.parseCalls, 1);

      // Drive benchmark: 80 assessments raw JSON vs gzip
      final bigPayload = _buildBackupPayload(updatedAtIso: '2026-12-30T00:00:00Z', assessmentCount: 80);
      final rawDriveBytes = utf8.encode(jsonEncode(bigPayload.toJson())).length;
      final gzipDriveBytes = encodeBackupGzip(bigPayload.toJson()).length;
      expect(gzipDriveBytes, lessThan(rawDriveBytes ~/ 3));

      // Print exact metrics for verification logs.
      stdout.writeln(
        '[BENCH] ICS 200-VEVENT cold=${swColdIcs.elapsedMicroseconds}us '
        '(parsed=${rawIcsBytes}B) vs warm304=${swWarmIcs.elapsedMicroseconds}us (parsed=0B)',
      );
      stdout.writeln(
        '[BENCH] Drive 80-assessment payload raw=${rawDriveBytes}B vs gzip=${gzipDriveBytes}B '
        '(${(rawDriveBytes / gzipDriveBytes).toStringAsFixed(1)}x smaller)',
      );
    });
  });
}
