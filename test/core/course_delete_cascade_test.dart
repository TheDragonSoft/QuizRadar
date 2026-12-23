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

  test('UC-02.3: deleteCourseCascade removes all dependents, preserves sibling courses, and records ignored Moodle ID', () async {
    await store.saveCourses([
      const Course(id: 'CS312', name: 'Software Engineering', moodleId: 101),
      const Course(id: 'CS304', name: 'Operating Systems', moodleId: 102),
    ]);
    await store.saveSlot(const ScheduleSlot(id: 'sl1', courseId: 'CS312', dayIndex: 1, startTime: '09:00', endTime: '10:30'));
    await store.saveSlot(const ScheduleSlot(id: 'sl2', courseId: 'CS304', dayIndex: 2, startTime: '11:00', endTime: '12:30'));
    await store.saveScheduleException(const ScheduleException(id: 'ex1', slotId: 'sl1', dateIso: '2027-03-05', kind: ScheduleExceptionKind.roomChanged, newRoom: 'C301'));
    await store.upsertAssessments([
      const Assessment(id: 'a1', courseId: 'CS312', title: 'Quiz 1', type: AssessmentType.classQuiz, source: AssessmentSource.moodle, dateIso: '2027-03-10'),
      const Assessment(id: 'a2', courseId: 'CS304', title: 'Lab 1', type: AssessmentType.labAssessment, source: AssessmentSource.moodle, dateIso: '2027-03-12'),
    ]);
    await store.upsertEvidence([
      const AssessmentEvidence(id: 'ev1', assessmentId: 'a1', source: AssessmentSource.moodle, observedAtIso: '2027-03-01T00:00:00Z'),
      const AssessmentEvidence(id: 'ev2', assessmentId: 'a2', source: AssessmentSource.moodle, observedAtIso: '2027-03-01T00:00:00Z'),
    ]);
    await store.saveOverride(const AssessmentOverride(assessmentId: 'a1', overriddenFields: {'room': 'Hall 2'}, updatedAtIso: '2027-03-01T00:00:00Z'));
    await store.upsertChecklistItem(const ChecklistItem(id: 'ck1', assessmentId: 'a1', topicKey: 'tk1', text: 'UML', isDone: true));
    await store.upsertGradeItems([
      const GradeItem(id: 'g1', courseId: 'CS312', name: 'Quiz 1', rawScore: 10, maxScore: 10),
      const GradeItem(id: 'g2', courseId: 'CS304', name: 'Lab 1', rawScore: 9, maxScore: 10),
    ]);
    await store.upsertForumPosts([
      const ForumPost(id: 'fp1', courseId: 'CS312', forumName: 'News', subject: 'Notice', modifiedEpoch: 100),
    ]);
    await store.addChangeEvents([
      const ChangeEvent(id: 'ch1', kind: ChangeKind.gradeAdded, courseId: 'CS312', title: 'Quiz 1', summary: '10/10', detectedAtIso: '2027-03-01T00:00:00Z'),
    ]);

    final preview = await store.previewDeleteCourse('CS312');
    expect(preview.dialogTitle, 'Delete Software Engineering (CS312)?');
    expect(preview.slotCount, 1);
    expect(preview.exceptionCount, 1);
    expect(preview.assessmentCount, 1);
    expect(preview.gradeCount, 1);
    expect(preview.forumPostCount, 1);

    final result = await store.deleteCourseCascade(
      'CS312',
      suppressMoodleResync: true,
    );
    expect(result.affectedAssessmentIds, ['a1']);

    // Deleted course and every child gone; sibling CS304 intact
    expect((await store.loadCourses()).map((c) => c.id), ['CS304']);
    expect((await store.loadSlots()).map((s) => s.id), ['sl2']);
    expect(await store.loadScheduleExceptions(), isEmpty);
    expect((await store.loadAssessments()).map((a) => a.id), ['a2']);
    expect((await store.loadEvidence()).map((e) => e.id), ['ev2']);
    expect(await store.loadOverrides(), isEmpty);
    expect(await store.loadChecklistItems(), isEmpty);
    expect((await store.loadGradeItems()).map((g) => g.id), ['g2']);
    expect(await store.loadForumPosts(), isEmpty);
    expect(await store.loadChangeEvents(), isEmpty);

    // Ignored Moodle ID recorded atomically
    expect(await store.loadIgnoredMoodleCourseIds(), contains(101));
  });
}
