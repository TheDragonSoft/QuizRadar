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

  test('UC-02.4: mergeCourses combines metadata/aliases, deduplicates identical slots, and repoints all children atomically', () async {
    await store.saveCourses([
      const Course(
        id: 'CS312',
        name: 'Software Engineering',
        aliases: ['SE'],
        studentSection: 'Group B',
        colorHex: '#2563EB',
      ),
      const Course(
        id: 'CS-312-MOODLE',
        name: 'SWE 312',
        moodleId: 777,
        aliases: ['SWE'],
        credits: 3.0,
        instructorName: 'Dr. Layla',
        instructorEmail: 'layla@example.edu',
      ),
    ]);

    // 1 identical slot (should deduplicate) + 1 unique slot on duplicate course
    await store.saveSlot(const ScheduleSlot(id: 'sl_p1', courseId: 'CS312', dayIndex: 1, startTime: '09:00', endTime: '10:30', room: 'B204', slotType: 'Lecture'));
    await store.saveSlot(const ScheduleSlot(id: 'sl_d1', courseId: 'CS-312-MOODLE', dayIndex: 1, startTime: '09:00', endTime: '10:30', room: 'b204', slotType: 'lecture'));
    await store.saveSlot(const ScheduleSlot(id: 'sl_d2', courseId: 'CS-312-MOODLE', dayIndex: 3, startTime: '11:00', endTime: '12:30', room: 'Lab 2', slotType: 'Lab'));

    await store.upsertAssessments([
      const Assessment(id: 'a_d', courseId: 'CS-312-MOODLE', courseName: 'SWE 312', title: 'Quiz 1', type: AssessmentType.classQuiz, source: AssessmentSource.moodle, dateIso: '2027-03-10'),
    ]);
    await store.upsertGradeItems([
      const GradeItem(id: 'g_d', courseId: 'CS-312-MOODLE', name: 'Quiz 1', rawScore: 9, maxScore: 10),
    ]);
    await store.upsertForumPosts([
      const ForumPost(id: 'fp_d', courseId: 'CS-312-MOODLE', forumName: 'News', subject: 'Welcome', modifiedEpoch: 100),
    ]);
    await store.addChangeEvents([
      const ChangeEvent(id: 'ch_d', kind: ChangeKind.forumPost, courseId: 'CS-312-MOODLE', title: 'Welcome', summary: 'Posted', detectedAtIso: '2027-03-01T00:00:00Z'),
    ]);

    final preview = await store.previewMergeCourses(
      primaryCourseId: 'CS312',
      duplicateCourseId: 'CS-312-MOODLE',
    );
    expect(preview.retainedMoodleId, 777);
    expect(preview.retainedSection, 'Group B');
    expect(preview.deduplicatedSlotCount, 1);
    expect(preview.totalSlotsAfterDedupe, 2);
    expect(preview.mergedAliases, containsAll(['SE', 'SWE', 'CS-312-MOODLE', 'SWE 312']));

    final merged = await store.mergeCourses(
      primaryCourseId: 'CS312',
      duplicateCourseId: 'CS-312-MOODLE',
    );
    expect(merged.id, 'CS312');
    expect(merged.name, 'Software Engineering');
    expect(merged.moodleId, 777);
    expect(merged.credits, 3.0);
    expect(merged.instructorEmail, 'layla@example.edu');

    // Absorbed course removed; children repointed cleanly
    expect(await store.loadCourses(), hasLength(1));
    final slots = await store.loadSlots();
    expect(slots, hasLength(2));
    expect(slots.every((s) => s.courseId == 'CS312'), isTrue);

    final assessments = await store.loadAssessments();
    expect(assessments.single.courseId, 'CS312');
    expect(assessments.single.courseName, 'Software Engineering');
    expect((await store.loadGradeItems()).single.courseId, 'CS312');
    expect((await store.loadForumPosts()).single.courseId, 'CS312');
    expect((await store.loadChangeEvents()).single.courseId, 'CS312');
  });
}
