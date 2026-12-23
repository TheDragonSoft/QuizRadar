import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/core/plan/conflict_detector.dart';

void main() {
  const detector = ConflictDetector();
  final refDate = DateTime(2027, 3, 10);

  const courses = [
    Course(id: 'CS312', name: 'Software Engineering'),
    Course(id: 'CS320', name: 'Databases'),
    Course(id: 'CS304', name: 'Operating Systems'),
    Course(id: 'MATH201', name: 'Linear Algebra'),
  ];

  group('UC-08.6: ConflictDetector (N-way 48h Crunches & Class Collisions)', () {
    test('clusters 3+ assessments into one N-way 48h CrunchCluster and skips dismissed/submitted', () {
      const items = [
        Assessment(id: 'a1', courseId: 'CS312', title: 'Quiz 1', type: AssessmentType.classQuiz, source: AssessmentSource.moodle, dateIso: '2027-03-16', startTime: '09:00'),
        Assessment(id: 'a2', courseId: 'CS320', title: 'Lab 2', type: AssessmentType.labAssessment, source: AssessmentSource.moodle, dateIso: '2027-03-17', startTime: '11:00'),
        Assessment(id: 'a3', courseId: 'CS304', title: 'Midterm', type: AssessmentType.midtermExam, source: AssessmentSource.moodle, dateIso: '2027-03-18', startTime: '10:00'),
        Assessment(id: 'a_dism', courseId: 'MATH201', title: 'Dismissed', type: AssessmentType.classQuiz, source: AssessmentSource.gmail, dateIso: '2027-03-17', startTime: '12:00', lifecycleState: AssessmentLifecycleState.dismissed, provenanceNote: 'Parsed'),
        Assessment(id: 'a_sub', courseId: 'MATH201', title: 'Done', type: AssessmentType.assignment, source: AssessmentSource.moodle, dateIso: '2027-03-17', submissionStatus: SubmissionStatus.submitted),
      ];

      final clusters = detector.detectCrunchClusters(items, refDate: refDate, courses: courses);
      expect(clusters, hasLength(1));
      expect(clusters.single.assessments.map((a) => a.id), ['a1', 'a2', 'a3']);
      expect(clusters.single.summary, contains('3 back-to-back assessments over 3 days'));
      expect(clusters.single.summary, contains('Software Engineering'));
      expect(clusters.single.summary, contains('Databases'));
      expect(clusters.single.summary, contains('Operating Systems'));
    });

    test('detects cross-course ClassCollision, ignores own-course & cancelled slots, and leaves overlapMinutes null when endTime is unknown', () {
      const schedule = ScheduleData(
        courses: courses,
        slots: [
          // Tue (dayIndex 2) own-course lecture (ignored)
          ScheduleSlot(id: 'sl_se', courseId: 'CS312', dayIndex: 2, startTime: '09:30', endTime: '11:00', slotType: 'Lecture'),
          // Tue cross-course Databases Lab (collides!)
          ScheduleSlot(id: 'sl_db', courseId: 'CS320', dayIndex: 2, startTime: '09:30', endTime: '11:30', slotType: 'Lab'),
          // Tue cross-course OS Lecture (will be cancelled via ScheduleException -> cleared!)
          ScheduleSlot(id: 'sl_os', courseId: 'CS304', dayIndex: 2, startTime: '09:45', endTime: '11:00', slotType: 'Lecture'),
        ],
      );
      const assessments = [
        Assessment(id: 'a_timed', courseId: 'CS312', title: 'Quiz 2', type: AssessmentType.classQuiz, source: AssessmentSource.moodle, dateIso: '2027-03-16', startTime: '10:00'),
        // Undated or timeless never falsely flagged (INV-01)
        Assessment(id: 'a_timeless', courseId: 'CS312', title: 'Homework', type: AssessmentType.assignment, source: AssessmentSource.moodle, dateIso: '2027-03-16'),
      ];
      const exceptions = [
        ScheduleException(id: 'ex1', slotId: 'sl_os', dateIso: '2027-03-16', kind: ScheduleExceptionKind.cancelled),
      ];

      final collisions = detector.detectClassCollisions(
        assessments: assessments,
        schedule: schedule,
        refDate: refDate,
        exceptions: exceptions,
      );
      expect(collisions, hasLength(1));
      final col = collisions.single;
      expect(col.assessmentId, 'a_timed');
      expect(col.slotId, 'sl_db');
      expect(col.overlapMinutes, isNull); // INV-01: never fabricate duration
      expect(col.summary, contains('Software Engineering Quiz 2'));
      expect(col.summary, contains('Databases lab'));
    });
  });
}
