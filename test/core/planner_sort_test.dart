import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/core/plan/planner.dart';

void main() {
  test('UC-04.2 & UC-04.7: 5-tier sortForRadar orders conflicted -> pinned -> upcoming -> undated -> past/closed', () {
    final ref = DateTime(2027, 3, 10);
    const items = [
      Assessment(id: 'past', title: 'Old Quiz', type: AssessmentType.classQuiz, source: AssessmentSource.moodle, dateIso: '2027-03-01'),
      Assessment(id: 'undated', title: 'TBA Quiz', type: AssessmentType.classQuiz, source: AssessmentSource.gmail, provenanceNote: 'TBA'),
      Assessment(id: 'upcoming', title: 'Soon Quiz', type: AssessmentType.classQuiz, source: AssessmentSource.moodle, dateIso: '2027-03-12'),
      Assessment(id: 'pinned', title: 'Later Final', type: AssessmentType.finalExam, source: AssessmentSource.moodle, dateIso: '2027-05-01', isPinned: true),
      Assessment(id: 'conflicted', title: 'Midterm', type: AssessmentType.midtermExam, source: AssessmentSource.moodle, dateIso: '2027-03-20', lifecycleState: AssessmentLifecycleState.conflicted),
      // Pinned but submitted must NOT float above upcoming items
      Assessment(id: 'pinned_done', title: 'Done Assignment', type: AssessmentType.assignment, source: AssessmentSource.moodle, dateIso: '2027-03-11', isPinned: true, lifecycleState: AssessmentLifecycleState.submitted),
    ];

    final sorted = sortForRadar(items, ref);
    expect(
      sorted.map((a) => a.id).toList(),
      ['conflicted', 'pinned', 'upcoming', 'undated', 'pinned_done', 'past'],
    );
  });
}
