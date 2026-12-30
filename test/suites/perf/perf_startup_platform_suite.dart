import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/core/db/in_memory_store.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/core/perf/perf_monitor.dart';
import 'package:quizradar/platform/notifications.dart';
import 'package:quizradar/platform/secure_store.dart';
import 'package:quizradar/state/app_controller.dart';
import 'package:timezone/timezone.dart' as tz;

import 'perf_benchmark_reporter.dart';
import 'perf_fixture_factory.dart';

/// Wraps [InMemoryStore] to count every store read/write call during boot and
/// interactive mutations.
class _CountingStore extends InMemoryStore {
  int readCalls = 0;
  int writeCalls = 0;

  void resetCounts() {
    readCalls = 0;
    writeCalls = 0;
  }

  @override
  Future<String?> getConfig(String key) {
    readCalls++;
    return super.getConfig(key);
  }

  @override
  Future<void> setConfig(String key, String value) {
    writeCalls++;
    return super.setConfig(key, value);
  }

  @override
  Future<List<Semester>> loadSemesters() {
    readCalls++;
    return super.loadSemesters();
  }

  @override
  Future<List<Course>> loadCourses({String? semesterId}) {
    readCalls++;
    return super.loadCourses(semesterId: semesterId);
  }

  @override
  Future<List<ScheduleSlot>> loadSlots({String? semesterId}) {
    readCalls++;
    return super.loadSlots(semesterId: semesterId);
  }

  @override
  Future<List<ScheduleException>> loadScheduleExceptions({String? slotId}) {
    readCalls++;
    return super.loadScheduleExceptions(slotId: slotId);
  }

  @override
  Future<List<Assessment>> loadAssessments({String? semesterId}) {
    readCalls++;
    return super.loadAssessments(semesterId: semesterId);
  }

  @override
  Future<List<AssessmentEvidence>> loadEvidence({String? assessmentId}) {
    readCalls++;
    return super.loadEvidence(assessmentId: assessmentId);
  }

  @override
  Future<Map<String, AssessmentOverride>> loadOverrides() {
    readCalls++;
    return super.loadOverrides();
  }

  @override
  Future<List<ChecklistItem>> loadChecklistItems({String? assessmentId}) {
    readCalls++;
    return super.loadChecklistItems(assessmentId: assessmentId);
  }

  @override
  Future<List<GradeItem>> loadGradeItems({String? semesterId}) {
    readCalls++;
    return super.loadGradeItems(semesterId: semesterId);
  }

  @override
  Future<List<ForumPost>> loadForumPosts({String? semesterId}) {
    readCalls++;
    return super.loadForumPosts(semesterId: semesterId);
  }

  @override
  Future<List<ChangeEvent>> loadChangeEvents({int limit = 200}) {
    readCalls++;
    return super.loadChangeEvents(limit: limit);
  }

  @override
  Future<Set<String>> loadCompletedTopics() {
    readCalls++;
    return super.loadCompletedTopics();
  }

  @override
  Future<List<CustomCalendarEvent>> loadCustomEvents() {
    readCalls++;
    return super.loadCustomEvents();
  }

  @override
  Future<List<SyncRun>> loadSyncRuns({String? source, int limit = 50}) {
    readCalls++;
    return super.loadSyncRuns(source: source, limit: limit);
  }
}

class _CountingSecureStorage extends FlutterSecureStorage {
  _CountingSecureStorage() : super();

  final Map<String, String> _data = {
    'moodle_wstoken': 'tok_moodle',
    'gmail_access_token': 'tok_gmail',
    'gmail_refresh_token': 'tok_refresh',
    'gemini_api_key': 'tok_gemini',
  };
  int readIpcCount = 0;

  @override
  Future<String?> read({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    readIpcCount++;
    return _data[key];
  }

  @override
  Future<void> write({
    required String key,
    required String? value,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value == null) {
      _data.remove(key);
    } else {
      _data[key] = value;
    }
  }

  @override
  Future<void> delete({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    _data.remove(key);
  }

  @override
  Future<void> deleteAll({
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    _data.clear();
  }
}

class _CountingNotificationsPlugin implements FlutterLocalNotificationsPlugin {
  int cancelCalls = 0;
  int scheduleCalls = 0;

  @override
  Future<bool?> initialize({
    required InitializationSettings settings,
    DidReceiveNotificationResponseCallback? onDidReceiveNotificationResponse,
    DidReceiveBackgroundNotificationResponseCallback?
    onDidReceiveBackgroundNotificationResponse,
  }) async => true;

  @override
  Future<void> cancel({required int id, String? tag}) async {
    cancelCalls++;
  }

  @override
  Future<void> zonedSchedule({
    required int id,
    String? title,
    String? body,
    required tz.TZDateTime scheduledDate,
    required NotificationDetails notificationDetails,
    required AndroidScheduleMode androidScheduleMode,
    String? payload,
    DateTimeComponents? matchDateTimeComponents,
  }) async {
    scheduleCalls++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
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
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Performance Benchmarks — Startup, State & Platform', () {
    test('Cold boot read count & single-item mutation reload storm count', () async {
      final store = _CountingStore();
      final semesters = PerfFixtureFactory.buildSemesters();
      for (final s in semesters) {
        await store.saveSemester(s);
      }
      await store.switchActiveSemester(PerfFixtureFactory.activeSemesterId);
      final courses = PerfFixtureFactory.buildCourses(count: 12);
      await store.saveCourses(courses);
      await store.replaceAllSlots(PerfFixtureFactory.buildSlots(courses, slotsPerCourse: 5));
      final assessments = PerfFixtureFactory.buildAssessments(courses, count: 120);
      await store.upsertAssessments(assessments);
      await store.upsertEvidence(PerfFixtureFactory.buildEvidence(assessments, count: 150));
      await store.upsertGradeItems(PerfFixtureFactory.buildGradeItems(courses, count: 120));
      await store.setConfig('onboarding_done', 'true');
      store.resetCounts();

      final fakeStorage = _CountingSecureStorage();
      final secrets = SecureSecretStore(fakeStorage);

      final container = ProviderContainer(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          secureStoreProvider.overrideWithValue(secrets),
          notificationServiceProvider.overrideWithValue(_NoopNotifications()),
        ],
      );
      addTearDown(container.dispose);

      // Measure cold boot across all notifiers
      PerfMonitor.instance.reset();
      final swBoot = Stopwatch()..start();
      final state = await container.read(appControllerProvider.future);
      swBoot.stop();
      expect(state.courses.length, 12);
      expect(state.assessments.length, 120);
      expect(identical(state.schedule, state.schedule), isTrue);
      expect(PerfMonitor.instance.span('startup.app_controller_boot')?.count, greaterThanOrEqualTo(1));

      PerfBenchReporter.reportValue(
        'startup.cold_boot_db_reads',
        domain: 'startup_platform',
        value: store.readCalls,
        unit: 'queries',
      );
      PerfBenchReporter.reportValue(
        'startup.cold_boot_ms',
        domain: 'startup_platform',
        value: swBoot.elapsedMicroseconds / 1000.0,
        unit: 'ms',
      );

      final wasPinned = assessments.first.isPinned;
      // Measure single-item togglePin DB read storm (must be 0 DB reads!)
      store.resetCounts();
      final swPin = Stopwatch()..start();
      await container.read(radarNotifierProvider.notifier).togglePin(assessments.first.id);
      swPin.stop();
      expect(store.readCalls, 0);
      final afterPin = container.read(appControllerProvider).requireValue;
      expect(
        afterPin.assessments.firstWhere((a) => a.id == assessments.first.id).isPinned,
        !wasPinned,
      );
      expect(identical(afterPin.schedule, state.schedule), isTrue);

      PerfBenchReporter.reportValue(
        'state.toggle_pin_db_reads',
        domain: 'startup_platform',
        value: store.readCalls,
        unit: 'queries',
      );
      PerfBenchReporter.reportValue(
        'state.toggle_pin_ms',
        domain: 'startup_platform',
        value: swPin.elapsedMicroseconds / 1000.0,
        unit: 'ms',
      );
    });

    test('In-memory patching avoids reload storms across RadarNotifier and CoursesNotifier mutations', () async {
      final store = _CountingStore();
      await store.saveSemester(const Semester(id: 'sem_1', name: 'Spring 2027', isActive: true));
      await store.switchActiveSemester('sem_1');
      final course = const Course(id: 'CS101', name: 'Algorithms', semesterId: 'sem_1');
      await store.saveCourse(course);
      const slot = ScheduleSlot(id: 'sl_1', courseId: 'CS101', dayIndex: 1, startTime: '09:00', endTime: '10:30');
      await store.saveSlot(slot);
      const item = Assessment(
        id: 'a_1', semesterId: 'sem_1', courseId: 'CS101', courseName: 'Algorithms',
        title: 'Quiz 1', type: AssessmentType.classQuiz, source: AssessmentSource.moodle,
        dateIso: '2027-04-10', startTime: '10:00',
      );
      await store.upsertAssessments([item]);

      final container = ProviderContainer(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          secureStoreProvider.overrideWithValue(SecureSecretStore(_CountingSecureStorage())),
          notificationServiceProvider.overrideWithValue(_NoopNotifications()),
        ],
      );
      addTearDown(container.dispose);

      await container.read(appControllerProvider.future);
      final radar = container.read(radarNotifierProvider.notifier);
      final courses = container.read(coursesNotifierProvider.notifier);

      store.resetCounts();
      await radar.togglePin('a_1');
      await radar.addCustomChecklistItem('a_1', 'Review graphs');
      final addedCk = container.read(radarNotifierProvider).requireValue.checklistItems.first;
      await radar.deleteChecklistItem(addedCk.id);
      await radar.saveNotes('a_1', 'Bring calculator');
      await radar.editAssessment(assessmentId: 'a_1', room: 'Hall B');
      final subUndo = await radar.markSubmitted('a_1');
      await radar.restoreAssessment(subUndo);
      final disUndo = await radar.dismissAssessment('a_1');
      await radar.restoreAssessment(disUndo);
      await radar.saveOverride(
        const AssessmentOverride(
          assessmentId: 'a_1',
          userNotes: 'Updated note',
          updatedAtIso: '2027-04-01T10:00:00Z',
        ),
      );
      const customEv = CustomCalendarEvent(id: 'ev_1', title: 'Study Group', dateIso: '2027-04-09');
      await radar.saveCustomEvent(customEv);
      await radar.deleteCustomEvent('ev_1');

      await courses.editCourse(courseId: 'CS101', name: 'Algorithms & Data Structures');
      await courses.saveCourse(const Course(id: 'CS202', name: 'Operating Systems', semesterId: 'sem_1'));
      const slot2 = ScheduleSlot(id: 'sl_2', courseId: 'CS202', dayIndex: 2, startTime: '11:00', endTime: '12:30');
      await courses.saveSlot(slot2);
      const ex = ScheduleException(id: 'ex_1', slotId: 'sl_2', dateIso: '2027-04-06', kind: ScheduleExceptionKind.cancelled);
      await courses.saveException(ex);
      await courses.deleteException('ex_1');
      await courses.deleteSlot('sl_2');

      expect(store.readCalls, 0);
      final finalState = container.read(appControllerProvider).requireValue;
      expect(finalState.courses.map((c) => c.id), containsAll(['CS101', 'CS202']));
      expect(finalState.courses.firstWhere((c) => c.id == 'CS101').name, 'Algorithms & Data Structures');
      expect(finalState.overrides['a_1']?.userNotes, 'Updated note');
      expect(finalState.assessments.first.room, 'Hall B');
    });

    test('SecureSecretStore repeated read IPC count (20 reads)', () async {
      PerfMonitor.instance.reset();
      final fakeStorage = _CountingSecureStorage();
      final secrets = SecureSecretStore(fakeStorage);

      for (var i = 0; i < 5; i++) {
        expect(await secrets.readMoodleToken(), 'tok_moodle');
        expect(await secrets.readGmailAccessToken(), 'tok_gmail');
        expect(await secrets.readGmailRefreshToken(), 'tok_refresh');
        expect(await secrets.readGeminiApiKey(), 'tok_gemini');
      }

      final ipcsAfter20Reads = fakeStorage.readIpcCount;
      expect(ipcsAfter20Reads, lessThanOrEqualTo(4));
      expect(PerfMonitor.instance.span('platform.secure_store_read')?.count, 20);

      // Verify write-through update, clear invalidation, and null-miss caching
      await secrets.writeMoodleToken('tok_moodle_v2');
      expect(await secrets.readMoodleToken(), 'tok_moodle_v2');
      await secrets.clearMoodleToken();
      expect(await secrets.readMoodleToken(), isNull);
      expect(fakeStorage.readIpcCount, ipcsAfter20Reads);
      expect(await secrets.readGmailExpiresAtEpoch(), isNull);
      expect(await secrets.readGmailExpiresAtEpoch(), isNull);
      expect(fakeStorage.readIpcCount, ipcsAfter20Reads + 1);

      PerfBenchReporter.reportValue(
        'platform.secure_store_20_reads_ipcs',
        domain: 'startup_platform',
        value: ipcsAfter20Reads,
        unit: 'ipcs',
      );
    });

    test('NotificationService.syncExamReminders unchanged re-sync IPC count', () async {
      final plugin = _CountingNotificationsPlugin();
      final svc = NotificationService(plugin: plugin);
      final courses = PerfFixtureFactory.buildCourses(count: 6);
      final nowLocal = DateTime(2027, 4, 1, 10, 0);
      final upcoming = List<Assessment>.generate(
        10,
        (i) => Assessment(
          id: 'rem_$i',
          courseId: courses[i % courses.length].id,
          courseName: courses[i % courses.length].name,
          title: 'Midterm $i',
          type: AssessmentType.midtermExam,
          source: AssessmentSource.moodle,
          dateIso: '2027-04-${(5 + i).toString().padLeft(2, '0')}',
          startTime: '11:00',
          room: 'Hall A',
        ),
      );

      // First schedule populates OS alarms
      final firstCount = await svc.syncExamReminders(
        upcoming,
        enabled: true,
        nowLocal: nowLocal,
        config: const QuietHoursConfig(enabled: false),
        courses: courses,
      );
      expect(firstCount, greaterThan(0));

      // Second sync with IDENTICAL assessments must issue 0 IPCs!
      PerfMonitor.instance.reset();
      plugin.cancelCalls = 0;
      plugin.scheduleCalls = 0;
      final secondCount = await svc.syncExamReminders(
        upcoming,
        enabled: true,
        nowLocal: nowLocal,
        config: const QuietHoursConfig(enabled: false),
        courses: courses,
      );
      expect(secondCount, firstCount);
      expect(plugin.cancelCalls + plugin.scheduleCalls, 0);
      expect(PerfMonitor.instance.span('platform.notifications_sync')?.count, 1);

      PerfBenchReporter.reportValue(
        'platform.notifications_unchanged_ipcs',
        domain: 'startup_platform',
        value: plugin.cancelCalls + plugin.scheduleCalls,
        unit: 'ipcs',
      );

      // Modifying 1 assessment reschedules only its changed reminders (0 cancels)
      final modified = [
        upcoming.first.copyWith(room: 'Hall Z'),
        ...upcoming.skip(1),
      ];
      plugin.cancelCalls = 0;
      plugin.scheduleCalls = 0;
      await svc.syncExamReminders(
        modified,
        enabled: true,
        nowLocal: nowLocal,
        config: const QuietHoursConfig(enabled: false),
        courses: courses,
      );
      expect(plugin.cancelCalls, 0);
      expect(plugin.scheduleCalls, 3); // 48h, 24h, 2h for rem_0 only

      // Removing 1 assessment cancels only its reminders and schedules 0
      plugin.cancelCalls = 0;
      plugin.scheduleCalls = 0;
      await svc.syncExamReminders(
        modified.skip(1).toList(),
        enabled: true,
        nowLocal: nowLocal,
        config: const QuietHoursConfig(enabled: false),
        courses: courses,
      );
      expect(plugin.cancelCalls, 3);
      expect(plugin.scheduleCalls, lessThanOrEqualTo(3)); // may backfill up to maxScheduledReminders
    });
  });
}
