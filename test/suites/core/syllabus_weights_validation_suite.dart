import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/core/models/models.dart';

void main() {
  group('UC-02.9: Syllabus Grading Weights & Attendance Target Validation', () {
    test('accepts valid weights <= 100% and valid attendance target', () {
      expect(
        () => validateSyllabusWeights(
          weights: const [
            SyllabusWeight(id: 'w1', label: 'Quizzes', weightPercent: 20),
            SyllabusWeight(id: 'w2', label: 'Labs', weightPercent: 15),
            SyllabusWeight(id: 'w3', label: 'Midterm', weightPercent: 25),
            SyllabusWeight(id: 'w4', label: 'Final', weightPercent: 40),
          ],
          attendanceTargetPercent: 75,
        ),
        returnsNormally,
      );
    });

    test('rejects total weights exceeding 100%', () {
      expect(
        () => validateSyllabusWeights(
          weights: const [
            SyllabusWeight(id: 'w1', label: 'Midterm', weightPercent: 60),
            SyllabusWeight(id: 'w2', label: 'Final', weightPercent: 50),
          ],
          attendanceTargetPercent: 75,
        ),
        throwsA(
          isA<FieldValidationException>().having(
            (e) => e.fieldErrors['totalWeight'],
            'totalWeight error',
            contains('110%'),
          ),
        ),
      );
    });

    test('rejects non-positive weights, blank labels, and out-of-range attendance target', () {
      expect(
        () => validateSyllabusWeights(
          weights: const [
            SyllabusWeight(id: 'w1', label: '', weightPercent: 20),
            SyllabusWeight(id: 'w2', label: 'Quiz', weightPercent: 0),
          ],
          attendanceTargetPercent: 120,
        ),
        throwsA(
          isA<FieldValidationException>().having(
            (e) => e.fieldErrors.keys,
            'error keys',
            containsAll(['attendanceTargetPercent', 'weight_0', 'weight_1']),
          ),
        ),
      );
    });
  });
}
