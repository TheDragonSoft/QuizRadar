enum ChangeKind {
  gradeAdded('Grade posted'),
  gradeChanged('Grade updated'),
  attendanceChanged('Attendance updated'),
  assignmentAdded('New assignment'),
  deadlineExtended('Deadline changed'),
  submissionChanged('Submission updated'),
  forumPost('Course announcement'),
  professorEmail('Professor email');

  const ChangeKind(this.label);
  final String label;

  static ChangeKind fromString(String raw) => values.firstWhere(
    (v) => v.name == raw,
    orElse: () => ChangeKind.forumPost,
  );
}

class ChangeEvent {
  const ChangeEvent({
    required this.id,
    required this.kind,
    required this.title,
    required this.summary,
    required this.detectedAtIso,
    this.courseId,
    this.detail,
    this.previousValue,
    this.newValue,
    this.entityId,
    this.seen = false,
  });

  final String id;
  final ChangeKind kind;
  final String? courseId;
  final String title;
  final String summary;

  /// Optional longer context (e.g., TA feedback quote or email excerpt).
  final String? detail;
  final String? previousValue;
  final String? newValue;
  final String? entityId;
  final String detectedAtIso;
  final bool seen;

  ChangeEvent copyWith({bool? seen}) => ChangeEvent(
    id: id,
    kind: kind,
    courseId: courseId,
    title: title,
    summary: summary,
    detail: detail,
    previousValue: previousValue,
    newValue: newValue,
    entityId: entityId,
    detectedAtIso: detectedAtIso,
    seen: seen ?? this.seen,
  );
}
