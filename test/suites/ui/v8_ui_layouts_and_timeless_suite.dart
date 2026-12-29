import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/app.dart';
import 'package:quizradar/core/db/app_store.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/platform/secure_store.dart';
import 'package:quizradar/state/app_controller.dart';

class _MemSecrets extends SecureSecretStore {
  @override Future<String?> readMoodleToken() async => null;
  @override Future<void> writeMoodleToken(String t) async {}
  @override Future<void> clearMoodleToken() async {}
  @override Future<String?> readGmailAccessToken() async => null;
  @override Future<void> writeGmailAccessToken(String t) async {}
  @override Future<String?> readGmailRefreshToken() async => null;
  @override Future<void> writeGmailRefreshToken(String t) async {}
  @override Future<int?> readGmailExpiresAtEpoch() async => null;
  @override Future<void> writeGmailExpiresAtEpoch(int e) async {}
  @override Future<void> clearGmailTokens() async {}
  @override Future<String?> readGeminiApiKey() async => null;
  @override Future<void> writeGeminiApiKey(String k) async {}
  @override Future<void> clearGeminiApiKey() async {}
  @override Future<void> clearAll() async {}
}

Future<InMemoryStore> _seedV8Store({bool includeSlots = true}) async {
  final store = InMemoryStore();
  await store.setConfig('onboarding_done', '1');
  await store.saveCourses(const [
    Course(id: 'CSE241', name: 'Electronic Design Automation', colorHex: '#2563EB'),
    Course(id: 'CSE263', name: 'Machine Learning', colorHex: '#7C3AED'),
  ]);
  final now = DateTime.now();
  final todayIso = now.toIso8601String().substring(0, 10);
  final todayIdx = now.weekday == DateTime.sunday ? 0 : now.weekday;

  if (includeSlots) {
    await store.saveSlot(ScheduleSlot(
      id: 'slot_late',
      courseId: 'CSE241',
      dayIndex: todayIdx,
      startTime: '15:00',
      endTime: '16:30',
      room: 'C203',
      slotType: 'Lecture',
    ));
  }

  await store.upsertAssessments([
    Assessment(
      id: 'a_early',
      courseId: 'CSE241',
      courseName: 'Electronic Design Automation',
      title: 'Morning Quiz',
      type: AssessmentType.classQuiz,
      source: AssessmentSource.moodle,
      dateIso: todayIso,
      startTime: '09:30',
      room: 'Hall A',
    ),
    Assessment(
      id: 'a_deadline',
      courseId: 'CSE263',
      courseName: 'Machine Learning',
      title: 'Assignment 3: Backprop',
      type: AssessmentType.assignment,
      source: AssessmentSource.moodle,
      dateIso: todayIso,
      startTime: '23:59',
    ),
    Assessment(
      id: 'a_time_tba',
      courseId: 'CSE241',
      courseName: 'Electronic Design Automation',
      title: 'Oral Defense',
      type: AssessmentType.midtermExam,
      source: AssessmentSource.gmail,
      dateIso: todayIso,
      startTime: null,
    ),
    const Assessment(
      id: 'a_undated',
      courseId: 'CSE263',
      courseName: 'Machine Learning',
      title: 'Capstone Proposal',
      type: AssessmentType.assignment,
      source: AssessmentSource.moodle,
      dateIso: null,
    ),
  ]);

  await store.saveCustomEvent(CustomCalendarEvent(
    id: 'ev_all_day',
    title: 'Department Career Fair',
    dateIso: todayIso,
  ));

  return store;
}

void main() {
  testWidgets('v8 Desktop Schedule shows exams even with 0 weekly slots, keeps 23:59 in All-day band, never stretches to 24:00', (tester) async {
    tester.view.physicalSize = const Size(1366, 840);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await _seedV8Store(includeSlots: false);
    addTearDown(store.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          secureStoreProvider.overrideWithValue(_MemSecrets()),
        ],
        child: const MediaQuery(
          data: MediaQueryData(size: Size(1366, 840), disableAnimations: true),
          child: QuizRadarApp(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Radar isolates undated into Unscheduled (1) shelf, avoids dangling · —,
    // and renders native desktop sidebar Subjects + idle Observatory Companion.
    expect(find.text('Unscheduled (1)'), findsOneWidget);
    expect(find.textContaining('· —'), findsNothing);
    expect(find.textContaining('Due 23:59'), findsOneWidget);
    expect(find.textContaining('Time TBA'), findsAtLeastNWidgets(1));
    expect(find.text('Subjects'), findsOneWidget);
    expect(find.text("Today's classes"), findsOneWidget);

    // Switch to Schedule -> renders full grid + slim banner even with 0 weekly slots!
    await tester.tap(find.text('Schedule').first);
    await tester.pumpAndSettle();

    expect(find.text('No weekly classes added yet.'), findsOneWidget);
    expect(find.text('All-day'), findsOneWidget);
    expect(find.text('Assignment 3: Backprop'), findsOneWidget);
    expect(find.text('Due 23:59'), findsOneWidget);
    expect(find.text('Time TBA'), findsOneWidget);
    expect(find.text('Department Career Fair'), findsOneWidget);
    // 23:59 deadline must NOT stretch hourly grid to 24:00
    expect(find.text('24:00'), findsNothing);
  });

  testWidgets('v8 Mobile Schedule groups All-day & deadlines, merges Timeline chronologically, and eliminates Timed Exam / em-dash bugs', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await _seedV8Store(includeSlots: true);
    addTearDown(store.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          secureStoreProvider.overrideWithValue(_MemSecrets()),
        ],
        child: const MediaQuery(
          data: MediaQueryData(size: Size(390, 844), disableAnimations: true),
          child: QuizRadarApp(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Schedule').last);
    await tester.pumpAndSettle();

    expect(find.text('All-day & deadlines'), findsOneWidget);
    expect(find.text('Timeline'), findsOneWidget);
    expect(find.text('Due 23:59'), findsOneWidget);
    expect(find.text('Time TBA'), findsOneWidget);
    expect(find.text('All day'), findsOneWidget);
    expect(find.text('Personal'), findsOneWidget);
    expect(find.text('Timed Exam'), findsNothing);
    expect(find.text('— – —'), findsNothing);

    // Morning Quiz (09:30) renders ABOVE Afternoon Lecture (15:00) chronologically!
    final quizY = tester.getTopLeft(find.text('Morning Quiz')).dy;
    final lectureY = tester.getTopLeft(find.text('Electronic Design Automation').last).dy;
    expect(quizY, lessThan(lectureY));

    // Switch to mobile Grid and return to Timeline cleanly
    await tester.tap(find.byTooltip('Week grid'));
    await tester.pumpAndSettle();
    expect(find.text('Timeline'), findsOneWidget);
    await tester.tap(find.text('Timeline'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Week grid'), findsOneWidget);
  });

  testWidgets('v8 Desktop Settings renders unified 5-group taxonomy and Courses groups Assessments honestly', (tester) async {
    tester.view.physicalSize = const Size(1366, 840);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await _seedV8Store(includeSlots: true);
    addTearDown(store.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          secureStoreProvider.overrideWithValue(_MemSecrets()),
        ],
        child: const MediaQuery(
          data: MediaQueryData(size: Size(1366, 840), disableAnimations: true),
          child: QuizRadarApp(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Verify Courses -> Quick glance & grouped Assessments (Upcoming / Date TBA)
    await tester.tap(find.text('Courses').first);
    await tester.pumpAndSettle();
    expect(find.text('Quick glance'), findsOneWidget);
    expect(find.text('Course details'), findsOneWidget);

    await tester.tap(find.text('Machine Learning').first);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Assessments (').first);
    await tester.pumpAndSettle();
    expect(find.text('Upcoming'), findsOneWidget);
    expect(find.text('Date TBA'), findsWidgets);

    // Verify unified 5-group Settings taxonomy
    await tester.tap(find.text('Settings').first);
    await tester.pumpAndSettle();
    expect(find.text('Appearance & Semesters'), findsWidgets);
    expect(find.text('Connected Sources'), findsOneWidget);
    expect(find.text('Notifications & Sync'), findsOneWidget);
    expect(find.text('Privacy, Backups & Diagnostics'), findsOneWidget);
    expect(find.text('Timetable AI & Updates'), findsOneWidget);
  });
}
