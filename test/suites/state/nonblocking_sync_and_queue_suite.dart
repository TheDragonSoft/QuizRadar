import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/connectors/connector.dart';
import 'package:quizradar/connectors/gmail/gmail_client.dart';
import 'package:quizradar/connectors/moodle/moodle_client.dart';
import 'package:quizradar/core/db/in_memory_store.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/platform/notifications.dart';
import 'package:quizradar/platform/secure_store.dart';
import 'package:quizradar/state/app_controller.dart';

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

void main() {
  group('Non-blocking sync queue, cancellation, onboarding & connector speedups', () {
    test('UC-10.1: single-flight queue coalesces Gmail while Moodle runs & reloads progressively', () async {
      final db = InMemoryStore();
      final secrets = _TestSecrets();
      await secrets.writeMoodleToken('m_tok');
      await secrets.writeGmailAccessToken('g_tok');
      await db.setConfig('moodle_url', 'https://lms.uni.edu');
      await db.setConfig('moodle_user_id', '7');

      final moodleGate = Completer<void>();
      final moodleStarted = Completer<void>();
      var gmailCalls = 0;
      var moodleCalls = 0;

      final moodleDio = Dio()
        ..httpClientAdapter = _AsyncAdapter((opts, _) async {
          final fn = (opts.data as Map<String, dynamic>)['wsfunction'] as String;
          if (fn == 'core_enrol_get_users_courses') {
            moodleCalls++;
            if (!moodleStarted.isCompleted) moodleStarted.complete();
            await moodleGate.future;
            return _jsonBody([
              {'id': 10, 'shortname': 'CS312', 'fullname': 'Database Systems'},
            ]);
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
            gmailCalls++;
            return _jsonBody({'messages': []});
          }
          return _jsonBody({});
        });

      final container = ProviderContainer(overrides: [
        localStoreProvider.overrideWithValue(db),
        secureStoreProvider.overrideWithValue(secrets),
        notificationServiceProvider.overrideWithValue(_NoopNotifications()),
        moodleClientProvider.overrideWithValue(MoodleClient(dio: moodleDio)),
        gmailClientProvider.overrideWithValue(GmailClient(dio: gmailDio)),
      ]);
      addTearDown(container.dispose);
      await container.read(appControllerProvider.future);

      final moodleFuture = container.read(syncNotifierProvider.notifier).syncSingleSource('moodle');
      await moodleStarted.future;

      expect(container.read(syncNotifierProvider).value!.isSourceSyncing('moodle'), isTrue);

      // Enqueue Gmail while Moodle is actively syncing (must NOT be silently dropped)
      final gmailFuture = container.read(syncNotifierProvider.notifier).syncSingleSource('gmail');
      final midSync = container.read(syncNotifierProvider).value!;
      expect(midSync.isSourceSyncing('moodle'), isTrue);
      expect(midSync.isSourceQueued('moodle'), isFalse);
      expect(midSync.isSourceQueued('gmail'), isTrue);

      // Background auto-sync tick while in-flight coalesces cleanly without extra wave
      final bgFuture = container.read(syncNotifierProvider.notifier).syncAllSources(manual: false);

      moodleGate.complete();
      await Future.wait([moodleFuture, gmailFuture, bgFuture]);

      final finalSync = container.read(syncNotifierProvider).value!;
      expect(finalSync.isSyncing, isFalse);
      expect(finalSync.queuedSources, isEmpty);
      expect(moodleCalls, 1);
      expect(gmailCalls, 1);
      expect((await db.loadCourses()).any((c) => c.name == 'Database Systems'), isTrue);
    });

    test('UC-10.1: timeout cancels Dio CancelToken and prevents zombie DB writes', () async {
      final db = InMemoryStore();
      final secrets = _TestSecrets();
      await secrets.writeMoodleToken('m_tok');
      await db.setConfig('moodle_url', 'https://lms.uni.edu');
      await db.setConfig('moodle_user_id', '7');

      var cancelTriggered = false;
      final lateResponse = Completer<void>();

      final moodleDio = Dio()
        ..httpClientAdapter = _AsyncAdapter((opts, cancelFuture) async {
          if (cancelFuture != null) {
            unawaited(cancelFuture.then((_) => cancelTriggered = true));
          }
          await lateResponse.future;
          return _jsonBody([
            {'id': 99, 'shortname': 'ZOMBIE101', 'fullname': 'Zombie Course'},
          ]);
        });

      final container = ProviderContainer(overrides: [
        localStoreProvider.overrideWithValue(db),
        secureStoreProvider.overrideWithValue(secrets),
        notificationServiceProvider.overrideWithValue(_NoopNotifications()),
        moodleClientProvider.overrideWithValue(MoodleClient(dio: moodleDio)),
        syncSourceTimeoutProvider.overrideWithValue(const Duration(milliseconds: 50)),
      ]);
      addTearDown(container.dispose);
      await container.read(appControllerProvider.future);

      await container.read(syncNotifierProvider.notifier).syncSingleSource('moodle');
      expect(cancelTriggered, isTrue);

      // Even if underlying socket later finishes, zero zombie rows may land in DB
      lateResponse.complete();
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(await db.loadCourses(), isEmpty);
      final runs = await db.loadSyncRuns(source: 'moodle');
      expect(runs.first.errorCode, 'timeout');
      expect(runs.first.status, SyncRunStatus.failedTransient);
    });

    test('UC-01.1: connectMoodleWithToken and applyExtractedSchedule do not prematurely finish onboarding', () async {
      final db = InMemoryStore();
      final secrets = _TestSecrets();
      final moodleDio = Dio()
        ..httpClientAdapter = _AsyncAdapter((opts, _) async {
          final fn = (opts.data as Map<String, dynamic>)['wsfunction'] as String;
          if (fn == 'core_webservice_get_site_info') {
            return _jsonBody({
              'sitename': 'Uni LMS', 'userid': 7, 'fullname': 'Ada',
              'username': 'ada', 'siteurl': 'https://lms.uni.edu',
            });
          }
          return _jsonBody([]);
        });

      final container = ProviderContainer(overrides: [
        localStoreProvider.overrideWithValue(db),
        secureStoreProvider.overrideWithValue(secrets),
        notificationServiceProvider.overrideWithValue(_NoopNotifications()),
        moodleClientProvider.overrideWithValue(MoodleClient(dio: moodleDio)),
      ]);
      addTearDown(container.dispose);
      await container.read(appControllerProvider.future);

      expect(container.read(appControllerProvider).value!.onboardingDone, isFalse);

      await container
          .read(authNotifierProvider.notifier)
          .connectMoodleWithToken(baseUrl: 'https://lms.uni.edu', token: 'tok');
      expect(await db.getConfig('onboarding_done'), isNull);
      expect(container.read(appControllerProvider).value!.onboardingDone, isFalse);

      await container.read(appControllerProvider.notifier).applyExtractedSchedule(
        const ScheduleData(
          courses: [Course(id: 'CS101', name: 'Intro to CS')],
          slots: [ScheduleSlot(id: 's1', courseId: 'CS101', dayIndex: 1, startTime: '09:00', endTime: '10:30')],
        ),
      );
      expect(await db.getConfig('onboarding_done'), isNull);
      expect(container.read(appControllerProvider).value!.onboardingDone, isFalse);

      await container.read(settingsNotifierProvider.notifier).completeOnboarding();
      expect(container.read(appControllerProvider).value!.onboardingDone, isTrue);
    });

    test('UC-05.4: Moodle prunes submission status for >60-day historical assignments while preserving prior status', () async {
      final nowUtc = DateTime.utc(2026, 11, 15, 12, 0);
      final oldDue = nowUtc.subtract(const Duration(days: 90)).millisecondsSinceEpoch ~/ 1000;
      final recentDue = nowUtc.add(const Duration(days: 5)).millisecondsSinceEpoch ~/ 1000;
      final enrichedAssignIds = <int>[];

      final dio = Dio()
        ..httpClientAdapter = _AsyncAdapter((opts, _) async {
          final body = opts.data as Map<String, dynamic>;
          final fn = body['wsfunction'] as String;
          switch (fn) {
            case 'core_enrol_get_users_courses':
              return _jsonBody([{'id': 10, 'shortname': 'CS312', 'fullname': 'Database Systems'}]);
            case 'mod_assign_get_assignments':
              return _jsonBody({
                'courses': [
                  {
                    'id': 10,
                    'assignments': [
                      {'id': 101, 'cmid': 1, 'name': 'Old HW', 'duedate': oldDue},
                      {'id': 102, 'cmid': 2, 'name': 'Upcoming HW', 'duedate': recentDue},
                      {'id': 103, 'cmid': 3, 'name': 'Undated Project', 'duedate': 0},
                    ],
                  },
                ],
              });
            case 'mod_assign_get_submission_status':
              enrichedAssignIds.add((body['assignid'] as num).toInt());
              return _jsonBody({'lastattempt': {'submission': {'status': 'submitted'}}});
            case 'mod_quiz_get_quizzes_by_courses':
              return _jsonBody({'quizzes': []});
            case 'gradereport_user_get_grade_items':
              return _jsonBody({'usergrades': []});
            case 'mod_forum_get_forums_by_courses':
              return _jsonBody([]);
            default:
              return _jsonBody({});
          }
        });

      final client = MoodleClient(dio: dio);
      final payload = await client.syncAll(
        baseUrl: 'https://lms.uni.edu',
        token: 'tok',
        existingSchedule: const ScheduleData(),
        nowUtc: nowUtc,
        cachedUserId: 7,
        previousSubmissionStatuses: const {'moodle:assign:101': SubmissionStatus.graded},
      );

      expect(enrichedAssignIds.toSet(), {102, 103});
      final oldItem = payload.assessments.firstWhere((a) => a.moodleAssignId == 101);
      final recentItem = payload.assessments.firstWhere((a) => a.moodleAssignId == 102);
      final undatedItem = payload.assessments.firstWhere((a) => a.moodleAssignId == 103);
      expect(oldItem.submissionStatus, SubmissionStatus.graded);
      expect(recentItem.submissionStatus, SubmissionStatus.submitted);
      expect(undatedItem.submissionStatus, SubmissionStatus.submitted);
    });

    test('UC-06.3: GmailClient fetches messages with bounded concurrency <= 5 in deterministic order', () async {
      var inFlight = 0;
      var maxConcurrent = 0;

      final dio = Dio(BaseOptions(baseUrl: 'https://gmail.googleapis.com/gmail/v1/users/me'))
        ..httpClientAdapter = _AsyncAdapter((opts, _) async {
          if (opts.path == '/messages') {
            return _jsonBody({
              'messages': [for (var i = 1; i <= 8; i++) {'id': 'm$i'}],
            });
          }
          inFlight++;
          maxConcurrent = math.max(maxConcurrent, inFlight);
          await Future<void>.delayed(const Duration(milliseconds: 15));
          inFlight--;
          final id = opts.path.split('/').last;
          return _jsonBody({
            'id': id,
            'threadId': 'thr_$id',
            'labelIds': ['INBOX'],
            'payload': {
              'headers': [
                {'name': 'From', 'value': 'Dr. Salma <dr.salma@msa.edu.eg>'},
                {'name': 'Subject', 'value': 'Notice $id'},
                {'name': 'Date', 'value': 'Tue, 10 Nov 2026 09:00:00 +0000'},
              ],
              'mimeType': 'text/plain',
              'body': {'data': base64Url.encode(utf8.encode('Short notice $id'))},
            },
          });
        });

      final client = GmailClient(dio: dio);
      final res = await client.syncAcademic(
        accessToken: 'tok',
        schedule: const ScheduleData(
          courses: [Course(id: 'CS312', name: 'Database Systems', instructorEmail: 'dr.salma@msa.edu.eg')],
        ),
        nowUtc: DateTime.utc(2026, 11, 10, 12),
        isBaseline: false,
      );

      expect(maxConcurrent, greaterThan(1));
      expect(maxConcurrent, lessThanOrEqualTo(5));
      expect(res.newChangeEvents.map((e) => e.id).toList(), [
        for (var i = 1; i <= 8; i++) 'chg:gmail:m$i',
      ]);
    });

    test('UC-06.3: GmailClient aborts immediately on mid-batch offline error with a single message', () async {
      var detailCalls = 0;
      final dio = Dio(BaseOptions(baseUrl: 'https://gmail.googleapis.com/gmail/v1/users/me'))
        ..httpClientAdapter = _AsyncAdapter((opts, _) async {
          if (opts.path == '/messages') {
            return _jsonBody({
              'messages': [for (var i = 1; i <= 20; i++) {'id': 'm$i'}],
            });
          }
          detailCalls++;
          throw DioException.connectionError(
            requestOptions: opts,
            reason: 'Network down',
            error: const SocketException('Network down'),
          );
        });

      final client = GmailClient(dio: dio);
      final res = await client.syncAcademic(
        accessToken: 'tok',
        schedule: const ScheduleData(),
        nowUtc: DateTime.utc(2026, 11, 10, 12),
      );
      expect(res.errorKind, ConnectorErrorKind.offline);
      expect(res.payload.errors, hasLength(1));
      expect(detailCalls, lessThanOrEqualTo(5));
    });

    test('UC-06.5: saveIcsSubscriptionsMetadata preserves feeds added mid-sync and never resurrects removed feeds', () async {
      final db = InMemoryStore();
      final container = ProviderContainer(overrides: [
        localStoreProvider.overrideWithValue(db),
        secureStoreProvider.overrideWithValue(_TestSecrets()),
        notificationServiceProvider.overrideWithValue(_NoopNotifications()),
      ]);
      addTearDown(container.dispose);
      await container.read(appControllerProvider.future);

      final settings = container.read(settingsNotifierProvider.notifier);
      final subA = await settings.addIcsSubscription(url: 'https://a.edu/cal.ics', label: 'Feed A');
      final subB = await settings.addIcsSubscription(url: 'https://b.edu/cal.ics', label: 'Feed B');

      // Snapshot pre-sync subscriptions (A + B), then mid-sync user removes B and adds C
      final preSyncUpdated = [
        subA.copyWith(lastSyncedIso: '2026-11-10T12:00:00Z', lastItemCount: 4),
        subB.copyWith(lastSyncedIso: '2026-11-10T12:00:00Z', lastItemCount: 2),
      ];
      await settings.removeIcsFeed(subB.id);
      final subC = await settings.addIcsSubscription(url: 'https://c.edu/cal.ics', label: 'Feed C');

      await settings.saveIcsSubscriptionsMetadata(preSyncUpdated);

      final live = container.read(settingsNotifierProvider).value!.icsSubscriptions;
      expect(live.map((s) => s.id).toList(), [subA.id, subC.id]);
      expect(live.firstWhere((s) => s.id == subA.id).lastItemCount, 4);
      expect(live.any((s) => s.id == subB.id), isFalse);
    });
  });
}
