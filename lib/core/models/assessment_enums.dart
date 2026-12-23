import 'subject_palette.dart';

enum AssessmentType {
  classQuiz('Class Quiz', 1.5),
  onlineQuiz('Online Quiz', 1.0),
  midtermExam('Midterm Exam', 2.5),
  finalExam('Final Exam', 4.0),
  labAssessment('Lab Assessment', 1.5),
  assignment('Assignment', 2.0);

  const AssessmentType(this.label, this.defaultStudyHours);
  final String label;
  final double defaultStudyHours;

  static AssessmentType fromLabel(String? raw) {
    final lower = (raw ?? '').trim().toLowerCase();
    for (final t in values) {
      if (t.name.toLowerCase() == lower || t.label.toLowerCase() == lower) {
        return t;
      }
    }
    return AssessmentType.classQuiz;
  }
}

enum AssessmentSource {
  moodle,
  gmail,
  ics,
  manual,
  syllabusAi;

  static AssessmentSource fromString(String? raw) => values.firstWhere(
    (v) => v.name == raw,
    orElse: () => AssessmentSource.manual,
  );

  String get label => switch (this) {
    AssessmentSource.moodle => 'Moodle',
    AssessmentSource.gmail => 'Gmail',
    AssessmentSource.ics => 'Calendar feed',
    AssessmentSource.manual => 'Manual',
    AssessmentSource.syllabusAi => 'Imported syllabus',
  };
}

enum SubmissionStatus {
  unknown,
  notSubmitted,
  draft,
  submitted,
  graded;

  static SubmissionStatus fromMoodle(
    String? raw, {
    String? gradingStatus,
    bool hasSubmissionBlock = true,
  }) {
    if (gradingStatus == 'graded') return SubmissionStatus.graded;
    if (raw == null && !hasSubmissionBlock) return SubmissionStatus.unknown;
    return switch ((raw ?? '').trim().toLowerCase()) {
      'submitted' => SubmissionStatus.submitted,
      'draft' => SubmissionStatus.draft,
      '' || 'none' || 'new' || 'not_submitted' => SubmissionStatus.notSubmitted,
      _ => SubmissionStatus.unknown,
    };
  }

  static SubmissionStatus fromString(String? raw) => values.firstWhere(
    (v) => v.name == raw,
    orElse: () => SubmissionStatus.unknown,
  );

  String get label => switch (this) {
    SubmissionStatus.unknown => kUnknownDisplay,
    SubmissionStatus.notSubmitted => 'Not submitted',
    SubmissionStatus.draft => 'Draft',
    SubmissionStatus.submitted => 'Submitted',
    SubmissionStatus.graded => 'Graded',
  };
}

enum UrgencyLevel {
  critical,
  high,
  medium,
  upcoming,
  past;

  static UrgencyLevel fromDaysUntil(int? daysUntil) {
    if (daysUntil == null) return UrgencyLevel.upcoming;
    if (daysUntil < 0) return UrgencyLevel.past;
    if (daysUntil <= 2) return UrgencyLevel.critical;
    if (daysUntil <= 5) return UrgencyLevel.high;
    if (daysUntil <= 14) return UrgencyLevel.medium;
    return UrgencyLevel.upcoming;
  }
}
