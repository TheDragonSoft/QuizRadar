import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/core/db/local_store.dart';
import 'package:quizradar/core/models/models.dart';

void main() {
  late LocalStore store;

  setUp(() async {
    store = await LocalStore.open(inMemory: true);
  });

  tearDown(() async {
    await store.close();
  });

  test('UC-01.3: create semester validates duplicates & dates and switches active atomically', () async {
    final initial = await store.loadSemesters();
    expect(initial, hasLength(1));
    expect(initial.single.isActive, isTrue);

    expect(
      () => validateSemesterInput(
        name: '  ',
        existingSemesters: initial,
      ),
      throwsA(isA<FieldValidationException>()),
    );

    expect(
      () => validateSemesterInput(
        name: 'Spring 2027',
        startDateIso: '2027-05-01',
        endDateIso: '2027-02-01',
        existingSemesters: initial,
      ),
      throwsA(
        isA<FieldValidationException>().having(
          (e) => e.fieldErrors['endDateIso'],
          'endDateIso error',
          contains('after'),
        ),
      ),
    );

    const spring = Semester(
      id: 'sem_spring_27',
      name: 'Spring 2027',
      startDateIso: '2027-02-01',
      endDateIso: '2027-06-15',
      weekAAnchorIso: '2027-02-01',
      isActive: true,
    );
    await store.saveSemester(spring);
    await store.switchActiveSemester(spring.id);

    final semesters = await store.loadSemesters();
    expect(semesters.where((s) => s.isActive), hasLength(1));
    expect(semesters.firstWhere((s) => s.isActive).id, spring.id);

    // Duplicate non-archived name rejected (case-insensitive)
    expect(
      () => validateSemesterInput(
        name: 'spring 2027',
        existingSemesters: semesters,
      ),
      throwsA(isA<FieldValidationException>()),
    );
  });

  test('UC-01.6: archive and unarchive preserve pre-archive state and return affected IDs', () async {
    const semId = kDefaultSemesterId;
    await store.saveCourse(const Course(id: 'CS312', name: 'Software Engineering', semesterId: semId));
    await store.upsertAssessments([
      const Assessment(
        id: 'a_sched',
        semesterId: semId,
        courseId: 'CS312',
        title: 'Quiz 1',
        type: AssessmentType.classQuiz,
        source: AssessmentSource.manual,
        dateIso: '2027-03-10',
        lifecycleState: AssessmentLifecycleState.scheduled,
      ),
      const Assessment(
        id: 'a_graded',
        semesterId: semId,
        courseId: 'CS312',
        title: 'Midterm',
        type: AssessmentType.midtermExam,
        source: AssessmentSource.moodle,
        dateIso: '2027-04-01',
        lifecycleState: AssessmentLifecycleState.graded,
        rawScore: 19,
        maxScore: 20,
      ),
      const Assessment(
        id: 'a_dismissed',
        semesterId: semId,
        courseId: 'CS312',
        title: 'Notice',
        type: AssessmentType.classQuiz,
        source: AssessmentSource.gmail,
        lifecycleState: AssessmentLifecycleState.dismissed,
        provenanceNote: 'Parsed from email',
      ),
    ]);

    final preview = await store.previewArchiveSemester(semId);
    expect(preview.courseCount, 1);
    expect(preview.assessmentCount, 3);
    expect(preview.summary(), contains('1 course and 3 assessments'));

    final res = await store.archiveSemester(semId);
    expect(res.affectedAssessmentIds, containsAll(['a_sched', 'a_graded']));

    final archivedSem = (await store.loadSemesters()).firstWhere((s) => s.id == semId);
    expect(archivedSem.isArchived, isTrue);

    final afterArchive = await store.loadAssessments(semesterId: semId);
    expect(afterArchive.firstWhere((a) => a.id == 'a_sched').lifecycleState, AssessmentLifecycleState.archived);
    expect(afterArchive.firstWhere((a) => a.id == 'a_graded').lifecycleState, AssessmentLifecycleState.archived);
    // Dismissed stays dismissed
    expect(afterArchive.firstWhere((a) => a.id == 'a_dismissed').lifecycleState, AssessmentLifecycleState.dismissed);

    // Unarchive restores pre-archive states cleanly
    await store.unarchiveSemester(semId);
    final afterRestore = await store.loadAssessments(semesterId: semId);
    expect(afterRestore.firstWhere((a) => a.id == 'a_sched').lifecycleState, AssessmentLifecycleState.scheduled);
    expect(afterRestore.firstWhere((a) => a.id == 'a_graded').lifecycleState, AssessmentLifecycleState.graded);
    expect(afterRestore.firstWhere((a) => a.id == 'a_dismissed').lifecycleState, AssessmentLifecycleState.dismissed);
  });

  test('UC-01.7: deleteSemesterCascade removes all child rows and auto-creates fallback active semester when deleting the last one', () async {
    const semId = kDefaultSemesterId;
    await store.saveCourse(const Course(id: 'CS312', name: 'Software Engineering', semesterId: semId));
    await store.saveSlot(const ScheduleSlot(id: 's1', courseId: 'CS312', dayIndex: 1, startTime: '09:00', endTime: '10:30'));
    await store.saveScheduleException(const ScheduleException(id: 'ex1', slotId: 's1', dateIso: '2027-03-10', kind: ScheduleExceptionKind.cancelled));
    await store.upsertAssessments([
      const Assessment(id: 'a1', semesterId: semId, courseId: 'CS312', title: 'Final', type: AssessmentType.finalExam, source: AssessmentSource.manual, dateIso: '2027-05-20'),
    ]);
    await store.upsertEvidence([
      const AssessmentEvidence(id: 'ev1', assessmentId: 'a1', source: AssessmentSource.manual, observedAtIso: '2027-03-01T00:00:00Z'),
    ]);
    await store.saveOverride(const AssessmentOverride(assessmentId: 'a1', overriddenFields: {'room': 'B101'}, updatedAtIso: '2027-03-01T00:00:00Z'));
    await store.upsertChecklistItem(const ChecklistItem(id: 'ck1', assessmentId: 'a1', topicKey: 'tk1', text: 'Ch 1', isDone: true));
    await store.upsertGradeItems([const GradeItem(id: 'g1', courseId: 'CS312', name: 'Quiz 1', rawScore: 9, maxScore: 10)]);
    await store.upsertForumPosts([const ForumPost(id: 'fp1', courseId: 'CS312', forumName: 'News', subject: 'Hi', modifiedEpoch: 100)]);
    await store.addChangeEvents([const ChangeEvent(id: 'ch1', kind: ChangeKind.gradeAdded, courseId: 'CS312', title: 'Quiz 1', summary: '9/10', detectedAtIso: '2027-03-01T00:00:00Z')]);

    final preview = await store.previewDeleteSemester(semId);
    expect(preview.courseCount, 1);
    expect(preview.slotCount, 1);
    expect(preview.assessmentCount, 1);
    expect(preview.gradeCount, 1);
    expect(preview.forumPostCount, 1);
    expect(preview.requiresExplicitConfirmation, isTrue);

    final res = await store.deleteSemesterCascade(semId);
    expect(res.affectedAssessmentIds, ['a1']);
    expect(res.replacementActiveSemesterId, isNotNull);

    // Zero orphan child rows remain
    expect(await store.loadCourses(), isEmpty);
    expect(await store.loadSlots(), isEmpty);
    expect(await store.loadScheduleExceptions(), isEmpty);
    expect(await store.loadAssessments(), isEmpty);
    expect(await store.loadEvidence(), isEmpty);
    expect(await store.loadOverrides(), isEmpty);
    expect(await store.loadChecklistItems(), isEmpty);
    expect(await store.loadGradeItems(), isEmpty);
    expect(await store.loadForumPosts(), isEmpty);
    expect(await store.loadChangeEvents(), isEmpty);

    // Exactly 1 active replacement semester exists
    final remaining = await store.loadSemesters();
    expect(remaining, hasLength(1));
    expect(remaining.single.isActive, isTrue);
    expect(remaining.single.name, kDefaultSemesterName);
  });
}
