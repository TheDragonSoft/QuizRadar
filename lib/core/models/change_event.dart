enum ChangeKind {
  gradeAdded('Grade posted'),
  gradeChanged('Grade updated'),
  attendanceChanged('Attendance updated'),
  assignmentAdded('New assignment'),
  deadlineExtended('Deadline changed'),
  submissionChanged('Submission updated'),
  forumPost('Course announcement'),
  professorEmail('Professor email'),
  sourceConflict('Source conflict'),
  authExpired('Session expired');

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

  ChangeEvent copyWith({String? courseId, bool? seen}) => ChangeEvent(
    id: id,
    kind: kind,
    courseId: courseId ?? this.courseId,
    title: title,
    summary: summary,
    detail: detail,
    previousValue: previousValue,
    newValue: newValue,
    entityId: entityId,
    detectedAtIso: detectedAtIso,
    seen: seen ?? this.seen,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind.name,
    'courseId': courseId,
    'title': title,
    'summary': summary,
    'detail': detail,
    'previousValue': previousValue,
    'newValue': newValue,
    'entityId': entityId,
    'detectedAtIso': detectedAtIso,
  };

  factory ChangeEvent.fromJson(Map<String, dynamic> m, {bool? seenOverride}) =>
      ChangeEvent(
        id: m['id'] as String,
        kind: ChangeKind.fromString(m['kind'] as String? ?? ''),
        courseId: m['courseId'] as String?,
        title: m['title'] as String,
        summary: m['summary'] as String,
        detail: m['detail'] as String?,
        previousValue: m['previousValue'] as String?,
        newValue: m['newValue'] as String?,
        entityId: m['entityId'] as String?,
        detectedAtIso: m['detectedAtIso'] as String,
        seen: seenOverride ?? (m['seen'] == true || m['seen'] == 1),
      );
}
