import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/connectors/gmail/gmail_client.dart';
import 'package:quizradar/connectors/ics/ics_client.dart';
import 'package:quizradar/connectors/moodle/moodle_client.dart';
import 'package:quizradar/core/db/in_memory_store.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/core/util/http_client_factory.dart';
import 'package:quizradar/platform/notifications.dart';
import 'package:quizradar/platform/secure_store.dart';
import 'package:quizradar/state/app_controller.dart';
import 'package:timezone/timezone.dart' as tz;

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
  @override Future<void> clearGmailTokens() async { _m.remove('gmail'); _m.remove('gmail_ref'); }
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

class _FakeNotificationsPlugin extends Fake implements FlutterLocalNotificationsPlugin {
  int initCalls = 0;
  int cancelCalls = 0;
  int scheduleCalls = 0;
  final List<int> cancelledIds = [];
  final List<int> scheduledIds = [];

  @override
  Future<bool?> initialize({
    required InitializationSettings settings,
    DidReceiveNotificationResponseCallback? onDidReceiveNotificationResponse,
    DidReceiveBackgroundNotificationResponseCallback? onDidReceiveBackgroundNotificationResponse,
  }) async {
    initCalls++;
    return true;
  }

  @override
  Future<void> cancel({required int id, String? tag}) async {
    cancelCalls++;
    cancelledIds.add(id);
  }

  @override
  Future<void> zonedSchedule({
    required int id,
    required tz.TZDateTime scheduledDate,
    required NotificationDetails notificationDetails,
    required AndroidScheduleMode androidScheduleMode,
    String? title,
    String? body,
    String? payload,
    DateTimeComponents? matchDateTimeComponents,
  }) async {
    scheduleCalls++;
    scheduledIds.add(id);
  }
}

class _AsyncAdapter implements HttpClientAdapter {
  _AsyncAdapter(this.handler);
  final Future<ResponseBody> Function(RequestOptions options, Future<void>? cancelFuture) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => handler(options, cancelFuture);

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonBody(Object data, {int status = 200}) => ResponseBody.fromString(
  jsonEncode(data),
  status,
  headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
);

ResponseBody _icsBody(String ics) => ResponseBody.fromString(
  ics,
  200,
  headers: {Headers.contentTypeHeader: ['text/calendar']},
);

const _sampleIcs = '''
BEGIN:VCALENDAR
VERSION:2.0
PRODID:-//QuizRadar//Test//EN
BEGIN:VEVENT
UID:ics-exam-1@uni.edu
SUMMARY:CS312 Midterm Exam
DTSTART:20270515T090000Z
DTEND:20270515T110000Z
LOCATION:Hall B
END:VEVENT
END:VCALENDAR
''';

void main() {
  group('Parallel sync pipeline, cancellation, notification fingerprint & HTTP pooling', () {
    test('3-source parallel sync overlaps Moodle + Gmail + ICS (~120ms each) and commits deterministically', () async {
      final db = InMemoryStore();
      final secrets = _TestSecrets();
      await secrets.writeMoodleToken('m_tok');
      await secrets.writeGmailAccessToken('g_tok');
      await db.setConfig('moodle_url', 'https://lms.uni.edu');
      await db.setConfig('moodle_user_id', '7');

      var fetchDelay = Duration.zero;
      var inFlight = 0;
      var maxConcurrent = 0;

      Future<T> simulatedFetch<T>(T Function() build) async {
        inFlight++;
        maxConcurrent = math.max(maxConcurrent, inFlight);
        if (fetchDelay > Duration.zero) await Future<void>.delayed(fetchDelay);
        inFlight--;
        return build();
      }

      final moodleDio = Dio()
        ..httpClientAdapter = _AsyncAdapter((opts, _) async {
          final fn = (opts.data as Map<String, dynamic>)['wsfunction'] as String;
          if (fn == 'core_enrol_get_users_courses') {
            return simulatedFetch(() => _jsonBody([
              {'id': 10, 'shortname': 'CS312', 'fullname': 'Database Systems'},
            ]));
          }
          if (fn == 'mod_assign_get_assignments') return _jsonBody({'courses': []});
          if (fn == 'mod_quiz_get_quizzes_by_courses') return _jsonBody({'quizzes': []});
          if (fn == 'mod_forum_get_forums_by_courses') return _jsonBody([]);
          if (fn == 'gradereport_user_get_grade_items') return _jsonBody({'usergrades': []});
          return _jsonBody({});
        });

      final gmailDio = Dio(BaseOptions(baseUrl: 'https://gmail.googleapis.com/gmail/v1/users/me'))
        ..httpClientAdapter = _AsyncAdapter((opts, _) async {
          if (opts.path == '/messages') {
            return simulatedFetch(() => _jsonBody({'messages': []}));
          }
          return _jsonBody({});
        });

      final icsDio = Dio(BaseOptions(responseType: ResponseType.plain))
        ..httpClientAdapter = _AsyncAdapter((opts, _) async {
          return simulatedFetch(() => _icsBody(_sampleIcs));
        });

      final container = ProviderContainer(overrides: [
        localStoreProvider.overrideWithValue(db),
        secureStoreProvider.overrideWithValue(secrets),
        notificationServiceProvider.overrideWithValue(_NoopNotifications()),
        moodleClientProvider.overrideWithValue(MoodleClient(dio: moodleDio)),
        gmailClientProvider.overrideWithValue(GmailClient(dio: gmailDio)),
        icsClientProvider.overrideWithValue(IcsFeedClient(dio: icsDio)),
      ]);
      addTearDown(container.dispose);
      await container.read(appControllerProvider.future);
      await container.read(settingsNotifierProvider.notifier).addIcsSubscription(
        url: 'https://calendar.uni.edu/exams.ics',
        label: 'Uni Exams',
      );

      // Warm up Dart JIT once before timing wall-clock overlap
      await container.read(syncNotifierProvider.notifier).syncAllSources();

      fetchDelay = const Duration(milliseconds: 120);
      inFlight = 0;
      maxConcurrent = 0;
      final sw = Stopwatch()..start();
      await container.read(syncNotifierProvider.notifier).syncAllSources();
      sw.stop();

      // 3 x 120ms sequential would take >= 360ms; parallel overlaps all 3 in ~120-160ms
      expect(maxConcurrent, equals(3));
      expect(sw.elapsedMilliseconds, lessThan(260));
      expect((await db.loadCourses()).any((c) => c.name == 'Database Systems'), isTrue);
      expect((await db.loadAssessments()).any((a) => a.title.contains('Midterm Exam')), isTrue);
      final runs = await db.loadSyncRuns(limit: 10);
      expect(runs.map((r) => r.source).toSet(), containsAll(['moodle', 'gmail', 'ics']));
      expect(runs.every((r) => r.status == SyncRunStatus.succeeded), isTrue);
    });

    test('cancelActiveSource("moodle") mid-wave cancels Moodle while Gmail & ICS finish cleanly', () async {
      final db = InMemoryStore();
      final secrets = _TestSecrets();
      await secrets.writeMoodleToken('m_tok');
      await secrets.writeGmailAccessToken('g_tok');
      await db.setConfig('moodle_url', 'https://lms.uni.edu');
      await db.setConfig('moodle_user_id', '7');

      final allStarted = Completer<void>();
      var startedCount = 0;
      void markStarted() {
        startedCount++;
        if (startedCount == 3 && !allStarted.isCompleted) allStarted.complete();
      }

      var moodleCancelled = false;
      final moodleHold = Completer<void>();
      final siblingsRelease = Completer<void>();

      final moodleDio = Dio()
        ..httpClientAdapter = _AsyncAdapter((opts, cancelFuture) async {
          markStarted();
          if (cancelFuture != null) {
            unawaited(cancelFuture.then((_) {
              moodleCancelled = true;
              if (!moodleHold.isCompleted) moodleHold.complete();
            }));
          }
          await moodleHold.future;
          return _jsonBody([{'id': 99, 'shortname': 'ZOMBIE', 'fullname': 'Zombie Course'}]);
        });

      final gmailDio = Dio(BaseOptions(baseUrl: 'https://gmail.googleapis.com/gmail/v1/users/me'))
        ..httpClientAdapter = _AsyncAdapter((opts, _) async {
          if (opts.path == '/messages') {
            markStarted();
            await siblingsRelease.future;
            return _jsonBody({'messages': []});
          }
          return _jsonBody({});
        });

      final icsDio = Dio(BaseOptions(responseType: ResponseType.plain))
        ..httpClientAdapter = _AsyncAdapter((opts, _) async {
          markStarted();
          await siblingsRelease.future;
          return _icsBody(_sampleIcs);
        });

      final container = ProviderContainer(overrides: [
        localStoreProvider.overrideWithValue(db),
        secureStoreProvider.overrideWithValue(secrets),
        notificationServiceProvider.overrideWithValue(_NoopNotifications()),
        moodleClientProvider.overrideWithValue(MoodleClient(dio: moodleDio)),
        gmailClientProvider.overrideWithValue(GmailClient(dio: gmailDio)),
        icsClientProvider.overrideWithValue(IcsFeedClient(dio: icsDio)),
      ]);
      addTearDown(container.dispose);
      await container.read(appControllerProvider.future);
      await container.read(settingsNotifierProvider.notifier).addIcsSubscription(
        url: 'https://calendar.uni.edu/exams.ics',
        label: 'Uni Exams',
      );

      final waveFuture = container.read(syncNotifierProvider.notifier).syncAllSources();
      await allStarted.future;

      // Disconnect Moodle mid-wave (exercises AuthNotifier.disconnectMoodle + cancelActiveSource);
      // Gmail & ICS must still commit cleanly!
      await container.read(authNotifierProvider.notifier).disconnectMoodle();
      siblingsRelease.complete();
      await waveFuture;

      expect(moodleCancelled, isTrue);
      expect(container.read(authNotifierProvider).value!.moodleConnected, isFalse);
      expect((await db.loadCourses()).any((c) => c.name == 'Zombie Course'), isFalse);
      expect((await db.loadAssessments()).any((a) => a.title.contains('Midterm Exam')), isTrue);
      final runs = await db.loadSyncRuns(limit: 10);
      expect(runs.any((r) => r.source == 'gmail' && r.status == SyncRunStatus.succeeded), isTrue);
      expect(runs.any((r) => r.source == 'ics' && r.status == SyncRunStatus.succeeded), isTrue);
    });

    test('single-source timeout isolates timed-out source without killing sibling parallel sources', () async {
      final db = InMemoryStore();
      final secrets = _TestSecrets();
      await secrets.writeMoodleToken('m_tok');
      await secrets.writeGmailAccessToken('g_tok');
      await db.setConfig('moodle_url', 'https://lms.uni.edu');
      await db.setConfig('moodle_user_id', '7');

      final moodleHang = Completer<void>();
      var moodleTimedOutCancelled = false;

      final moodleDio = Dio()
        ..httpClientAdapter = _AsyncAdapter((opts, cancelFuture) async {
          if (cancelFuture != null) {
            unawaited(cancelFuture.then((_) => moodleTimedOutCancelled = true));
          }
          await moodleHang.future;
          return _jsonBody([]);
        });

      final gmailDio = Dio(BaseOptions(baseUrl: 'https://gmail.googleapis.com/gmail/v1/users/me'))
        ..httpClientAdapter = _AsyncAdapter((opts, _) async {
          await Future<void>.delayed(const Duration(milliseconds: 15));
          return _jsonBody({'messages': []});
        });

      final icsDio = Dio(BaseOptions(responseType: ResponseType.plain))
        ..httpClientAdapter = _AsyncAdapter((opts, _) async {
          await Future<void>.delayed(const Duration(milliseconds: 15));
          return _icsBody(_sampleIcs);
        });

      final container = ProviderContainer(overrides: [
        localStoreProvider.overrideWithValue(db),
        secureStoreProvider.overrideWithValue(secrets),
        notificationServiceProvider.overrideWithValue(_NoopNotifications()),
        moodleClientProvider.overrideWithValue(MoodleClient(dio: moodleDio)),
        gmailClientProvider.overrideWithValue(GmailClient(dio: gmailDio)),
        icsClientProvider.overrideWithValue(IcsFeedClient(dio: icsDio)),
        syncSourceTimeoutProvider.overrideWithValue(const Duration(milliseconds: 60)),
      ]);
      addTearDown(container.dispose);
      await container.read(appControllerProvider.future);
      await container.read(settingsNotifierProvider.notifier).addIcsSubscription(
        url: 'https://calendar.uni.edu/exams.ics',
        label: 'Uni Exams',
      );

      await container.read(syncNotifierProvider.notifier).syncAllSources();

      expect(moodleTimedOutCancelled, isTrue);
      final runs = await db.loadSyncRuns(limit: 10);
      expect(runs.any((r) => r.source == 'moodle' && r.errorCode == 'timeout'), isTrue);
      expect(runs.any((r) => r.source == 'gmail' && r.status == SyncRunStatus.succeeded), isTrue);
      expect(runs.any((r) => r.source == 'ics' && r.status == SyncRunStatus.succeeded), isTrue);
      expect((await db.loadAssessments()).any((a) => a.title.contains('Midterm Exam')), isTrue);
    });

    test('NotificationService.syncExamReminders uses fingerprint fast-skip and per-ID diffing', () async {
      final plugin = _FakeNotificationsPlugin();
      final service = NotificationService(plugin: plugin);
      final nowLocal = DateTime(2027, 4, 1, 10, 0);
      const courses = [Course(id: 'CS312', name: 'Database Systems')];
      const exam = Assessment(
        id: 'mid1',
        courseId: 'CS312',
        title: 'Midterm Exam',
        type: AssessmentType.midtermExam,
        source: AssessmentSource.moodle,
        dateIso: '2027-04-05',
        startTime: '11:00',
        room: 'Hall C',
      );

      // 1st sync: schedules 3 reminders (48h, 24h, 2h)
      final count1 = await service.syncExamReminders([exam], enabled: true, nowLocal: nowLocal, courses: courses);
      expect(count1, 3);
      expect(plugin.scheduleCalls, 3);
      expect(plugin.cancelCalls, 0);

      // 2nd sync with identical inputs: ZERO OS cancel or schedule calls (fingerprint fast-skip)
      final count2 = await service.syncExamReminders([exam], enabled: true, nowLocal: nowLocal, courses: courses);
      expect(count2, 3);
      expect(plugin.scheduleCalls, 3);
      expect(plugin.cancelCalls, 0);

      // 3rd sync with changed date: per-ID diff updates all 3 IDs in-place (0 cancels, 3 schedules)
      final moved = exam.copyWith(dateIso: '2027-04-06');
      final count3 = await service.syncExamReminders([moved], enabled: true, nowLocal: nowLocal, courses: courses);
      expect(count3, 3);
      expect(plugin.cancelCalls, 0);
      expect(plugin.scheduleCalls, 6);

      // 4th sync disabled: cancels active 3 and schedules 0
      final count4 = await service.syncExamReminders([moved], enabled: false, nowLocal: nowLocal, courses: courses);
      expect(count4, 0);
      expect(plugin.cancelCalls, 3);
      expect(plugin.scheduleCalls, 6);

      // 5th sync still disabled: ZERO extra cancels
      final count5 = await service.syncExamReminders([moved], enabled: false, nowLocal: nowLocal, courses: courses);
      expect(count5, 0);
      expect(plugin.cancelCalls, 3);

      // Re-enable, then cancelForAssessments resets fingerprint & signatures so next sync re-schedules
      await service.syncExamReminders([moved], enabled: true, nowLocal: nowLocal, courses: courses);
      final schedBeforeCancel = plugin.scheduleCalls;
      await service.cancelForAssessments(['mid1']);
      await service.syncExamReminders([moved], enabled: true, nowLocal: nowLocal, courses: courses);
      expect(plugin.scheduleCalls, schedBeforeCancel + 3);
    });

    test('HttpClientFactory creates keep-alive/gzip-configured Dio instances and closes cleanly', () {
      final dio = HttpClientFactory.create(
        baseUrl: 'https://example.edu/api',
        contentType: Headers.formUrlEncodedContentType,
        maxConnectionsPerHost: 8,
        idleTimeout: const Duration(seconds: 30),
      );

      expect(dio.options.baseUrl, 'https://example.edu/api');
      expect(dio.options.headers['accept-encoding'], 'gzip');
      expect(dio.options.contentType, Headers.formUrlEncodedContentType);
      expect(dio.httpClientAdapter, isA<IOHttpClientAdapter>());
      expect(() => dio.close(force: true), returnsNormally);
    });
  });
}
