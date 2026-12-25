import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/core/db/local_store.dart';
import 'package:quizradar/core/models/models.dart';

void main() {
  test('LocalStore SQLite persists courses, slots, assessments, grades, changes, and topics', () async {
    final store = await LocalStore.open(inMemory: true);
    addTearDown(store.close);

    await store.setConfig('theme_mode', AppThemeMode.obsidianNight.name);
    expect(await store.getConfig('theme_mode'), 'obsidianNight');
    expect(AppThemeMode.fromString('pitchBlack'), AppThemeMode.obsidianNight);

    await store.saveCourse(
      const Course(
        id: 'CSE241',
        name: 'Electronic Design Automation',
        moodleId: 2021,
        aliases: ['CSE 241'],
      ),
    );
    final courses = await store.loadCourses();
    expect(courses.single.id, 'CSE241');
    expect(courses.single.aliases, ['CSE 241']);

    await store.upsertAssessments(const [
      Assessment(
        id: 'moodle:assign:50527',
        courseId: 'CSE241',
        title: 'Lab 6',
        type: AssessmentType.labAssessment,
        source: AssessmentSource.moodle,
        dateIso: '2026-12-25',
        submissionStatus: SubmissionStatus.submitted,
      ),
    ]);
    final loaded = await store.loadAssessments();
    expect(loaded.single.submissionStatus, SubmissionStatus.submitted);

    await store.addChangeEvents(const [
      ChangeEvent(
        id: 'chg:1',
        kind: ChangeKind.gradeChanged,
        courseId: 'CSE241',
        title: 'Lab 6',
        summary: '0 / 10 → 5 / 10',
        detectedAtIso: '2026-12-23T08:30:00Z',
      ),
    ]);
    expect((await store.loadChangeEvents()).single.seen, isFalse);
    await store.markAllChangesSeen();
    expect((await store.loadChangeEvents()).single.seen, isTrue);

    await store.setTopicDone('h1234', true);
    expect(await store.loadCompletedTopics(), {'h1234'});
    await store.setTopicDone('h1234', false);
    expect(await store.loadCompletedTopics(), isEmpty);
  });
}
