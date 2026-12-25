import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/core/db/app_store.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/core/plan/planner.dart';
import 'package:quizradar/state/app_controller.dart';

void main() {
  test('UC-04.3..04.9: manual CRUD, field override & reset, mark done/dismiss with Undo, checklist & notes', () async {
    final store = InMemoryStore();
    await store.upsertAssessments([
      const Assessment(
        id: 'm1',
        courseId: 'CS312',
        courseName: 'Software Engineering',
        title: 'Quiz 2',
        type: AssessmentType.classQuiz,
        source: AssessmentSource.moodle,
        dateIso: '2027-03-16',
        startTime: '09:00',
        room: 'B204',
      ),
    ]);
    await store.upsertEvidence([
      const AssessmentEvidence(
        id: 'ev_m1',
        assessmentId: 'm1',
        source: AssessmentSource.moodle,
        extractedDateIso: '2027-03-16',
        extractedTime: '09:00',
        extractedRoom: 'B204',
        observedAtIso: '2027-03-01T00:00:00Z',
      ),
    ]);

    final container = ProviderContainer(
      overrides: [localStoreProvider.overrideWithValue(store)],
    );
    addTearDown(container.dispose);

    await container.read(radarNotifierProvider.future);
    final radar = container.read(radarNotifierProvider.notifier);

    // UC-04.3 validation & creation
    await expectLater(
      radar.createManualAssessment(
        title: 'Quiz',
        type: AssessmentType.classQuiz,
        startTime: '10:00',
      ),
      throwsA(isA<FieldValidationException>()),
    );
    final manual = await radar.createManualAssessment(
      title: 'Manual Lab Check',
      type: AssessmentType.labAssessment,
      courseId: 'CS312',
      topics: ['Sockets', 'Threads'],
      notes: 'Bring laptop',
    );
    expect(manual.effectiveLifecycleState, AssessmentLifecycleState.undated);
    expect(container.read(radarNotifierProvider).requireValue.overrides[manual.id]?.userNotes, 'Bring laptop');

    // UC-04.4 edit synced assessment -> writes AssessmentOverride
    await radar.saveNotes('m1', 'Review Chapter 4');
    final edited = await radar.editAssessment(assessmentId: 'm1', room: 'Hall C');
    expect(edited.room, 'Hall C');
    final ov = container.read(radarNotifierProvider).requireValue.overrides['m1']!;
    expect(ov.hasOverride('room'), isTrue);
    expect(ov.userNotes, 'Review Chapter 4');

    // UC-04.5 reset overrides reverts room to B204 while preserving userNotes
    final reset = await radar.resetOverrides('m1');
    expect(reset.room, 'B204');
    expect(container.read(radarNotifierProvider).requireValue.overrides['m1']?.userNotes, 'Review Chapter 4');
    expect(container.read(radarNotifierProvider).requireValue.overrides['m1']?.overriddenFields, isEmpty);

    // UC-04.6 markSubmitted + Undo
    final snapDone = await radar.markSubmitted('m1');
    expect(
      container.read(radarNotifierProvider).requireValue.assessments.firstWhere((a) => a.id == 'm1').effectiveLifecycleState,
      AssessmentLifecycleState.submitted,
    );
    await radar.restoreAssessment(snapDone);
    expect(
      container.read(radarNotifierProvider).requireValue.assessments.firstWhere((a) => a.id == 'm1').effectiveLifecycleState,
      AssessmentLifecycleState.scheduled,
    );

    // UC-04.8 dismiss + Undo
    final snapDism = await radar.dismissAssessment('m1');
    expect(
      container.read(radarNotifierProvider).requireValue.assessments.firstWhere((a) => a.id == 'm1').effectiveLifecycleState,
      AssessmentLifecycleState.dismissed,
    );
    await radar.restoreAssessment(snapDism);
    expect(
      container.read(radarNotifierProvider).requireValue.assessments.firstWhere((a) => a.id == 'm1').effectiveLifecycleState,
      AssessmentLifecycleState.scheduled,
    );

    // UC-04.9 honest ReadinessSummary when 0 topics
    const emptyReadiness = ReadinessSummary(completedTopics: 0, totalTopics: 0);
    expect(emptyReadiness.percent, isNull);
    expect(emptyReadiness.hasItems, isFalse);
    expect(emptyReadiness.displayLabel, 'No prep items yet');
  });
}
