import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/app.dart';
import 'package:quizradar/core/db/app_store.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/platform/secure_store.dart';
import 'package:quizradar/state/app_controller.dart';
import 'package:quizradar/ui/radar/radar_filter_bar.dart';
import 'package:quizradar/ui/radar/radar_grouping_helper.dart';
import 'package:quizradar/ui/radar/radar_mobile_body.dart';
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

    // Radar isolates undated into Unscheduled (1) shelf and avoids dangling · —
    expect(find.text('Unscheduled (1)'), findsOneWidget);
    expect(find.textContaining('· —'), findsNothing);
    expect(find.textContaining('Due 23:59'), findsOneWidget);
    expect(find.textContaining('Time TBA'), findsOneWidget);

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

  testWidgets('v8.1 Mobile Radar eliminates Hero/Card duplication, guards single-item state, removes Dismissible, and pins Filters', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = InMemoryStore();
    addTearDown(store.close);
    await store.setConfig('onboarding_done', '1');
    await store.saveCourses(const [
      Course(id: 'CSE241', name: 'Electronic Design Automation', colorHex: '#2563EB'),
      Course(id: 'CSE263', name: 'Machine Learning', colorHex: '#7C3AED'),
    ]);
    final now = DateTime.now();
    final d1 = now.add(const Duration(days: 1)).toIso8601String().substring(0, 10);
    final d3 = now.add(const Duration(days: 3)).toIso8601String().substring(0, 10);
    await store.upsertAssessments([
      Assessment(
        id: 'a_next', courseId: 'CSE241', courseName: 'Electronic Design Automation',
        title: 'Midterm Exam', type: AssessmentType.midtermExam, source: AssessmentSource.moodle,
        dateIso: d1, startTime: '10:00', room: 'C203',
      ),
      Assessment(
        id: 'a_second', courseId: 'CSE263', courseName: 'Machine Learning',
        title: 'Lab Quiz 4', type: AssessmentType.labAssessment, source: AssessmentSource.moodle,
        dateIso: d3, startTime: '14:00', room: 'Lab 2',
      ),
    ]);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          secureStoreProvider.overrideWithValue(_MemSecrets()),
        ],
        child: const MediaQuery(
          data: MediaQueryData(size: Size(360, 800), disableAnimations: true),
          child: QuizRadarApp(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Zero Hero/Card duplication: Midterm Exam appears exactly once (in Next-Up hero)
    expect(find.text('Midterm Exam'), findsOneWidget);
    expect(find.text('Lab Quiz 4'), findsOneWidget);
    // Zero horizontal Dismissible (edge-back safe)
    expect(find.byType(Dismissible), findsNothing);

    // Quick-complete toggle has >= 48x48dp hit target and marks done with Undo toast
    final toggleFinder = find.bySemanticsLabel('Mark Lab Quiz 4 done');
    expect(toggleFinder, findsOneWidget);
    final toggleSize = tester.getSize(toggleFinder);
    expect(toggleSize.width, greaterThanOrEqualTo(48));
    expect(toggleSize.height, greaterThanOrEqualTo(48));
    await tester.tap(toggleFinder);
    await tester.pumpAndSettle();
    expect(find.text('Undo'), findsOneWidget);

    // Pinned Filters button is visible immediately without scrolling and opens sheet
    final filtersBtn = find.byTooltip('Filters');
    expect(filtersBtn, findsOneWidget);
    await tester.tap(filtersBtn);
    await tester.pumpAndSettle();
    expect(find.text('Filter & group'), findsOneWidget);
  });

  testWidgets('v8.1 Mobile Radar single-item guard shows quiet footer instead of EmptyState', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = InMemoryStore();
    addTearDown(store.close);
    await store.setConfig('onboarding_done', '1');
    final d1 = DateTime.now().add(const Duration(days: 1)).toIso8601String().substring(0, 10);
    await store.upsertAssessments([
      Assessment(
        id: 'only_one', courseName: 'Signals & Systems',
        title: 'Only Upcoming Quiz', type: AssessmentType.classQuiz, source: AssessmentSource.manual,
        dateIso: d1, startTime: '09:00',
      ),
    ]);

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

    expect(find.text('Only Upcoming Quiz'), findsOneWidget);
    expect(find.text('All caught up after this.'), findsOneWidget);
    expect(find.byType(ObservatoryEmptyState), findsNothing);
  });

  testWidgets('v8.1 Mobile Radar renders ObservatoryEmptyState when empty and cold-load skeletons while syncing', (tester) async {
    final now = DateTime.now();
    final ctrl = TextEditingController();
    addTearDown(ctrl.dispose);

    Widget wrap(AppState state) => ProviderScope(
      child: MaterialApp(
        theme: ThemeData.light(),
        home: MediaQuery(
          data: const MediaQueryData(size: Size(360, 800), disableAnimations: true),
          child: Scaffold(
            body: MobileRadarBody(
              appState: state, now: now, nextUp: null, visible: const [],
              groups: const [], undated: const [], unseenChanges: const [],
              conflictCount: 0, hasConnected: false, isReadOnly: false,
              bucket: RadarTimeBucket.upcoming, typeFilter: RadarTypeFilter.all,
              courseFilter: null, groupBy: RadarGroupBy.date,
              searchOpen: false, searchCtrl: ctrl,
              onToggleSearch: () {}, onSearchChanged: (_) {}, onSelectBucket: (_) {},
              onToggleConflicts: () {}, onTypeChanged: (_) {}, onCourseChanged: (_) {},
              onGroupByChanged: (_) {}, onResetFilters: () {}, onSelectAssessment: (_) {},
              onSetDate: (_) {}, onSelectChange: (_) {}, onMarkAllSeen: () {},
              onToggleDone: (_) {}, onDismissOrRestore: (_) {}, onSync: () {},
              onOpenSettings: () {}, onImportTimetable: () {}, onAddAssessment: () {},
            ),
          ),
        ),
      ),
    );

    // Cold sync -> renders MobileNextUpHeroSkeleton + RadarListSkeleton
    await tester.pumpWidget(wrap(const AppState(isSyncing: true, currentSyncSource: 'moodle')));
    await tester.pump();
    expect(find.byType(MobileNextUpHeroSkeleton), findsOneWidget);
    expect(find.byType(RadarListSkeleton), findsOneWidget);

    // Empty idle -> renders ObservatoryEmptyState with radarClearSky emblem
    await tester.pumpWidget(wrap(const AppState(isSyncing: false)));
    await tester.pumpAndSettle();
    expect(find.byType(ObservatoryEmptyState), findsOneWidget);
  });

  testWidgets('v8.1 AssessmentFormSheet native pickers, 360x800 1.3x scale safety & PopScope dirty guard', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = InMemoryStore();
    addTearDown(store.close);
    await store.setConfig('onboarding_done', '1');

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          secureStoreProvider.overrideWithValue(_MemSecrets()),
        ],
        child: const MediaQuery(
          data: MediaQueryData(
            size: Size(360, 800),
            textScaler: TextScaler.linear(1.3),
            disableAnimations: true,
          ),
          child: QuizRadarApp(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Open Add assessment form
    await tester.tap(find.text('Add assessment').first);
    await tester.pumpAndSettle();
    expect(find.text('Save assessment'), findsOneWidget);
    expect(find.text('Today'), findsOneWidget);
    expect(find.text('Tomorrow'), findsOneWidget);
    expect(find.text('Next week'), findsOneWidget);
    expect(find.text('Start time'), findsOneWidget);
    expect(find.text('End time'), findsOneWidget);

    // Quick date chip sets date and Clear date button (>= 48dp) clears back to —
    await tester.tap(find.text('Tomorrow'));
    await tester.pumpAndSettle();
    final clearDate = find.byTooltip('Clear date');
    expect(clearDate, findsOneWidget);
    expect(tester.getSize(clearDate).height, greaterThanOrEqualTo(48));
    await tester.tap(clearDate);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Clear date'), findsNothing);

    // Untouched form closes cleanly without discard dialog
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Save assessment'), findsNothing);
    expect(find.text('Discard changes?'), findsNothing);

    // Re-open, type title (dirty), and Cancel triggers PopScope discard dialog
    await tester.tap(find.text('Add assessment').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Dirty Quiz');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsOneWidget);

    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.text('Save assessment'), findsNothing);
  });
}
