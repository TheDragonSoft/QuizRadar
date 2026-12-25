import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/connectors/moodle/moodle_client.dart';
import 'package:quizradar/core/ai/ocr_confidence_scorer.dart';
import 'package:quizradar/core/db/in_memory_store.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/platform/notifications.dart';
import 'package:quizradar/platform/secure_store.dart';
import 'package:quizradar/state/app_controller.dart';
import 'package:quizradar/state/sync_health_policy.dart';

class _MemSecrets extends SecureSecretStore {
  final Map<String, String> _s = {};
  @override
  Future<String?> readMoodleToken() async => _s['moodle'];
  @override
  Future<void> writeMoodleToken(String token) async => _s['moodle'] = token;
  @override
  Future<void> clearMoodleToken() async => _s.remove('moodle');
  @override
  Future<String?> readGmailAccessToken() async => _s['gmail'];
  @override
  Future<void> writeGmailAccessToken(String token) async => _s['gmail'] = token;
  @override
  Future<String?> readGmailRefreshToken() async => _s['gmail_ref'];
  @override
  Future<void> writeGmailRefreshToken(String token) async => _s['gmail_ref'] = token;
  @override
  Future<int?> readGmailExpiresAtEpoch() async => null;
  @override
  Future<void> writeGmailExpiresAtEpoch(int epochSeconds) async {}
  @override
  Future<void> clearGmailTokens() async {
    _s.remove('gmail');
    _s.remove('gmail_ref');
  }
  @override
  Future<String?> readGeminiApiKey() async => _s['gemini'];
  @override
  Future<void> writeGeminiApiKey(String key) async => _s['gemini'] = key;
  @override
  Future<void> clearGeminiApiKey() async => _s.remove('gemini');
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

class _SimpleAdapter implements HttpClientAdapter {
  _SimpleAdapter(this.handler);
  final Map<String, dynamic> Function(RequestOptions o) handler;
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final res = handler(options);
    return ResponseBody.fromString(
      jsonEncode(res['_raw'] ?? res),
      (res['_status'] as int?) ?? 200,
      headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
    );
  }
  @override
  void close({bool force = false}) {}
}

void main() {
  group('M3 Sync Engine, AuthExpired, Disconnect & Merge/Replace Commit', () {
    test('UC-05.2: disconnectMoodle(removeMoodleOnlyItems: true) preserves manual, overridden, corroborated & slots', () async {
      final db = InMemoryStore();
      final secrets = _MemSecrets();
      await db.saveCourse(const Course(id: 'CS312', name: 'Database Systems'));
      await db.saveSlot(const ScheduleSlot(
        id: 'slot_1', courseId: 'CS312', dayIndex: 1, startTime: '09:00', endTime: '10:30', room: 'B204',
      ));
      await db.upsertAssessments([
        const Assessment(id: 'moodle_only', courseId: 'CS312', title: 'Moodle HW 1', type: AssessmentType.assignment, source: AssessmentSource.moodle, dateIso: '2026-11-15'),
        const Assessment(id: 'moodle_overridden', courseId: 'CS312', title: 'Moodle Quiz 1', type: AssessmentType.onlineQuiz, source: AssessmentSource.moodle, dateIso: '2026-11-16'),
        const Assessment(id: 'moodle_corroborated', courseId: 'CS312', title: 'Midterm', type: AssessmentType.midtermExam, source: AssessmentSource.moodle, dateIso: '2026-11-20'),
        const Assessment(id: 'manual_1', courseId: 'CS312', title: 'Personal Lab Prep', type: AssessmentType.labAssessment, source: AssessmentSource.manual, dateIso: '2026-11-18'),
      ]);
      await db.saveOverride(const AssessmentOverride(
        assessmentId: 'moodle_overridden',
        overriddenFields: {'dateIso': '2026-11-16'},
        updatedAtIso: '2026-11-01T10:00:00Z',
      ));
      await db.upsertEvidence([
        const AssessmentEvidence(id: 'ev1', assessmentId: 'moodle_corroborated', source: AssessmentSource.moodle, observedAtIso: '2026-11-01T00:00:00Z'),
        const AssessmentEvidence(id: 'ev2', assessmentId: 'moodle_corroborated', source: AssessmentSource.gmail, observedAtIso: '2026-11-02T00:00:00Z'),
      ]);

      final container = ProviderContainer(overrides: [
        localStoreProvider.overrideWithValue(db),
        secureStoreProvider.overrideWithValue(secrets),
        notificationServiceProvider.overrideWithValue(_NoopNotifications()),
      ]);
      addTearDown(container.dispose);
      await container.read(appControllerProvider.future);

      final removed = await container
          .read(authNotifierProvider.notifier)
          .disconnectMoodle(removeMoodleOnlyItems: true);

      expect(removed, 1);
      final remaining = (await db.loadAssessments()).map((a) => a.id).toSet();
      expect(remaining, {'moodle_overridden', 'moodle_corroborated', 'manual_1'});
      expect((await db.loadSlots()).length, 1); // Timetable slot untouched!
    });

    test('UC-05.5 & UC-05.6: AuthExpired sets banner flag, emits 1-shot alert, clears on reconnect; offline logs skippedOffline', () async {
      final db = InMemoryStore();
      final secrets = _MemSecrets();
      await secrets.writeMoodleToken('expired_tok');
      await db.setConfig('moodle_url', 'https://lms.uni.edu');
      await db.setConfig('moodle_user_id', '42');

      var expiredMode = true;
      var online = true;
      final moodleDio = Dio()
        ..httpClientAdapter = _SimpleAdapter((opts) {
          if (expiredMode) {
            return {'exception': 'moodle_exception', 'errorcode': 'invalidtoken', 'message': 'Invalid token'};
          }
          final fn = (opts.data as Map<String, dynamic>)['wsfunction'] as String;
          if (fn == 'core_webservice_get_site_info') {
            return {'sitename': 'Uni LMS', 'userid': 42, 'fullname': 'Student', 'username': 'stu', 'siteurl': 'https://lms.uni.edu'};
          }
          return {'_raw': []};
        });

      final container = ProviderContainer(overrides: [
        localStoreProvider.overrideWithValue(db),
        secureStoreProvider.overrideWithValue(secrets),
        notificationServiceProvider.overrideWithValue(_NoopNotifications()),
        moodleClientProvider.overrideWithValue(MoodleClient(dio: moodleDio)),
        onlineCheckProvider.overrideWithValue(() async => online),
      ]);
      addTearDown(container.dispose);
      await container.read(appControllerProvider.future);

      // 1. Offline short-circuit records skippedOffline without syncErrors
      online = false;
      await container.read(syncNotifierProvider.notifier).syncAllSources();
      var runs = await db.loadSyncRuns(source: 'moodle');
      expect(runs.first.status, SyncRunStatus.skippedOffline);

      // 2. Online with expired token sets moodleAuthExpired & logs authExpired
      online = true;
      await container.read(syncNotifierProvider.notifier).syncAllSources();
      expect(container.read(syncNotifierProvider).value!.moodleAuthExpired, isTrue);
      runs = await db.loadSyncRuns(source: 'moodle');
      expect(runs.first.status, SyncRunStatus.authExpired);

      // Second sync while expired does NOT spam a duplicate auth-expired ChangeEvent
      final changesBefore = (await db.loadChangeEvents()).length;
      await container.read(syncNotifierProvider.notifier).syncAllSources();
      expect((await db.loadChangeEvents()).length, changesBefore);

      // 3. Disconnect clears moodleAuthExpired immediately in memory too!
      await container.read(authNotifierProvider.notifier).disconnectMoodle();
      expect(container.read(syncNotifierProvider).value!.moodleAuthExpired, isFalse);

      // 4. Reconnecting via token-paste works cleanly
      expiredMode = false;
      await container
          .read(authNotifierProvider.notifier)
          .connectMoodleWithToken(baseUrl: 'https://lms.uni.edu', token: 'fresh_tok');
      expect(container.read(syncNotifierProvider).value!.moodleAuthExpired, isFalse);
    });

    test('SyncHealthPolicy backoff escalates 5m -> 15m -> 60m and manual sync bypasses it', () async {
      final db = InMemoryStore();
      final policy = SyncHealthPolicy(db);
      final t0 = DateTime.utc(2026, 11, 10, 12, 0);

      expect(await policy.recordTransientFailure('moodle', t0), const Duration(minutes: 5));
      expect(await policy.shouldSkipForBackoff('moodle', t0.add(const Duration(minutes: 2)), manual: false), isTrue);
      expect(await policy.shouldSkipForBackoff('moodle', t0.add(const Duration(minutes: 2)), manual: true), isFalse);
      expect(await policy.recordTransientFailure('moodle', t0), const Duration(minutes: 15));
      expect(await policy.recordTransientFailure('moodle', t0), const Duration(minutes: 60));
      await policy.clearBackoff('moodle');
      expect(await policy.shouldSkipForBackoff('moodle', t0, manual: false), isFalse);
    });

    test('UC-07.4: applyExtractedSchedule Merge preserves existing slots & deduplicates; Replace swaps slots only', () async {
      final db = InMemoryStore();
      await db.saveCourse(const Course(id: 'CS312', name: 'Database Systems', aliases: ['CSE312']));
      await db.saveSlot(const ScheduleSlot(
        id: 'manual_slot', courseId: 'CS312', dayIndex: 0, startTime: '08:30', endTime: '10:00', room: 'A101',
      ));
      await db.upsertAssessments([
        const Assessment(id: 'exam_1', courseId: 'CS312', title: 'Midterm', type: AssessmentType.midtermExam, source: AssessmentSource.manual, dateIso: '2026-11-20'),
      ]);

      final container = ProviderContainer(overrides: [
        localStoreProvider.overrideWithValue(db),
        secureStoreProvider.overrideWithValue(_MemSecrets()),
        notificationServiceProvider.overrideWithValue(_NoopNotifications()),
      ]);
      addTearDown(container.dispose);
      await container.read(appControllerProvider.future);

      const imported = ScheduleData(
        courses: [
          Course(id: 'CSE312', name: 'Database Systems'),
          Course(id: 'CS315', name: 'Operating Systems'),
        ],
        slots: [
          // Duplicate of existing manual slot (via alias CSE312 -> CS312)
          ScheduleSlot(id: 'imp_dup', courseId: 'CSE312', dayIndex: 0, startTime: '08:30', endTime: '10:00', room: 'A101'),
          // Brand new slot
          ScheduleSlot(id: 'imp_new', courseId: 'CS315', dayIndex: 2, startTime: '10:00', endTime: '11:30', room: 'B202'),
        ],
      );

      // 1. Default Merge mode keeps manual_slot, skips duplicate, adds imp_new
      await container.read(coursesNotifierProvider.notifier).applyExtractedSchedule(imported);
      var slots = await db.loadSlots();
      expect(slots.length, 2);
      expect(slots.any((s) => s.id == 'manual_slot'), isTrue);
      expect(slots.any((s) => s.id == 'imp_new' && s.courseId == 'CS315'), isTrue);

      // 1b. Second OCR import in Merge mode reusing ID 'ocr-1' must NOT overwrite existing 'ocr-1'
      await container.read(coursesNotifierProvider.notifier).applyExtractedSchedule(
        const ScheduleData(
          courses: [Course(id: 'CS315', name: 'Operating Systems')],
          slots: [
            ScheduleSlot(id: 'imp_new', courseId: 'CS315', dayIndex: 3, startTime: '14:00', endTime: '15:30', room: 'G101'),
          ],
        ),
      );
      slots = await db.loadSlots();
      expect(slots.length, 3); // Original imp_new preserved + new slot got collision-free ID!

      // 2. Replace mode swaps weekly slots while preserving exams!
      await container.read(coursesNotifierProvider.notifier).applyExtractedSchedule(
        const ScheduleData(
          courses: [Course(id: 'CS315', name: 'Operating Systems')],
          slots: [ScheduleSlot(id: 'rep_1', courseId: 'CS315', dayIndex: 4, startTime: '12:00', endTime: '13:30', room: 'C303')],
        ),
        mode: TimetableCommitMode.replace,
      );
      slots = await db.loadSlots();
      expect(slots.map((s) => s.id).toList(), ['rep_1']);
      expect((await db.loadAssessments()).single.id, 'exam_1'); // Assessments untouched!
    });

    test('UC-01.1 & UC-07.4: applyExtractedSchedule(completeOnboarding: false) saves slots without finishing onboarding', () async {
      final db = InMemoryStore();
      final container = ProviderContainer(overrides: [
        localStoreProvider.overrideWithValue(db),
        secureStoreProvider.overrideWithValue(_MemSecrets()),
        notificationServiceProvider.overrideWithValue(_NoopNotifications()),
      ]);
      addTearDown(container.dispose);
      final initial = await container.read(appControllerProvider.future);
      expect(initial.onboardingDone, isFalse);

      await container.read(appControllerProvider.notifier).applyExtractedSchedule(
        const ScheduleData(
          courses: [Course(id: 'CS312', name: 'Database Systems')],
          slots: [
            ScheduleSlot(id: 's1', courseId: 'CS312', dayIndex: 0, startTime: '09:00', endTime: '10:30', room: 'B204'),
          ],
        ),
        completeOnboarding: false,
      );

      final updated = container.read(appControllerProvider).value!;
      expect(updated.onboardingDone, isFalse);
      expect(updated.slots.length, 1);
      expect(await db.getConfig('onboarding_done'), isNull);
    });
  });
}
