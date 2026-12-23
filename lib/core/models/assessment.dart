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
    SubmissionStatus.unknown => '—',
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

class Assessment {
  const Assessment({
    required this.id,
    required this.title,
    required this.type,
    required this.source,
    this.courseId,
    this.courseName,
    this.dateIso,
    this.cutoffIso,
    this.startTime,
    this.endTime,
    this.room,
    this.group,
    this.instructor,
    this.topics = const [],
    this.warnings = const [],
    this.provenanceNote,
    this.sourceUrl,
    this.sourceSnippet,
    this.moodleAssignId,
    this.moodleCmid,
    this.submissionStatus = SubmissionStatus.unknown,
    this.gradingStatus,
    this.rawScore,
    this.maxScore,
    this.weightPercent,
    this.feedback,
    this.estimatedHours,
    this.updatedAtIso,
  });

  final String id;
  final String? courseId;
  final String? courseName;
  final String title;
  final AssessmentType type;
  final AssessmentSource source;

  /// ISO-8601 date "YYYY-MM-DD", or null when genuinely unknown.
  final String? dateIso;

  /// Optional Moodle cut-off timestamp (ISO-8601 UTC).
  final String? cutoffIso;

  /// 24-hour "HH:MM", or null when unknown.
  final String? startTime;
  final String? endTime;
  final String? room;
  final String? group;
  final String? instructor;
  final List<String> topics;
  final List<String> warnings;

  /// Honest provenance: explicit date vs. local heuristic estimate vs. Moodle.
  final String? provenanceNote;
  final String? sourceUrl;
  final String? sourceSnippet;
  final int? moodleAssignId;
  final int? moodleCmid;
  final SubmissionStatus submissionStatus;
  final String? gradingStatus;
  final double? rawScore;
  final double? maxScore;
  final double? weightPercent;
  final String? feedback;
  final double? estimatedHours;
  final String? updatedAtIso;

  int? daysUntil(DateTime refDate) {
    if (dateIso == null) return null;
    final parsed = DateTime.tryParse(dateIso!);
    if (parsed == null) return null;
    final ref = DateTime.utc(refDate.year, refDate.month, refDate.day);
    final target = DateTime.utc(parsed.year, parsed.month, parsed.day);
    return target.difference(ref).inDays;
  }

  UrgencyLevel urgencyAt(DateTime refDate) =>
      UrgencyLevel.fromDaysUntil(daysUntil(refDate));

  bool isUpcomingAt(DateTime refDate) {
    final d = daysUntil(refDate);
    return d == null || d >= 0;
  }

  double get studyHours => estimatedHours ?? type.defaultStudyHours;

  String get mergeKey {
    final c = (courseId ?? '').trim().toUpperCase();
    final t = title.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    final d = dateIso ?? '';
    return '${source.name}|$c|$t|$d';
  }

  Assessment copyWith({
    String? courseId,
    String? courseName,
    String? title,
    AssessmentType? type,
    AssessmentSource? source,
    String? dateIso,
    String? cutoffIso,
    String? startTime,
    String? endTime,
    String? room,
    String? group,
    String? instructor,
    List<String>? topics,
    List<String>? warnings,
    String? provenanceNote,
    String? sourceUrl,
    String? sourceSnippet,
    int? moodleAssignId,
    int? moodleCmid,
    SubmissionStatus? submissionStatus,
    String? gradingStatus,
    double? rawScore,
    double? maxScore,
    double? weightPercent,
    String? feedback,
    double? estimatedHours,
    String? updatedAtIso,
  }) => Assessment(
    id: id,
    courseId: courseId ?? this.courseId,
    courseName: courseName ?? this.courseName,
    title: title ?? this.title,
    type: type ?? this.type,
    source: source ?? this.source,
    dateIso: dateIso ?? this.dateIso,
    cutoffIso: cutoffIso ?? this.cutoffIso,
    startTime: startTime ?? this.startTime,
    endTime: endTime ?? this.endTime,
    room: room ?? this.room,
    group: group ?? this.group,
    instructor: instructor ?? this.instructor,
    topics: topics ?? this.topics,
    warnings: warnings ?? this.warnings,
    provenanceNote: provenanceNote ?? this.provenanceNote,
    sourceUrl: sourceUrl ?? this.sourceUrl,
    sourceSnippet: sourceSnippet ?? this.sourceSnippet,
    moodleAssignId: moodleAssignId ?? this.moodleAssignId,
    moodleCmid: moodleCmid ?? this.moodleCmid,
    submissionStatus: submissionStatus ?? this.submissionStatus,
    gradingStatus: gradingStatus ?? this.gradingStatus,
    rawScore: rawScore ?? this.rawScore,
    maxScore: maxScore ?? this.maxScore,
    weightPercent: weightPercent ?? this.weightPercent,
    feedback: feedback ?? this.feedback,
    estimatedHours: estimatedHours ?? this.estimatedHours,
    updatedAtIso: updatedAtIso ?? this.updatedAtIso,
  );
}
