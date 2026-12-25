import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/core/diff/diff_engine.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/core/plan/planner.dart';

void main() {
  const diff = DiffEngine();

  group('DiffEngine (Moodle live diffs)', () {
    final now = DateTime.utc(2026, 12, 23, 8, 30);

    test('baseline sync emits zero noise diffs', () {
      final events = diff.diffMoodle(
        isBaseline: true,
        nowUtc: now,
        previousAssessments: const [],
        nextAssessments: [
          const Assessment(
            id: 'moodle:assign:1',
            courseId: 'CSE241',
            title: 'Lab 6',
            type: AssessmentType.labAssessment,
            source: AssessmentSource.moodle,
          ),
        ],
        previousGrades: const [],
        nextGrades: [
          const GradeItem(
            id: 'moodle:grade:1',
            courseId: 'CSE241',
            name: 'Lab 6',
            rawScore: 5,
            maxScore: 10,
          ),
        ],
        previousPosts: const [],
        nextPosts: const [],
      );
      expect(events, isEmpty);
    });

    test('detects grade + TA feedback update, attendance change, and deadline extension', () {
      final prevAssign = const Assessment(
        id: 'moodle:assign:50527',
        courseId: 'CSE262',
        title: 'In-Class Assignment 1',
        type: AssessmentType.assignment,
        source: AssessmentSource.moodle,
        dateIso: '2026-12-21',
        cutoffIso: '2026-12-21T21:59:00.000Z',
        submissionStatus: SubmissionStatus.notSubmitted,
      );
      final nextAssign = prevAssign.copyWith(
        cutoffIso: '2026-12-23T21:59:00.000Z',
        submissionStatus: SubmissionStatus.submitted,
      );

      final prevLab = const GradeItem(
        id: 'moodle:grade:10',
        courseId: 'CSE241',
        name: 'Lab 6',
        rawScore: 0,
        maxScore: 10,
      );
      final nextLab = prevLab.copyWith(
        rawScore: 5,
        feedback: 'Please run ISE from home and rewrite report.',
      );

      final prevAtt = const GradeItem(
        id: 'moodle:grade:11',
        courseId: 'CSE261',
        name: 'Lecture Attendance',
        isAttendance: true,
        rawScore: 58.33,
        maxScore: 100,
        percentage: 58.33,
      );
      final nextAtt = prevAtt.copyWith(rawScore: 66.67, percentage: 66.67);

      final events = diff.diffMoodle(
        isBaseline: false,
        nowUtc: now,
        previousAssessments: [prevAssign],
        nextAssessments: [nextAssign],
        previousGrades: [prevLab, prevAtt],
        nextGrades: [nextLab, nextAtt],
        previousPosts: const [],
        nextPosts: const [],
      );

      final kinds = events.map((e) => e.kind).toSet();
      expect(
        kinds,
        containsAll([
          ChangeKind.gradeChanged,
          ChangeKind.attendanceChanged,
          ChangeKind.deadlineExtended,
          ChangeKind.submissionChanged,
        ]),
      );
      final gradeEvent = events.firstWhere((e) => e.kind == ChangeKind.gradeChanged);
      expect(gradeEvent.summary, contains('0 / 10 → 5 / 10'));
      expect(gradeEvent.detail, contains('ISE'));
    });
  });

  group('Planner & What-If calculator', () {
    test('detects 48h conflicts and orders soonest first', () {
      final ref = DateTime(2026, 10, 17);
      const a = Assessment(
        id: 'a',
        title: 'Midterm 1',
        type: AssessmentType.midtermExam,
        source: AssessmentSource.manual,
        dateIso: '2026-10-19',
        startTime: '09:00',
      );
      const b = Assessment(
        id: 'b',
        title: 'Quiz 2',
        type: AssessmentType.classQuiz,
        source: AssessmentSource.manual,
        dateIso: '2026-10-20',
        startTime: '11:00',
      );
      final sorted = sortForRadar([b, a], ref);
      expect(sorted.first.id, 'a');

      final conflicts = detectConflicts([a, b], ref);
      expect(conflicts.length, 1);
      expect(conflicts.first.gapHours, 26);
    });

    test('computes honest What-If Final score needed', () {
      // 42/60 earned so far (= 70% of 60% coursework = 42 pts), targeting 80% overall:
      // need 38 / 40 = 95% on Final.
      final res = calculateWhatIf(
        gradedParts: [(scorePercent: 70, weightPercent: 60)],
        targetPercent: 80,
      );
      expect(res.earnedPercent, closeTo(42.0, 0.01));
      expect(res.remainingWeight, closeTo(40.0, 0.01));
      expect(res.requiredScorePercent, closeTo(95.0, 0.01));
      expect(res.achievable, isTrue);
    });

    test('topic keys are deterministic and whitespace-normalized', () {
      expect(
        topicKeyFor('a1', '  Binary   Search Trees '),
        topicKeyFor('a1', 'binary search trees'),
      );
    });
  });
}
