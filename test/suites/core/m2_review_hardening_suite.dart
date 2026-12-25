import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/core/db/app_store.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/core/parse/announcement_parser.dart';
import 'package:quizradar/core/plan/planner.dart';
import 'package:quizradar/state/app_controller.dart';

void main() {
  test('Partial user override does NOT suppress conflict on non-overridden fields', () {
    const engine = ReconciliationEngine();
    const existing = Assessment(
      id: 'm1', courseId: 'CS312', title: 'Quiz 2',
      type: AssessmentType.classQuiz, source: AssessmentSource.moodle,
      dateIso: '2027-03-16', room: 'Hall C',
    );
    const ev1 = AssessmentEvidence(
      id: 'ev1', assessmentId: 'm1', source: AssessmentSource.moodle,
      extractedDateIso: '2027-03-16', extractedRoom: 'B204',
      observedAtIso: '2027-03-01T10:00:00Z',
    );
    // User overrode ONLY room at T2; older/same-time sync disagrees on BOTH room and dateIso
    final overrides = {
      'm1': const AssessmentOverride(
        assessmentId: 'm1', overriddenFields: {'room': 'Hall C'},
        updatedAtIso: '2027-03-05T10:00:00Z',
      ),
    };
    const inc = Assessment(
      id: 'g1', courseId: 'CS312', title: 'Quiz 2',
      type: AssessmentType.classQuiz, source: AssessmentSource.gmail,
      dateIso: '2027-03-18', room: 'B204',
    );
    const incEv = AssessmentEvidence(
      id: 'ev2', assessmentId: 'g1', source: AssessmentSource.gmail,
      extractedDateIso: '2027-03-18', extractedRoom: 'B204',
      observedAtIso: '2027-03-04T10:00:00Z',
    );

    final res = engine.reconcile(
      candidate: inc, incomingEvidence: incEv,
      existingAssessments: const [existing], existingEvidence: const [ev1],
      overrides: overrides, splitExclusions: const {},
      nowUtc: DateTime.utc(2027, 3, 6),
    );
    expect(res.conflictDetected, isTrue);
    expect(res.assessment.lifecycleState, AssessmentLifecycleState.conflicted);
    expect(res.changeEvent?.summary, contains('Thu Mar 18'));
  });

  test('resetOverrides clears null room/startTime and updates lifecycleState; editAssessment validates; markSubmitted(false) reactivates', () async {
    final store = InMemoryStore();
    await store.upsertAssessments([
      const Assessment(
        id: 'm1', courseId: 'CS312', title: 'Quiz 2',
        type: AssessmentType.classQuiz, source: AssessmentSource.moodle,
        dateIso: '2027-03-16', submissionStatus: SubmissionStatus.submitted,
        lifecycleState: AssessmentLifecycleState.submitted,
      ),
    ]);
    await store.upsertEvidence([
      const AssessmentEvidence(
        id: 'ev1', assessmentId: 'm1', source: AssessmentSource.moodle,
        extractedDateIso: null, extractedTime: null, extractedRoom: null,
        observedAtIso: '2027-03-01T00:00:00Z',
      ),
    ]);

    final container = ProviderContainer(
      overrides: [localStoreProvider.overrideWithValue(store)],
    );
    addTearDown(container.dispose);

    await container.read(radarNotifierProvider.future);
    final radar = container.read(radarNotifierProvider.notifier);

    // editAssessment rejects empty title
    await expectLater(
      radar.editAssessment(assessmentId: 'm1', title: ' '),
      throwsA(isA<FieldValidationException>()),
    );

    // Unmark submitted -> resets submissionStatus so it becomes active again
    await radar.markSubmitted('m1', submitted: false);
    final active = container.read(radarNotifierProvider).requireValue.assessments.single;
    expect(active.submissionStatus, SubmissionStatus.notSubmitted);
    expect(active.lifecycleState, AssessmentLifecycleState.scheduled);

    // Add room + startTime override, then reset back to null source evidence
    await radar.editAssessment(assessmentId: 'm1', startTime: '10:00', room: 'Hall 3');
    final reset = await radar.resetOverrides('m1');
    expect(reset.startTime, isNull);
    expect(reset.room, isNull);
  });

  test('ConflictDetector honors WeekParity, rescheduled/extraSession, non-null overlapMinutes, >48h span copy, and no duplicate titles', () {
    const detector = ConflictDetector();
    final ref = DateTime(2027, 3, 1);
    const courses = [
      Course(id: 'CS 312', name: 'Software Engineering'),
      Course(id: 'CS320', name: 'Databases'),
      Course(id: 'CS304', name: 'Operating Systems'),
    ];

    // 3 chained exams spanning 96h -> honest span copy (not "within 48 hours")
    const chained = [
      Assessment(id: 'a1', courseId: 'CS312', title: 'Quiz 1', type: AssessmentType.classQuiz, source: AssessmentSource.moodle, dateIso: '2027-03-08', startTime: '09:00'),
      Assessment(id: 'a2', courseId: 'CS312', title: 'Quiz 2', type: AssessmentType.classQuiz, source: AssessmentSource.moodle, dateIso: '2027-03-10', startTime: '09:00'),
      Assessment(id: 'a3', courseId: 'CS304', title: 'Midterm', type: AssessmentType.midtermExam, source: AssessmentSource.moodle, dateIso: '2027-03-12', startTime: '09:00'),
    ];
    final clusters = detector.detectCrunchClusters(chained, refDate: ref, courses: courses);
    expect(clusters, hasLength(1));
    expect(clusters.single.spanHours, 96);
    expect(clusters.single.summary, contains('over 4 days'));
    expect(clusters.single.summary, contains('Software Engineering (Quiz 1)'));
    expect(clusters.single.summary, contains('Software Engineering (Quiz 2)'));

    // ClassCollision with WeekParity + rescheduled + extraSession + non-null overlapMinutes
    const schedule = ScheduleData(
      courses: courses,
      slots: [
        ScheduleSlot(id: 'sl_b', courseId: 'CS320', dayIndex: 2, startTime: '10:00', endTime: '11:30', slotType: 'Lab', weekParity: WeekParity.weekB),
        ScheduleSlot(id: 'sl_os', courseId: 'CS304', dayIndex: 4, startTime: '08:00', endTime: '09:00', slotType: 'Lecture'),
      ],
    );
    const assessments = [
      // Tue 2027-03-09 (Week A with anchor 2027-03-08 -> Week B lab skipped; extraSession on sl_os collides 45m)
      Assessment(id: 'q1', title: 'Midterm Exam', type: AssessmentType.midtermExam, source: AssessmentSource.manual, dateIso: '2027-03-09', startTime: '10:15', endTime: '11:00'),
    ];
    const exceptions = [
      ScheduleException(id: 'ex_extra', slotId: 'sl_os', dateIso: '2027-03-09', kind: ScheduleExceptionKind.extraSession, newStartTime: '10:00', newEndTime: '11:30'),
    ];
    final cols = detector.detectClassCollisions(
      assessments: assessments, schedule: schedule, refDate: ref,
      exceptions: exceptions, weekAAnchorIso: '2027-03-08',
    );
    expect(cols, hasLength(1));
    expect(cols.single.slotId, 'sl_os');
    expect(cols.single.overlapMinutes, 45);
    expect(cols.single.summary, isNot(contains('Midterm Exam Midterm Exam')));
  });

  test('ScheduleChangeProposal preserves proper nouns, avoids Room Hall 3, and sortForRadar Tier 4 is strictly transitive', () {
    const prop = ScheduleChangeProposal(
      id: 'p1', slotId: 's1', courseId: 'CS312', courseName: 'Software Engineering',
      slotKind: 'Lab', kind: ScheduleExceptionKind.roomChanged, dateIso: '2027-03-16',
      previousRoom: 'Lab 2', newRoom: 'Hall 3', speaker: 'Dr. Ahmed Hassan',
      source: AssessmentSource.gmail, sourceSnippet: 'Moved', provenanceNote: 'Resolved',
    );
    expect(prop.headline, contains('moved to Hall 3'));
    expect(prop.headline, isNot(contains('Room Hall 3')));
    expect(prop.subline, 'Usually Lab 2 (from Dr. Ahmed Hassan)');

    // Tier 4 strict weak ordering check (dated past vs undated dismissed)
    final ref = DateTime(2027, 3, 10);
    const items = [
      Assessment(id: 'a', title: 'Zebra', type: AssessmentType.classQuiz, source: AssessmentSource.manual, dateIso: '2027-03-09'),
      Assessment(id: 'b', title: 'Middle', type: AssessmentType.classQuiz, source: AssessmentSource.manual, lifecycleState: AssessmentLifecycleState.dismissed),
      Assessment(id: 'c', title: 'Alpha', type: AssessmentType.classQuiz, source: AssessmentSource.manual, dateIso: '2027-03-05'),
    ];
    final s1 = sortForRadar(items, ref);
    final s2 = sortForRadar(items.reversed.toList(), ref);
    expect(s1.map((e) => e.id).toList(), ['a', 'c', 'b']);
    expect(s2.map((e) => e.id).toList(), ['a', 'c', 'b']);
  });

  test('Single-source convergence clears both AssessmentLifecycleState.conflicted and ConfidenceTier.conflicted', () {
    const engine = ReconciliationEngine();
    const existing = Assessment(
      id: 'm1', courseId: 'CS312', title: 'Quiz 2',
      type: AssessmentType.classQuiz, source: AssessmentSource.moodle,
      dateIso: '2027-03-16', room: 'B204',
      lifecycleState: AssessmentLifecycleState.conflicted,
      confidence: ConfidenceTier.conflicted,
    );
    const ev1 = AssessmentEvidence(
      id: 'ev1', assessmentId: 'm1', source: AssessmentSource.moodle,
      extractedDateIso: '2027-03-16', extractedRoom: 'B204',
      observedAtIso: '2027-03-01T10:00:00Z', isConflicting: true,
    );
    const incEv = AssessmentEvidence(
      id: 'ev2', assessmentId: 'm1', source: AssessmentSource.moodle,
      extractedDateIso: '2027-03-16', extractedRoom: 'B204',
      observedAtIso: '2027-03-02T10:00:00Z',
    );
    final res = engine.reconcile(
      candidate: existing, incomingEvidence: incEv,
      existingAssessments: const [existing], existingEvidence: const [ev1],
      overrides: const {}, splitExclusions: const {},
      nowUtc: DateTime.utc(2027, 3, 3),
    );
    expect(res.assessment.lifecycleState, AssessmentLifecycleState.scheduled);
    expect(res.assessment.confidence, ConfidenceTier.verified);
    expect(res.evidenceToUpsert.every((e) => !e.isConflicting), isTrue);
  });
}
