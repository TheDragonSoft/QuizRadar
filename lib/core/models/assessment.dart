import '../util/iso_date_fast.dart';
import 'assessment_enums.dart';
import 'assessment_meta.dart';
import 'semester.dart';

export 'assessment_enums.dart';

class Assessment {
  const Assessment({
    required this.id,
    required this.title,
    required this.type,
    required this.source,
    this.semesterId = kDefaultSemesterId,
    this.canonicalKey,
    this.lifecycleState,
    this.confidence,
    this.isPinned = false,
    this.preArchiveState,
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
  final String semesterId;
  final String? canonicalKey;
  final AssessmentLifecycleState? lifecycleState;
  final ConfidenceTier? confidence;
  final bool isPinned;
  final AssessmentLifecycleState? preArchiveState;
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

  /// Effective lifecycle state honoring explicit state or deriving honestly.
  AssessmentLifecycleState get effectiveLifecycleState {
    if (lifecycleState != null) return lifecycleState!;
    if (submissionStatus == SubmissionStatus.graded || rawScore != null) {
      return AssessmentLifecycleState.graded;
    }
    if (submissionStatus == SubmissionStatus.submitted) {
      return AssessmentLifecycleState.submitted;
    }
    return dateIso == null
        ? AssessmentLifecycleState.undated
        : AssessmentLifecycleState.scheduled;
  }

  /// Effective confidence tier honoring explicit tier or deriving from source.
  ConfidenceTier get effectiveConfidence =>
      confidence ?? ConfidenceTier.defaultForSource(source);

  /// Enforces Honesty Doctrine `INV-02`: inferred fields require provenanceNote.
  bool get satisfiesProvenanceInvariant =>
      effectiveConfidence != ConfidenceTier.inferred ||
      (provenanceNote != null && provenanceNote!.trim().isNotEmpty);

  static final RegExp _wsRe = RegExp(r'\s+');

  int? daysUntil(DateTime refDate) {
    final iso = dateIso;
    if (iso == null) return null;
    final targetDay = parseIsoDateDays(iso);
    if (targetDay != null) {
      return targetDay - daysFromCivil(refDate.year, refDate.month, refDate.day);
    }
    final parsed = DateTime.tryParse(iso);
    if (parsed == null) return null;
    return daysFromCivil(parsed.year, parsed.month, parsed.day) -
        daysFromCivil(refDate.year, refDate.month, refDate.day);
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
    final t = title.trim().toLowerCase().replaceAll(_wsRe, ' ');
    final d = dateIso ?? '';
    return '${source.name}|$c|$t|$d';
  }

  Assessment copyWith({
    String? semesterId,
    String? canonicalKey,
    AssessmentLifecycleState? lifecycleState,
    ConfidenceTier? confidence,
    bool? isPinned,
    AssessmentLifecycleState? preArchiveState,
    bool clearPreArchiveState = false,
    String? courseId,
    String? courseName,
    String? title,
    AssessmentType? type,
    AssessmentSource? source,
    String? dateIso,
    bool clearDateIso = false,
    String? cutoffIso,
    bool clearCutoffIso = false,
    String? startTime,
    bool clearStartTime = false,
    String? endTime,
    bool clearEndTime = false,
    String? room,
    bool clearRoom = false,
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
    semesterId: semesterId ?? this.semesterId,
    canonicalKey: canonicalKey ?? this.canonicalKey,
    lifecycleState: lifecycleState ?? this.lifecycleState,
    confidence: confidence ?? this.confidence,
    isPinned: isPinned ?? this.isPinned,
    preArchiveState: clearPreArchiveState
        ? null
        : (preArchiveState ?? this.preArchiveState),
    courseId: courseId ?? this.courseId,
    courseName: courseName ?? this.courseName,
    title: title ?? this.title,
    type: type ?? this.type,
    source: source ?? this.source,
    dateIso: clearDateIso ? null : (dateIso ?? this.dateIso),
    cutoffIso: clearCutoffIso ? null : (cutoffIso ?? this.cutoffIso),
    startTime: clearStartTime ? null : (startTime ?? this.startTime),
    endTime: clearEndTime ? null : (endTime ?? this.endTime),
    room: clearRoom ? null : (room ?? this.room),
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

  Map<String, dynamic> toJson() => {
    'id': id, 'semesterId': semesterId,
    if (canonicalKey != null) 'canonicalKey': canonicalKey,
    if (lifecycleState != null) 'lifecycleState': lifecycleState!.name,
    if (confidence != null) 'confidence': confidence!.name,
    if (isPinned) 'isPinned': true,
    if (preArchiveState != null) 'preArchiveState': preArchiveState!.name,
    'courseId': courseId, 'courseName': courseName, 'title': title,
    'type': type.name, 'source': source.name, 'dateIso': dateIso,
    'cutoffIso': cutoffIso, 'startTime': startTime, 'endTime': endTime,
    'room': room, 'group': group, 'instructor': instructor,
    'topics': topics, 'warnings': warnings, 'provenanceNote': provenanceNote,
    'sourceUrl': sourceUrl, 'sourceSnippet': sourceSnippet,
    'moodleAssignId': moodleAssignId, 'moodleCmid': moodleCmid,
    'submissionStatus': submissionStatus.name, 'gradingStatus': gradingStatus,
    'rawScore': rawScore, 'maxScore': maxScore, 'weightPercent': weightPercent,
    'feedback': feedback, 'estimatedHours': estimatedHours,
    'updatedAtIso': updatedAtIso,
  };

  factory Assessment.fromJson(Map<String, dynamic> m) => Assessment(
    id: m['id'] as String,
    semesterId: (m['semesterId'] as String?)?.trim().isNotEmpty == true
        ? (m['semesterId'] as String).trim()
        : kDefaultSemesterId,
    canonicalKey: m['canonicalKey'] as String?,
    lifecycleState: m['lifecycleState'] != null
        ? AssessmentLifecycleState.fromString(m['lifecycleState'] as String)
        : null,
    confidence: m['confidence'] != null
        ? ConfidenceTier.fromString(m['confidence'] as String)
        : null,
    isPinned: m['isPinned'] == true || m['isPinned'] == 1,
    preArchiveState: m['preArchiveState'] != null
        ? AssessmentLifecycleState.fromString(m['preArchiveState'] as String)
        : null,
    courseId: m['courseId'] as String?,
    courseName: m['courseName'] as String?,
    title: m['title'] as String,
    type: AssessmentType.fromLabel(m['type'] as String?),
    source: AssessmentSource.fromString(m['source'] as String?),
    dateIso: m['dateIso'] as String?,
    cutoffIso: m['cutoffIso'] as String?,
    startTime: m['startTime'] as String?,
    endTime: m['endTime'] as String?,
    room: m['room'] as String?,
    group: m['group'] as String?,
    instructor: m['instructor'] as String?,
    topics: (m['topics'] as List<dynamic>? ?? const [])
        .map((e) => e.toString())
        .toList(),
    warnings: (m['warnings'] as List<dynamic>? ?? const [])
        .map((e) => e.toString())
        .toList(),
    provenanceNote: m['provenanceNote'] as String?,
    sourceUrl: m['sourceUrl'] as String?,
    sourceSnippet: m['sourceSnippet'] as String?,
    moodleAssignId: (m['moodleAssignId'] as num?)?.toInt(),
    moodleCmid: (m['moodleCmid'] as num?)?.toInt(),
    submissionStatus: SubmissionStatus.fromString(
      m['submissionStatus'] as String?,
    ),
    gradingStatus: m['gradingStatus'] as String?,
    rawScore: (m['rawScore'] as num?)?.toDouble(),
    maxScore: (m['maxScore'] as num?)?.toDouble(),
    weightPercent: (m['weightPercent'] as num?)?.toDouble(),
    feedback: m['feedback'] as String?,
    estimatedHours: (m['estimatedHours'] as num?)?.toDouble(),
    updatedAtIso: m['updatedAtIso'] as String?,
  );
}
