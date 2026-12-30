import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/app.dart';
import 'package:quizradar/core/db/app_store.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/core/plan/day_agenda_builder.dart';
import 'package:quizradar/core/plan/schedule_resolver.dart';
import 'package:quizradar/platform/secure_store.dart';
import 'package:quizradar/state/app_controller.dart';
import 'package:quizradar/theme/tokens.dart';
import 'package:quizradar/ui/courses/course_what_if_card.dart';
import 'package:quizradar/ui/schedule/custom_event_sheet.dart';
import 'package:quizradar/ui/schedule/mobile_schedule_timeline.dart';
import 'package:quizradar/ui/schedule/mobile_schedule_view.dart';
import 'package:quizradar/ui/schedule/slot_editor_sheet.dart';
import 'package:quizradar/ui/shared/observatory_ui.dart';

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

void main() {
  testWidgets('UC-04.1-04.9 & UC-08.4: Radar renders briefing, conflict resolution, and honest prep state', (tester) async {
    tester.view.physicalSize = const Size(1366, 840);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = InMemoryStore();
    addTearDown(store.close);
    await store.setConfig('onboarding_done', '1');
    await store.saveCourse(const Course(id: 'CSE241', name: 'Electronic Design Automation'));

    final tomorrow = DateTime.now().add(const Duration(days: 1)).toIso8601String().substring(0, 10);
    final dayAfter = DateTime.now().add(const Duration(days: 2)).toIso8601String().substring(0, 10);
    await store.upsertAssessments([
      Assessment(
        id: 'a_conflict',
        courseId: 'CSE241',
        courseName: 'Electronic Design Automation',
        title: 'Midterm Exam',
        type: AssessmentType.midtermExam,
        source: AssessmentSource.moodle,
        dateIso: tomorrow,
        startTime: '10:00',
        room: 'C203',
        lifecycleState: AssessmentLifecycleState.conflicted,
        confidence: ConfidenceTier.conflicted,
      ),
    ]);
    await store.upsertEvidence([
      AssessmentEvidence(
        id: 'ev1',
        assessmentId: 'a_conflict',
        source: AssessmentSource.moodle,
        externalId: 'm1',
        extractedDateIso: tomorrow,
        extractedTime: '10:00',
        extractedRoom: 'C203',
        snippet: 'Midterm Exam',
        observedAtIso: '2026-12-20T10:00:00Z',
        isConflicting: true,
      ),
      AssessmentEvidence(
        id: 'ev2',
        assessmentId: 'a_conflict',
        source: AssessmentSource.gmail,
        externalId: 'g1',
        extractedDateIso: dayAfter,
        extractedTime: '12:00',
        extractedRoom: 'Hall B',
        snippet: 'Midterm moved to Hall B',
        observedAtIso: '2026-12-21T10:00:00Z',
        isConflicting: true,
      ),
    ]);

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
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    // Tap conflicted assessment -> opens DetailInspector with side-by-side conflict resolution
    await tester.tap(find.text('Midterm Exam').first);
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('Choose Moodle'), findsOneWidget);
    expect(find.text('Choose Gmail'), findsOneWidget);

    // Resolve by picking Gmail evidence -> conflict clears & honest prep empty state is visible!
    await tester.tap(find.text('Choose Gmail'));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('Choose Gmail'), findsNothing);
    expect(find.textContaining('Hall B'), findsWidgets);
    expect(find.text('No prep items yet.'), findsOneWidget);
  });

  testWidgets('UC-01.6: Archived semester shows Read-Only banner and hides mutating controls', (tester) async {
    tester.view.physicalSize = const Size(1280, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = InMemoryStore();
    addTearDown(store.close);
    await store.setConfig('onboarding_done', '1');
    await store.saveSemester(const Semester(
      id: 'sem_old',
      name: 'Fall 2025',
      isActive: true,
      isArchived: true,
      createdAtIso: '2025-09-01T00:00:00Z',
    ));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          secureStoreProvider.overrideWithValue(_MemSecrets()),
        ],
        child: const MediaQuery(
          data: MediaQueryData(size: Size(1280, 820), disableAnimations: true),
          child: QuizRadarApp(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.textContaining('Viewing archived term'), findsOneWidget);
    expect(find.text('Add assessment'), findsNothing);
  });

  testWidgets('UC-02.10: CourseWhatIfCard reports unreachable and already-secured targets honestly', (tester) async {
    const course = Course(
      id: 'CSE241',
      name: 'EDA',
      syllabusWeights: [
        SyllabusWeight(id: 'w1', label: 'Midterm', weightPercent: 60),
        SyllabusWeight(id: 'w2', label: 'Final', weightPercent: 40),
      ],
    );
    const lowGrades = [
      GradeItem(id: 'g1', courseId: 'CSE241', name: 'Midterm', rawScore: 40, maxScore: 100),
    ];

    await tester.pumpWidget(
      MaterialApp(
        theme: buildObservatoryTheme(AppThemeMode.solarDawn),
        home: const Scaffold(
          body: CourseWhatIfCard(course: course, courseworkGrades: lowGrades),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 24 earned + 40 remaining = max 64% < 85% default target
    expect(find.textContaining('unreachable'), findsOneWidget);
    expect(find.textContaining('64.0%'), findsOneWidget);

    // Tap Pass (60%) -> needs 90.0% on remaining 40%
    await tester.tap(find.text('Pass (60%)'));
    await tester.pumpAndSettle();
    expect(find.textContaining('90.0%'), findsOneWidget);
  });

  testWidgets('v8.1 MobileScheduleTimeline renders past/live/upcoming states and live Solar-Coral Now rule with zero pending timers', (tester) async {
    final now = DateTime(2027, 3, 15, 11, 15);
    const schedule = ScheduleData(
      courses: [
        Course(id: 'CS101', name: 'Algorithms', colorHex: '#2563EB'),
        Course(id: 'CS102', name: 'Operating Systems', colorHex: '#059669'),
        Course(id: 'CS103', name: 'Computer Networks', colorHex: '#7C3AED'),
      ],
    );
    final items = <DayAgendaItem>[
      DayAgendaSession(const ResolvedClassSession(
        id: 's_past', courseId: 'CS101', courseName: 'Algorithms', colorHex: '#2563EB',
        dateIso: '2027-03-15', startTime: '08:30', endTime: '10:00', room: 'A101', slotType: 'Lecture',
      )),
      DayAgendaSession(const ResolvedClassSession(
        id: 's_live', courseId: 'CS102', courseName: 'Operating Systems', colorHex: '#059669',
        dateIso: '2027-03-15', startTime: '10:30', endTime: '12:00', room: 'B204', slotType: 'Lab',
      )),
      DayAgendaSession(const ResolvedClassSession(
        id: 's_up', courseId: 'CS103', courseName: 'Computer Networks', colorHex: '#7C3AED',
        dateIso: '2027-03-15', startTime: '13:00', endTime: '14:30', room: 'C302', slotType: 'Lecture',
      )),
    ];

    await tester.pumpWidget(
      MaterialApp(
        theme: buildObservatoryTheme(AppThemeMode.obsidianNight),
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: MobileScheduleTimeline(
              items: items,
              isToday: true,
              schedule: schedule,
              nowOverride: now,
              onTapSession: (_) {},
              onTapAssessment: (_) {},
              onTapCustomEvent: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Algorithms'), findsOneWidget);
    expect(find.text('Operating Systems'), findsOneWidget);
    expect(find.text('Computer Networks'), findsOneWidget);
    expect(find.text('Now'), findsOneWidget);
    expect(find.text('11:15'), findsOneWidget);

    // Unmount cleanly and verify zero pending timer leaks
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('v8.1 MobileScheduleView 7-day strip Semantics, Today jump chip, Timeline|Grid toggle, pull-to-refresh, and celestial empty state at 360x800', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final today = DateTime(2027, 3, 15, 10, 0);
    final tomorrow = DateTime(2027, 3, 16, 10, 0);
    final weekDays = [for (var i = 0; i < 7; i++) DateTime(2027, 3, 14 + i)];
    var refreshed = false;
    var switchedToGrid = false;
    var jumpedToday = false;

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: buildObservatoryTheme(AppThemeMode.solarDawn),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: Scaffold(
            body: MobileScheduleView(
              appState: const AppState(),
              selectedDate: tomorrow,
              weekDays: weekDays,
              weekParity: WeekParity.weekA,
              isReadOnly: false,
              nowOverride: today,
              onSelectDate: (_) {},
              onStepWeek: (_) {},
              onJumpToday: () => jumpedToday = true,
              onTapSession: (_) {},
              onTapAssessment: (_) {},
              onSetDate: (_) {},
              onTapCustomEvent: (_) {},
              onImportTimetable: () {},
              onAddSlot: () {},
              onSync: () {},
              onRefresh: () async => refreshed = true,
              onSwitchToGrid: () => switchedToGrid = true,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Celestial empty state + Today jump chip (since viewing tomorrow)
    expect(find.byType(ObservatoryEmptyState), findsOneWidget);
    expect(find.text('No weekly classes yet'), findsOneWidget);
    expect(find.text('Today'), findsOneWidget);

    // 7-day strip Semantics includes Today announcement
    expect(find.bySemanticsLabel(RegExp(r'Mon 15, Today')), findsOneWidget);

    // Tap Today jump chip
    await tester.tap(find.text('Today'));
    await tester.pumpAndSettle();
    expect(jumpedToday, isTrue);

    // Tap Grid segment of Timeline | Grid pill toggle
    await tester.tap(find.byTooltip('Week grid'));
    await tester.pumpAndSettle();
    expect(switchedToGrid, isTrue);

    // Trigger pull-to-refresh on empty day
    await tester.fling(find.byType(CustomScrollView), const Offset(0, 320), 1000);
    await tester.pumpAndSettle();
    expect(refreshed, isTrue);
  });

  testWidgets('v8.1 SlotEditor & CustomEventSheet open native time picker and clear optional times at 360x800', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = InMemoryStore();
    addTearDown(store.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          secureStoreProvider.overrideWithValue(_MemSecrets()),
        ],
        child: MaterialApp(
          theme: buildObservatoryTheme(AppThemeMode.obsidianNight),
          home: Builder(
            builder: (ctx) => Scaffold(
              body: Column(
                children: [
                  ElevatedButton(
                    onPressed: () => showSlotEditor(
                      ctx,
                      appState: const AppState(
                        courses: [Course(id: 'CS101', name: 'Algorithms')],
                      ),
                      onSave: (_, {newCourseName}) async {},
                    ),
                    child: const Text('Open Slot'),
                  ),
                  ElevatedButton(
                    onPressed: () => showCustomEventSheet(
                      ctx,
                      existing: const CustomCalendarEvent(
                        id: 'ev1',
                        title: 'Study Group',
                        dateIso: '2027-03-15',
                        startTime: '14:00',
                        endTime: '16:00',
                      ),
                    ),
                    child: const Text('Open Event'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 1. Open SlotEditor and tap Start time picker trigger
    await tester.tap(find.text('Open Slot'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Pick start time'));
    await tester.pumpAndSettle();
    expect(find.byType(TimePickerDialog), findsOneWidget);
    await tester.tap(find.text('Cancel').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    // 2. Open CustomEventSheet, clear optional Start time, and verify picker button appears
    await tester.tap(find.text('Open Event'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Clear start time'), findsOneWidget);
    await tester.tap(find.byTooltip('Clear start time'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Pick start time'), findsOneWidget);
    await tester.tap(find.byTooltip('Pick start time'));
    await tester.pumpAndSettle();
    expect(find.byType(TimePickerDialog), findsOneWidget);
  });
}
