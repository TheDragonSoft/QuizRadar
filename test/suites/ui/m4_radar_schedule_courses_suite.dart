import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/app.dart';
import 'package:quizradar/core/db/app_store.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/platform/secure_store.dart';
import 'package:quizradar/state/app_controller.dart';
import 'package:quizradar/theme/tokens.dart';
import 'package:quizradar/ui/courses/course_what_if_card.dart';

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
    await tester.scrollUntilVisible(
      find.text('No prep items yet.'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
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
}
