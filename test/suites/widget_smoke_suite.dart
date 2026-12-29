import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/app.dart';
import 'package:quizradar/core/db/app_store.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/platform/secure_store.dart';
import 'package:quizradar/state/app_controller.dart';
import 'package:quizradar/ui/settings/settings_background_card.dart';

class _FakeSecretStore extends SecureSecretStore {
  final _map = <String, String>{};
  @override
  Future<String?> readMoodleToken() async => _map['moodle'];
  @override
  Future<void> writeMoodleToken(String token) async => _map['moodle'] = token;
  @override
  Future<void> clearMoodleToken() async => _map.remove('moodle');
  @override
  Future<String?> readGmailAccessToken() async => _map['gmail'];
  @override
  Future<void> writeGmailAccessToken(String token) async => _map['gmail'] = token;
  @override
  Future<String?> readGmailRefreshToken() async => _map['gmail_ref'];
  @override
  Future<void> writeGmailRefreshToken(String token) async => _map['gmail_ref'] = token;
  @override
  Future<int?> readGmailExpiresAtEpoch() async =>
      _map['gmail_exp'] == null ? null : int.tryParse(_map['gmail_exp']!);
  @override
  Future<void> writeGmailExpiresAtEpoch(int epochSeconds) async =>
      _map['gmail_exp'] = epochSeconds.toString();
  @override
  Future<void> clearGmailTokens() async {
    _map.remove('gmail');
    _map.remove('gmail_ref');
    _map.remove('gmail_exp');
  }

  @override
  Future<String?> readGeminiApiKey() async => _map['gemini'];
  @override
  Future<void> writeGeminiApiKey(String key) async => _map['gemini'] = key;
  @override
  Future<void> clearGeminiApiKey() async => _map.remove('gemini');
  @override
  Future<void> clearAll() async => _map.clear();
}

void main() {
  testWidgets('QuizRadar v6 boots cleanly, completes onboarding, and switches celestial themes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = InMemoryStore();
    addTearDown(store.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          secureStoreProvider.overrideWithValue(_FakeSecretStore()),
        ],
        child: const MediaQuery(
          data: MediaQueryData(size: Size(1280, 800), disableAnimations: true),
          child: QuizRadarApp(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Name your current term'), findsOneWidget);

    await tester.tap(find.text('Skip for now'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Radar'), findsWidgets);
    expect(find.text('No assessments tracked yet'), findsOneWidget);

    // Navigate to Schedule, Courses, Settings
    await tester.tap(find.text('Schedule'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(
      find.textContaining('Week A').evaluate().isNotEmpty ||
          find.textContaining('Week B').evaluate().isNotEmpty,
      isTrue,
    );

    await tester.tap(find.text('Courses'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Add first course'), findsOneWidget);

    await tester.tap(find.text('Settings'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Appearance'), findsWidgets);

    // Switch between Solar Dawn and Obsidian Night
    await tester.tap(find.text(AppThemeMode.solarDawn.label));
    await tester.pump(const Duration(milliseconds: 150));
    await tester.tap(find.text(AppThemeMode.obsidianNight.label));
    await tester.pump(const Duration(milliseconds: 150));
  });

  testWidgets('360x800 Android mobile renders all 4 tabs with zero RenderFlex overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = InMemoryStore();
    await store.setConfig('onboarding_done', '1');
    await store.saveCourse(
      const Course(
        id: 'CSE241',
        name: 'Electronic Design Automation',
        aliases: ['CSE452'],
      ),
    );
    await store.upsertAssessments([
      Assessment(
        id: 'a1',
        courseId: 'CSE241',
        courseName: 'Electronic Design Automation',
        title: 'Makeup Quiz 1',
        type: AssessmentType.classQuiz,
        source: AssessmentSource.moodle,
        dateIso: DateTime.now().add(const Duration(days: 1)).toIso8601String().substring(0, 10),
        startTime: '13:00',
        room: 'C203',
        submissionStatus: SubmissionStatus.notSubmitted,
      ),
    ]);
    await store.upsertGradeItems(const [
      GradeItem(
        id: 'g1',
        courseId: 'CSE241',
        name: 'Lab 6',
        rawScore: 5,
        maxScore: 10,
        feedback: 'Please run ISE locally.',
      ),
      GradeItem(
        id: 'g2',
        courseId: 'CSE241',
        name: 'Lecture Attendance',
        isAttendance: true,
        percentage: 66.7,
      ),
    ]);
    await store.addChangeEvents(const [
      ChangeEvent(
        id: 'c1',
        kind: ChangeKind.gradeChanged,
        courseId: 'CSE241',
        title: 'Lab 6',
        summary: '0 / 10 → 5 / 10',
        detectedAtIso: '2026-12-23T08:30:00Z',
      ),
    ]);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          secureStoreProvider.overrideWithValue(_FakeSecretStore()),
        ],
        child: const MediaQuery(
          data: MediaQueryData(size: Size(360, 800), disableAnimations: true),
          child: QuizRadarApp(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Makeup Quiz 1'), findsWidgets);
    // Activity bell opens the What Changed sheet cleanly without crowding Radar
    await tester.tap(find.byTooltip('What changed'));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('What changed (1)'), findsOneWidget);
    Navigator.of(tester.element(find.text('What changed (1)'))).pop();
    await tester.pump(const Duration(milliseconds: 200));

    for (final tab in ['Schedule', 'Courses', 'Settings', 'Radar']) {
      await tester.tap(find.text(tab).last);
      await tester.pump(const Duration(milliseconds: 200));
    }
  });

  testWidgets('960px desktop with inspector open and overlapping/evening schedule slots has zero overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(960, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = InMemoryStore();
    await store.setConfig('onboarding_done', '1');
    await store.saveCourse(const Course(id: 'CSE241', name: 'EDA'));
    await store.saveCourse(const Course(id: 'CSE262', name: 'OS', colorHex: '#059669'));
    await store.saveSlot(
      const ScheduleSlot(
        id: 's1',
        courseId: 'CSE241',
        dayIndex: 1,
        startTime: '06:30',
        endTime: '07:15',
        room: 'C101',
      ),
    );
    await store.saveSlot(
      const ScheduleSlot(
        id: 's2',
        courseId: 'CSE262',
        dayIndex: 1,
        startTime: '06:45',
        endTime: '08:00',
        room: 'B202',
      ),
    );
    await store.saveSlot(
      const ScheduleSlot(
        id: 's3',
        courseId: 'CSE241',
        dayIndex: 1,
        startTime: '19:30',
        endTime: '21:00',
        room: 'Lab 2',
      ),
    );
    await store.saveSlot(
      const ScheduleSlot(
        id: 's_bad',
        courseId: 'CSE262',
        dayIndex: 1,
        startTime: 'bad',
        endTime: 'time',
      ),
    );
    await store.upsertAssessments([
      Assessment(
        id: 'a1',
        courseId: 'CSE241',
        courseName: 'EDA',
        title: 'Makeup Quiz 1',
        type: AssessmentType.classQuiz,
        source: AssessmentSource.moodle,
        dateIso: DateTime.now().add(const Duration(days: 1)).toIso8601String().substring(0, 10),
        startTime: '13:00',
        room: 'C203',
      ),
    ]);
    await store.addChangeEvents([
      ChangeEvent(
        id: 'c_long',
        kind: ChangeKind.professorEmail,
        courseId: 'CSE241',
        title: 'Long professor update',
        summary: 'Detailed instructions',
        detail: List.filled(40, 'Long paragraph of syllabus details.').join(' '),
        detectedAtIso: '2026-12-23T08:30:00Z',
      ),
    ]);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          secureStoreProvider.overrideWithValue(_FakeSecretStore()),
        ],
        child: const MediaQuery(
          data: MediaQueryData(
            size: Size(960, 800),
            disableAnimations: true,
            textScaler: TextScaler.linear(1.35),
          ),
          child: QuizRadarApp(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    // Open desktop ChangeInspector with long body at 960px via the Briefing bar triage pill
    await tester.tap(find.text('1 update'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.textContaining('Long professor update'), findsOneWidget);

    // Switch to Schedule while inspector stays open at 960px
    await tester.tap(find.text('Schedule').first);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('06:00'), findsOneWidget);
    expect(find.text('21:00'), findsOneWidget);
  });

  testWidgets('Android tablet (768x1024 portrait) uses NavigationRail and split Courses with zero overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(768, 1024);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = InMemoryStore();
    addTearDown(store.close);
    await store.setConfig('onboarding_done', '1');
    await store.saveCourse(
      const Course(id: 'CSE252', name: 'Embedded Systems Design'),
    );
    await store.saveCourse(
      const Course(id: 'CSE263', name: 'Machine Learning', colorHex: '#059669'),
    );
    await store.upsertAssessments([
      Assessment(
        id: 'a1',
        courseId: 'CSE252',
        courseName: 'Embedded Systems Design',
        title: 'Final Lab Exam',
        type: AssessmentType.classQuiz,
        source: AssessmentSource.moodle,
        dateIso: DateTime.now()
            .add(const Duration(days: 1))
            .toIso8601String()
            .substring(0, 10),
        startTime: '11:00',
        room: 'D203 O',
      ),
    ]);
    await store.upsertGradeItems(const [
      GradeItem(
        id: 'g1',
        courseId: 'CSE252',
        name: 'Assignment 1',
        rawScore: 9.5,
        maxScore: 10,
      ),
    ]);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          secureStoreProvider.overrideWithValue(_FakeSecretStore()),
        ],
        child: const MediaQuery(
          data: MediaQueryData(size: Size(768, 1024), disableAnimations: true),
          child: QuizRadarApp(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    // Tablet uses NavigationRail instead of phone bottom NavigationBar
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);

    // Courses renders Master-Detail split pane cleanly at 768px portrait
    await tester.tap(find.text('Courses'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Embedded Systems Design'), findsWidgets);
    expect(find.text('Overview'), findsOneWidget);

    // Schedule and Settings also render cleanly
    await tester.tap(find.text('Schedule'));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.text('Settings'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Appearance'), findsWidgets);
  });

  testWidgets('1440x900 desktop opens Ctrl+K command palette, filters, and jumps to course', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = InMemoryStore();
    addTearDown(store.close);
    await store.setConfig('onboarding_done', '1');
    await store.saveCourse(
      const Course(id: 'CSE241', name: 'Electronic Design Automation'),
    );
    await store.saveCourse(
      const Course(id: 'CSE263', name: 'Machine Learning and Pattern Recognition'),
    );
    await store.upsertAssessments([
      Assessment(
        id: 'a1',
        courseId: 'CSE241',
        courseName: 'Electronic Design Automation',
        title: 'Final Lab',
        type: AssessmentType.classQuiz,
        source: AssessmentSource.moodle,
        dateIso: DateTime.now()
            .add(const Duration(days: 1))
            .toIso8601String()
            .substring(0, 10),
        startTime: '14:00',
        room: 'D202 O',
      ),
    ]);
    await store.addChangeEvents(const [
      ChangeEvent(
        id: 'c1',
        kind: ChangeKind.gradeAdded,
        courseId: 'CSE241',
        title: 'Lab 6 graded',
        summary: '9 / 10',
        detectedAtIso: '2026-12-23T10:00:00Z',
      ),
    ]);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          secureStoreProvider.overrideWithValue(_FakeSecretStore()),
        ],
        child: const MediaQuery(
          data: MediaQueryData(size: Size(1440, 900), disableAnimations: true),
          child: QuizRadarApp(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    // Desktop rail shows Ctrl+K trigger; tapping opens command palette
    expect(find.text('Ctrl+K'), findsOneWidget);
    await tester.tap(find.text('Jump to…'));
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Jump to course, assessment, or action…'), findsOneWidget);

    // Filter for Machine Learning and select it -> jumps straight to Courses detail
    await tester.enterText(
      find.byType(TextField).last,
      'Machine Learning',
    );
    await tester.pump(const Duration(milliseconds: 150));
    await tester.tap(find.text('Machine Learning and Pattern Recognition').last);
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Machine Learning and Pattern Recognition'), findsWidgets);

    // Verify sticky category sidebar desktop Settings renders cleanly at 1440x900
    await tester.tap(find.text('Settings').first);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Appearance'), findsWidgets);
    await tester.tap(find.text('Notifications & Sync'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('15 min'), findsOneWidget);
    await tester.tap(find.text('Timetable AI & Updates'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Timetable AI import'), findsOneWidget);
  });

  testWidgets('Interactive Schedule slot editor validates, edits, deletes, and undoes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = InMemoryStore();
    addTearDown(store.close);
    await store.setConfig('onboarding_done', '1');
    await store.saveCourse(
      const Course(
        id: 'CSE252',
        name: 'Embedded Systems Design',
        colorHex: '#7C3AED',
      ),
    );
    await store.saveSlot(
      const ScheduleSlot(
        id: 'slot-1',
        courseId: 'CSE252',
        dayIndex: 1,
        startTime: '09:00',
        endTime: '10:30',
        room: 'D203 O',
        slotType: 'Lecture',
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          secureStoreProvider.overrideWithValue(_FakeSecretStore()),
        ],
        child: const MediaQuery(
          data: MediaQueryData(size: Size(1280, 800), disableAnimations: true),
          child: QuizRadarApp(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    await tester.tap(find.text('Schedule').first);
    await tester.pump(const Duration(milliseconds: 200));

    // Tap the rendered class card -> opens ScheduleExceptionSheet -> choose Edit weekly slot.
    await tester.tap(find.text('Embedded Systems Design').last);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.ensureVisible(find.text('Edit weekly slot'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('Edit weekly slot'));
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Edit class'), findsOneWidget);

    // Trigger inline validation: end time <= start time.
    await tester.enterText(find.widgetWithText(TextFormField, '10:30'), '08:00');
    await tester.tap(find.text('Save changes'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('End time must be after start time.'), findsOneWidget);

    // Fix end time and update room, then save.
    await tester.enterText(find.widgetWithText(TextFormField, '08:00'), '11:00');
    await tester.enterText(find.widgetWithText(TextFormField, 'D203 O'), 'C305');
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();

    expect(find.textContaining('09:00–11:00'), findsWidgets);
    expect(find.textContaining('C305'), findsWidgets);

    // Re-open and delete -> immediate Undo SnackBar -> Undo restores slot.
    await tester.tap(find.text('Embedded Systems Design').last);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.ensureVisible(find.text('Edit weekly slot'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('Edit weekly slot'));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.ensureVisible(find.text('Delete class'));
    await tester.tap(find.text('Delete class'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.textContaining('Deleted Embedded Systems Design'), findsOneWidget);
    expect(find.textContaining('09:00–11:00'), findsNothing);

    await tester.tap(find.text('Undo'));
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.textContaining('09:00–11:00'), findsOneWidget);
  });

  testWidgets('360x800 mobile slot bottom sheet + keyboard inset + Windows SettingsBackgroundCard', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = InMemoryStore();
    addTearDown(store.close);
    await store.setConfig('onboarding_done', '1');
    await store.saveCourse(
      const Course(id: 'CSE252', name: 'Embedded Systems Design', colorHex: '#7C3AED'),
    );
    final todayIdx =
        DateTime.now().weekday == DateTime.sunday ? 0 : DateTime.now().weekday;
    await store.saveSlot(
      ScheduleSlot(
        id: 's1',
        courseId: 'CSE252',
        dayIndex: todayIdx,
        startTime: '08:00',
        endTime: '09:30',
        room: 'D203 O',
        slotType: 'Workshop',
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          secureStoreProvider.overrideWithValue(_FakeSecretStore()),
        ],
        child: const MediaQuery(
          data: MediaQueryData(
            size: Size(360, 800),
            disableAnimations: true,
          ),
          child: QuizRadarApp(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Schedule').last);
    await tester.pumpAndSettle();

    // Tapping the inline class card opens the Exception sheet -> Edit weekly slot opens Edit class!
    await tester.ensureVisible(find.text('Embedded Systems Design').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Embedded Systems Design').first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Edit weekly slot'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit weekly slot'));
    await tester.pumpAndSettle();
    expect(find.text('Edit class'), findsOneWidget);
    // Custom slotType ('Workshop') is preserved cleanly in the dropdown!
    expect(find.text('Workshop'), findsWidgets);
    await tester.ensureVisible(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    // Verify Windows tray toggle + honest copy via injectable isWindowsOverride
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          secureStoreProvider.overrideWithValue(_FakeSecretStore()),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: Padding(
              padding: EdgeInsets.all(16),
              child: SettingsBackgroundCard(isWindowsOverride: true),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Automatic sync & tray'), findsOneWidget);
    expect(find.text('Keep running in system tray'), findsOneWidget);
    expect(
      find.textContaining('hides QuizRadar to the system tray'),
      findsOneWidget,
    );
  });
}
