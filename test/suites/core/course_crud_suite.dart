import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/core/db/in_memory_store.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/state/app_controller.dart';

void main() {
  group('UC-02.1 & UC-02.2: Course CRUD, validation, subject-first & nameOverridden', () {
    test('validates duplicate code/alias, email format, and auto-generates hidden slug when code omitted', () async {
      final store = InMemoryStore();
      final container = ProviderContainer(
        overrides: [localStoreProvider.overrideWithValue(store)],
      );
      addTearDown(container.dispose);

      await container.read(coursesNotifierProvider.future);
      final notifier = container.read(coursesNotifierProvider.notifier);

      // Add with explicit code & aliases
      final se = await notifier.addCourse(
        name: 'Software Engineering',
        code: 'CS312',
        aliases: ['SE', 'CS-312'],
        studentSection: 'Group B',
        credits: 3.0,
        instructorName: 'Dr. Layla Hassan',
        instructorEmail: 'layla@example.edu',
      );
      expect(se.displayName, 'Software Engineering');
      expect(se.hasDisplayableCode, isTrue);
      expect(se.studentSection, 'Group B');

      // Duplicate normalized code rejected
      await expectLater(
        notifier.addCourse(name: 'Duplicate SE', code: 'cs-312'),
        throwsA(
          isA<FieldValidationException>().having(
            (e) => e.fieldErrors['code'],
            'code error',
            contains('Software Engineering'),
          ),
        ),
      );

      // Invalid instructor email rejected
      await expectLater(
        notifier.addCourse(
          name: 'Databases',
          code: 'CS320',
          instructorEmail: 'not-an-email',
        ),
        throwsA(isA<FieldValidationException>()),
      );

      // Omitting code auto-generates course_<slug> hidden from displayCode & picks next unused color
      final dbCourse = await notifier.addCourse(name: 'Database Systems');
      expect(dbCourse.id, startsWith('course_'));
      expect(dbCourse.hasDisplayableCode, isFalse);
      expect(dbCourse.displayCode, isNull);
      expect(dbCourse.colorHex, isNot(se.colorHex));
    });

    test('UC-02.2 A1: editing a Moodle-imported course title marks nameOverridden = true', () async {
      final store = InMemoryStore();
      await store.saveCourse(
        const Course(
          id: 'CS312',
          name: 'CS312-2026F-SEC01',
          moodleId: 42,
        ),
      );

      final container = ProviderContainer(
        overrides: [localStoreProvider.overrideWithValue(store)],
      );
      addTearDown(container.dispose);

      await container.read(coursesNotifierProvider.future);
      final updated = await container.read(coursesNotifierProvider.notifier).editCourse(
        courseId: 'CS312',
        name: 'Software Engineering',
        aliases: ['SE'],
        studentSection: 'Lab 02',
      );

      expect(updated.name, 'Software Engineering');
      expect(updated.nameOverridden, isTrue);
      expect(updated.moodleId, 42);
      expect(updated.studentSection, 'Lab 02');
    });
  });
}
