import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/core/db/in_memory_store.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/platform/notifications.dart';
import 'package:quizradar/platform/secure_store.dart';
import 'package:quizradar/state/app_controller.dart';
import 'package:timezone/timezone.dart' as tz;

class _CountingStore extends InMemoryStore {
  int readCalls = 0;

  void resetCounts() => readCalls = 0;

  @override Future<String?> getConfig(String key) { readCalls++; return super.getConfig(key); }
  @override Future<List<Semester>> loadSemesters() { readCalls++; return super.loadSemesters(); }
  @override Future<List<Course>> loadCourses({String? semesterId}) { readCalls++; return super.loadCourses(semesterId: semesterId); }
  @override Future<List<ScheduleSlot>> loadSlots({String? semesterId}) { readCalls++; return super.loadSlots(semesterId: semesterId); }
  @override Future<List<ScheduleException>> loadScheduleExceptions({String? slotId}) { readCalls++; return super.loadScheduleExceptions(slotId: slotId); }
  @override Future<List<Assessment>> loadAssessments({String? semesterId}) { readCalls++; return super.loadAssessments(semesterId: semesterId); }
  @override Future<List<AssessmentEvidence>> loadEvidence({String? assessmentId}) { readCalls++; return super.loadEvidence(assessmentId: assessmentId); }
  @override Future<Map<String, AssessmentOverride>> loadOverrides() { readCalls++; return super.loadOverrides(); }
  @override Future<List<ChecklistItem>> loadChecklistItems({String? assessmentId}) { readCalls++; return super.loadChecklistItems(assessmentId: assessmentId); }
  @override Future<List<GradeItem>> loadGradeItems({String? semesterId}) { readCalls++; return super.loadGradeItems(semesterId: semesterId); }
  @override Future<List<ForumPost>> loadForumPosts({String? semesterId}) { readCalls++; return super.loadForumPosts(semesterId: semesterId); }
  @override Future<List<ChangeEvent>> loadChangeEvents({int limit = 200}) { readCalls++; return super.loadChangeEvents(limit: limit); }
  @override Future<Set<String>> loadCompletedTopics() { readCalls++; return super.loadCompletedTopics(); }
  @override Future<List<CustomCalendarEvent>> loadCustomEvents() { readCalls++; return super.loadCustomEvents(); }
  @override Future<List<SyncRun>> loadSyncRuns({String? source, int limit = 50}) { readCalls++; return super.loadSyncRuns(source: source, limit: limit); }
}

class _CountingSecureStorage extends FlutterSecureStorage {
  _CountingSecureStorage({this.readDelay = Duration.zero}) : super();
  final Duration readDelay;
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
    if (readDelay > Duration.zero) await Future<void>.delayed(readDelay);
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

class _CountingNotificationsPlugin extends Fake implements FlutterLocalNotificationsPlugin {
  int cancelCalls = 0;
  int scheduleCalls = 0;

  @override
  Future<bool?> initialize({
    required InitializationSettings settings,
    DidReceiveNotificationResponseCallback? onDidReceiveNotificationResponse,
    DidReceiveBackgroundNotificationResponseCallback? onDidReceiveBackgroundNotificationResponse,
  }) async => true;

  @override
  Future<void> cancel({required int id, String? tag}) async => cancelCalls++;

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
  }) async => scheduleCalls++;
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

  group('State patching, cached schedule, secret cache & diffed notifications', () {
    test('Cached AppState.schedule identity persists across unrelated mutations & togglePin uses 0 DB reads', () async {
      final store = _CountingStore();
      await store.saveSemester(const Semester(id: 'sem_1', name: 'Spring 2027', isActive: true));
      await store.switchActiveSemester('sem_1');
      final courses = List.generate(12, (i) => Course(id: 'CS${100 + i}', name: 'Course $i', semesterId: 'sem_1'));
      await store.saveCourses(courses);
      final assessments = List.generate(40, (i) => Assessment(
        id: 'a_$i', semesterId: 'sem_1', courseId: courses[i % 12].id, courseName: courses[i % 12].name,
        title: 'Quiz $i', type: AssessmentType.classQuiz, source: AssessmentSource.moodle,
        dateIso: '2027-04-${(1 + (i % 28)).toString().padLeft(2, '0')}', startTime: '10:00',
      ));
      await store.upsertAssessments(assessments);
      await store.setConfig('onboarding_done', 'true');
      store.resetCounts();

      final container = ProviderContainer(overrides: [
        localStoreProvider.overrideWithValue(store),
        secureStoreProvider.overrideWithValue(SecureSecretStore(_CountingSecureStorage())),
        notificationServiceProvider.overrideWithValue(_NoopNotifications()),
      ]);
      addTearDown(container.dispose);

      final initial = await container.read(appControllerProvider.future);
      expect(identical(initial.schedule, initial.schedule), isTrue);

      store.resetCounts();
      await container.read(radarNotifierProvider.notifier).togglePin(assessments.first.id);
      expect(store.readCalls, 0);

      final afterPin = container.read(appControllerProvider).requireValue;
      expect(afterPin.assessments.firstWhere((a) => a.id == assessments.first.id).isPinned, isTrue);
      expect(identical(afterPin.schedule, initial.schedule), isTrue);
    });

    test('In-memory patching avoids reload storms across RadarNotifier and CoursesNotifier mutations', () async {
      final store = _CountingStore();
      await store.saveSemester(const Semester(id: 'sem_1', name: 'Spring 2027', isActive: true));
      await store.switchActiveSemester('sem_1');
      await store.saveCourse(const Course(id: 'CS101', name: 'Algorithms', semesterId: 'sem_1'));
      await store.saveSlot(const ScheduleSlot(id: 'sl_1', courseId: 'CS101', dayIndex: 1, startTime: '09:00', endTime: '10:30'));
      await store.upsertAssessments([
        const Assessment(
          id: 'a_1', semesterId: 'sem_1', courseId: 'CS101', courseName: 'Algorithms',
          title: 'Quiz 1', type: AssessmentType.classQuiz, source: AssessmentSource.moodle,
          dateIso: '2027-04-10', startTime: '10:00',
        ),
      ]);

      final container = ProviderContainer(overrides: [
        localStoreProvider.overrideWithValue(store),
        secureStoreProvider.overrideWithValue(SecureSecretStore(_CountingSecureStorage())),
        notificationServiceProvider.overrideWithValue(_NoopNotifications()),
      ]);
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
      await radar.saveOverride(const AssessmentOverride(
        assessmentId: 'a_1', userNotes: 'Updated note', updatedAtIso: '2027-04-01T10:00:00Z',
      ));
      await radar.saveCustomEvent(const CustomCalendarEvent(id: 'ev_1', title: 'Study Group', dateIso: '2027-04-09'));
      await radar.deleteCustomEvent('ev_1');

      await courses.editCourse(courseId: 'CS101', name: 'Algorithms & Data Structures');
      await courses.saveCourse(const Course(id: 'CS202', name: 'Operating Systems', semesterId: 'sem_1'));
      await courses.saveSlot(const ScheduleSlot(id: 'sl_2', courseId: 'CS202', dayIndex: 2, startTime: '11:00', endTime: '12:30'));
      await courses.saveException(const ScheduleException(id: 'ex_1', slotId: 'sl_2', dateIso: '2027-04-06', kind: ScheduleExceptionKind.cancelled));
      await courses.deleteException('ex_1');
      await courses.deleteSlot('sl_2');

      expect(store.readCalls, 0);
      final finalState = container.read(appControllerProvider).requireValue;
      expect(finalState.courses.map((c) => c.id), containsAll(['CS101', 'CS202']));
      expect(finalState.courses.firstWhere((c) => c.id == 'CS101').name, 'Algorithms & Data Structures');
      expect(finalState.overrides['a_1']?.userNotes, 'Updated note');
      expect(finalState.assessments.first.room, 'Hall B');
    });

    test('SecureSecretStore write-through cache reduces 20 reads to 4 IPCs, coalesces concurrent reads, and invalidates on write/clear', () async {
      final fakeStorage = _CountingSecureStorage(readDelay: const Duration(milliseconds: 5));
      final secrets = SecureSecretStore(fakeStorage);

      // Concurrent reads for the same key coalesce into 1 OS IPC
      final concurrent = await Future.wait([
        secrets.readMoodleToken(),
        secrets.readMoodleToken(),
        secrets.readMoodleToken(),
      ]);
      expect(concurrent, ['tok_moodle', 'tok_moodle', 'tok_moodle']);
      expect(fakeStorage.readIpcCount, 1);

      for (var i = 0; i < 5; i++) {
        expect(await secrets.readMoodleToken(), 'tok_moodle');
        expect(await secrets.readGmailAccessToken(), 'tok_gmail');
        expect(await secrets.readGmailRefreshToken(), 'tok_refresh');
        expect(await secrets.readGeminiApiKey(), 'tok_gemini');
      }
      expect(fakeStorage.readIpcCount, 4);

      // Write-through update, clear invalidation, and null-miss caching
      await secrets.writeMoodleToken('tok_moodle_v2');
      expect(await secrets.readMoodleToken(), 'tok_moodle_v2');
      await secrets.clearMoodleToken();
      expect(await secrets.readMoodleToken(), isNull);
      expect(fakeStorage.readIpcCount, 4);

      expect(await secrets.readGmailExpiresAtEpoch(), isNull);
      expect(await secrets.readGmailExpiresAtEpoch(), isNull);
      expect(fakeStorage.readIpcCount, 5);

      await secrets.clearAll();
      expect(await secrets.readGeminiApiKey(), isNull);
      expect(fakeStorage.readIpcCount, 6);
    });

    test('NotificationService per-ID diffing issues 0 IPCs when unchanged and minimal IPCs on single-item delta', () async {
      final plugin = _CountingNotificationsPlugin();
      final svc = NotificationService(plugin: plugin);
      final courses = List.generate(6, (i) => Course(id: 'CS$i', name: 'Course $i'));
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

      final firstCount = await svc.syncExamReminders(
        upcoming, enabled: true, nowLocal: nowLocal,
        config: const QuietHoursConfig(enabled: false), courses: courses,
      );
      expect(firstCount, 24);

      // Unchanged re-sync: 0 IPCs
      plugin.cancelCalls = 0;
      plugin.scheduleCalls = 0;
      final secondCount = await svc.syncExamReminders(
        upcoming, enabled: true, nowLocal: nowLocal,
        config: const QuietHoursConfig(enabled: false), courses: courses,
      );
      expect(secondCount, firstCount);
      expect(plugin.cancelCalls + plugin.scheduleCalls, 0);

      // Single-item edit: 0 cancels, only 3 schedules for rem_0
      final modified = [upcoming.first.copyWith(room: 'Hall Z'), ...upcoming.skip(1)];
      plugin.cancelCalls = 0;
      plugin.scheduleCalls = 0;
      await svc.syncExamReminders(
        modified, enabled: true, nowLocal: nowLocal,
        config: const QuietHoursConfig(enabled: false), courses: courses,
      );
      expect(plugin.cancelCalls, 0);
      expect(plugin.scheduleCalls, 3);

      // Single-item removal: cancels only rem_0's 3 reminders (and backfills up to 3)
      plugin.cancelCalls = 0;
      plugin.scheduleCalls = 0;
      await svc.syncExamReminders(
        modified.skip(1).toList(), enabled: true, nowLocal: nowLocal,
        config: const QuietHoursConfig(enabled: false), courses: courses,
      );
      expect(plugin.cancelCalls, 3);
      expect(plugin.scheduleCalls, lessThanOrEqualTo(3));
    });
  });
}
