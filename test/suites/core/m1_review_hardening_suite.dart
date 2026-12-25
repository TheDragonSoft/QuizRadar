import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/core/db/app_store.dart';
import 'package:quizradar/core/db/local_store.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/platform/notifications.dart';
import 'package:quizradar/state/app_controller.dart';

void main() {
  test('SyncRun.sanitizeErrorMessage redacts query & JSON secrets without broken backrefs', () {
    final msg = SyncRun.sanitizeErrorMessage(
      'GET https://x/api?wstoken=sec123&access_token=abc456&refresh_token=rf789 Bearer eyJ123 {"access_token":"tok9"}',
    );
    expect(msg, isNotNull);
    expect(msg, isNot(contains('sec123')));
    expect(msg, isNot(contains('abc456')));
    expect(msg, isNot(contains('rf789')));
    expect(msg, isNot(contains('eyJ123')));
    expect(msg, isNot(contains('tok9')));
    expect(msg, isNot(contains(r'$1')));
    expect(msg, contains('access_token=[REDACTED]'));
    expect(msg, contains('"access_token":"[REDACTED]"'));
  });

  test('NotificationService.buildExamReminders skips archived and dismissed assessments', () {
    final now = DateTime(2027, 3, 1, 8, 0);
    final list = [
      const Assessment(
        id: 'a_active',
        title: 'Active Quiz',
        type: AssessmentType.classQuiz,
        source: AssessmentSource.manual,
        dateIso: '2027-03-04',
        startTime: '10:00',
        lifecycleState: AssessmentLifecycleState.scheduled,
      ),
      const Assessment(
        id: 'a_arch',
        title: 'Archived Quiz',
        type: AssessmentType.classQuiz,
        source: AssessmentSource.manual,
        dateIso: '2027-03-04',
        startTime: '10:00',
        lifecycleState: AssessmentLifecycleState.archived,
      ),
      const Assessment(
        id: 'a_dism',
        title: 'Dismissed Quiz',
        type: AssessmentType.classQuiz,
        source: AssessmentSource.manual,
        dateIso: '2027-03-04',
        startTime: '10:00',
        lifecycleState: AssessmentLifecycleState.dismissed,
      ),
    ];
    final reminders = NotificationService.buildExamReminders(list, nowLocal: now);
    expect(reminders.every((r) => r.assessmentId == 'a_active'), isTrue);
    expect(reminders, hasLength(2));
  });

  test('mergeCourses rejects self-merge and cross-semester merge; setTopicDone keeps checklist_items JSON in sync', () async {
    final store = await LocalStore.open(inMemory: true);
    addTearDown(store.close);

    await store.saveSemester(const Semester(id: 'sem_2', name: 'Spring 2027'));
    await store.saveCourses([
      const Course(id: 'C1', name: 'Algorithms', semesterId: kDefaultSemesterId),
      const Course(id: 'C2', name: 'Compilers', semesterId: 'sem_2'),
    ]);

    await expectLater(
      store.mergeCourses(primaryCourseId: 'C1', duplicateCourseId: 'C1'),
      throwsA(isA<ArgumentError>()),
    );
    await expectLater(
      store.mergeCourses(primaryCourseId: 'C1', duplicateCourseId: 'C2'),
      throwsA(isA<StateError>()),
    );

    await store.upsertChecklistItem(
      const ChecklistItem(id: 'ck1', assessmentId: 'a1', topicKey: 'tk1', text: 'Graphs', isDone: true),
    );
    await store.setTopicDone('tk1', false);
    final afterFalse = await store.loadChecklistItems(assessmentId: 'a1');
    expect(afterFalse.single.isDone, isFalse);
    await store.setTopicDone('tk1', true);
    final afterTrue = await store.loadChecklistItems(assessmentId: 'a1');
    expect(afterTrue.single.isDone, isTrue);
  });

  test('CoursesNotifier.deleteCourse & editCourse clear optional fields and refresh RadarNotifier', () async {
    final store = InMemoryStore();
    await store.saveCourse(
      const Course(
        id: 'CS312',
        name: 'Software Engineering',
        credits: 3.0,
        instructorName: 'Dr. Layla',
        instructorEmail: 'layla@example.edu',
      ),
    );
    await store.upsertAssessments([
      const Assessment(
        id: 'a1',
        courseId: 'CS312',
        title: 'Quiz 1',
        type: AssessmentType.classQuiz,
        source: AssessmentSource.manual,
        dateIso: '2027-04-01',
      ),
    ]);

    final container = ProviderContainer(
      overrides: [localStoreProvider.overrideWithValue(store)],
    );
    addTearDown(container.dispose);

    await container.read(coursesNotifierProvider.future);
    await container.read(radarNotifierProvider.future);

    final cleared = await container.read(coursesNotifierProvider.notifier).editCourse(
      courseId: 'CS312',
      name: 'Software Engineering',
      clearCredits: true,
      instructorName: '',
      instructorEmail: '',
    );
    expect(cleared.credits, isNull);
    expect(cleared.instructorName, isNull);
    expect(cleared.instructorEmail, isNull);

    await container.read(coursesNotifierProvider.notifier).deleteCourse('CS312');
    expect(container.read(radarNotifierProvider).requireValue.assessments, isEmpty);
  });
}
