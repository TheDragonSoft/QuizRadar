import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/core/db/in_memory_store.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/state/app_controller.dart';

void main() {
  test('UC-01.5: switching and inspecting semesters isolates courses, slots, and assessments cleanly and guards archived terms read-only', () async {
    final store = InMemoryStore();
    await store.saveSemester(const Semester(id: 'sem_fall', name: 'Fall 2026', isActive: true));
    await store.switchActiveSemester('sem_fall');
    await store.saveSemester(const Semester(id: 'sem_spring', name: 'Spring 2027', isActive: false));

    await store.saveCourse(const Course(id: 'CS101', name: 'Intro to CS', semesterId: 'sem_fall'));
    await store.saveCourse(const Course(id: 'CS312', name: 'Software Engineering', semesterId: 'sem_spring'));
    await store.upsertAssessments([
      const Assessment(id: 'a_fall', semesterId: 'sem_fall', courseId: 'CS101', title: 'Fall Midterm', type: AssessmentType.midtermExam, source: AssessmentSource.manual, dateIso: '2026-11-01'),
      const Assessment(id: 'a_spring', semesterId: 'sem_spring', courseId: 'CS312', title: 'Spring Quiz', type: AssessmentType.classQuiz, source: AssessmentSource.manual, dateIso: '2027-03-01'),
    ]);

    final container = ProviderContainer(
      overrides: [localStoreProvider.overrideWithValue(store)],
    );
    addTearDown(container.dispose);

    // Initial active semester = Fall 2026
    final semState1 = await container.read(semesterNotifierProvider.future);
    expect(semState1.activeSemester.id, 'sem_fall');

    final courses1 = await container.read(coursesNotifierProvider.future);
    final radar1 = await container.read(radarNotifierProvider.future);
    expect(courses1.courses.map((c) => c.id), ['CS101']);
    expect(radar1.assessments.map((a) => a.id), ['a_fall']);

    // Switch active semester to Spring 2027
    await container.read(semesterNotifierProvider.notifier).switchActiveSemester('sem_spring');
    final courses2 = await container.read(coursesNotifierProvider.future);
    final radar2 = await container.read(radarNotifierProvider.future);
    expect(courses2.courses.map((c) => c.id), ['CS312']);
    expect(radar2.assessments.map((a) => a.id), ['a_spring']);

    // Archive Fall 2026 and inspect it read-only without changing activeSemester
    await container.read(semesterNotifierProvider.notifier).archiveSemester('sem_fall');
    container.read(semesterNotifierProvider.notifier).inspectSemester('sem_fall');

    final semInspect = container.read(semesterNotifierProvider).requireValue;
    expect(semInspect.activeSemester.id, 'sem_spring');
    expect(semInspect.viewingSemesterId, 'sem_fall');
    expect(semInspect.isViewingArchived, isTrue);

    final coursesArchived = await container.read(coursesNotifierProvider.future);
    expect(coursesArchived.courses.map((c) => c.id), ['CS101']);

    // Mutating an archived semester throws ReadOnlyArchivedTermError
    await expectLater(
      container.read(coursesNotifierProvider.notifier).addCourse(name: 'Blocked Course'),
      throwsA(isA<ReadOnlyArchivedTermError>()),
    );

    // Return to active semester restores Spring 2027
    container.read(semesterNotifierProvider.notifier).returnToActiveSemester();
    final coursesBack = await container.read(coursesNotifierProvider.future);
    expect(coursesBack.courses.map((c) => c.id), ['CS312']);
  });
}
