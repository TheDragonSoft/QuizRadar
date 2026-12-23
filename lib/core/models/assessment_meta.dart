import 'assessment_enums.dart';

enum AssessmentLifecycleState {
  detected('Pending'),
  scheduled('Scheduled'),
  undated('No date'),
  conflicted('Conflict'),
  submitted('Submitted'),
  graded('Graded'),
  dismissed('Dismissed'),
  archived('Archived');

  const AssessmentLifecycleState(this.label);
  final String label;

  static AssessmentLifecycleState fromString(String? raw) => values.firstWhere(
    (v) => v.name == raw,
    orElse: () => AssessmentLifecycleState.scheduled,
  );
}

enum ConfidenceTier {
  verified('Verified', 'From Moodle or calendar feed'),
  corroborated('Confirmed', 'Confirmed by multiple sources'),
  inferred('Inferred', 'Estimated from announcement or timetable'),
  manual('Manual', 'Added by you'),
  conflicted('Conflict', 'Sources disagree on details');

  const ConfidenceTier(this.label, this.description);
  final String label;
  final String description;

  static ConfidenceTier fromString(String? raw) => values.firstWhere(
    (v) => v.name == raw,
    orElse: () => ConfidenceTier.inferred,
  );

  static ConfidenceTier defaultForSource(AssessmentSource source) =>
      switch (source) {
        AssessmentSource.moodle || AssessmentSource.ics =>
          ConfidenceTier.verified,
        AssessmentSource.manual => ConfidenceTier.manual,
        AssessmentSource.gmail || AssessmentSource.syllabusAi =>
          ConfidenceTier.inferred,
      };
}

/// Per-source evidence record backing one canonical `Assessment` (`03-DOMAIN-AND-DATA.md`).
class AssessmentEvidence {
  const AssessmentEvidence({
    required this.id,
    required this.assessmentId,
    required this.source,
    required this.observedAtIso,
    this.externalId,
    this.extractedDateIso,
    this.extractedTime,
    this.extractedRoom,
    this.sourceUrl,
    this.snippet,
    this.isConflicting = false,
  });

  final String id;
  final String assessmentId;
  final AssessmentSource source;
  final String? externalId;
  final String? extractedDateIso;
  final String? extractedTime;
  final String? extractedRoom;
  final String? sourceUrl;
  final String? snippet;
  final String observedAtIso;
  final bool isConflicting;

  AssessmentEvidence copyWith({
    String? assessmentId,
    bool? isConflicting,
    String? extractedDateIso,
    String? extractedTime,
    String? extractedRoom,
    String? sourceUrl,
    String? snippet,
    String? observedAtIso,
  }) => AssessmentEvidence(
    id: id,
    assessmentId: assessmentId ?? this.assessmentId,
    source: source,
    externalId: externalId,
    extractedDateIso: extractedDateIso ?? this.extractedDateIso,
    extractedTime: extractedTime ?? this.extractedTime,
    extractedRoom: extractedRoom ?? this.extractedRoom,
    sourceUrl: sourceUrl ?? this.sourceUrl,
    snippet: snippet ?? this.snippet,
    observedAtIso: observedAtIso ?? this.observedAtIso,
    isConflicting: isConflicting ?? this.isConflicting,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'assessmentId': assessmentId,
    'source': source.name,
    if (externalId != null) 'externalId': externalId,
    if (extractedDateIso != null) 'extractedDateIso': extractedDateIso,
    if (extractedTime != null) 'extractedTime': extractedTime,
    if (extractedRoom != null) 'extractedRoom': extractedRoom,
    if (sourceUrl != null) 'sourceUrl': sourceUrl,
    if (snippet != null) 'snippet': snippet,
    'observedAtIso': observedAtIso,
    'isConflicting': isConflicting,
  };

  factory AssessmentEvidence.fromJson(Map<String, dynamic> json) =>
      AssessmentEvidence(
        id: (json['id'] as String).trim(),
        assessmentId:
            (json['assessmentId'] ?? json['assessment_id'] ?? '') as String,
        source: AssessmentSource.fromString(json['source'] as String?),
        externalId: (json['externalId'] ?? json['external_id']) as String?,
        extractedDateIso:
            (json['extractedDateIso'] ?? json['extracted_date_iso']) as String?,
        extractedTime:
            (json['extractedTime'] ?? json['extracted_time']) as String?,
        extractedRoom:
            (json['extractedRoom'] ?? json['extracted_room']) as String?,
        sourceUrl: (json['sourceUrl'] ?? json['source_url']) as String?,
        snippet: json['snippet'] as String?,
        observedAtIso:
            (json['observedAtIso'] ?? json['observed_at_iso'] ?? '') as String,
        isConflicting:
            json['isConflicting'] == true || json['is_conflicting'] == 1,
      );
}

/// Guarantees user-edited fields & notes survive every future sync (`INV-04`).
class AssessmentOverride {
  const AssessmentOverride({
    required this.assessmentId,
    required this.updatedAtIso,
    this.overriddenFields = const {},
    this.userNotes,
  });

  final String assessmentId;
  final Map<String, dynamic> overriddenFields;
  final String? userNotes;
  final String updatedAtIso;

  bool hasOverride(String fieldName) => overriddenFields.containsKey(fieldName);

  AssessmentOverride copyWith({
    Map<String, dynamic>? overriddenFields,
    String? userNotes,
    bool clearUserNotes = false,
    String? updatedAtIso,
  }) => AssessmentOverride(
    assessmentId: assessmentId,
    overriddenFields: overriddenFields ?? this.overriddenFields,
    userNotes: clearUserNotes ? null : (userNotes ?? this.userNotes),
    updatedAtIso: updatedAtIso ?? this.updatedAtIso,
  );

  Map<String, dynamic> toJson() => {
    'assessmentId': assessmentId,
    'overriddenFields': overriddenFields,
    if (userNotes != null) 'userNotes': userNotes,
    'updatedAtIso': updatedAtIso,
  };

  factory AssessmentOverride.fromJson(Map<String, dynamic> json) =>
      AssessmentOverride(
        assessmentId:
            (json['assessmentId'] ?? json['assessment_id'] ?? '') as String,
        overriddenFields: Map<String, dynamic>.from(
          json['overriddenFields'] as Map? ?? const {},
        ),
        userNotes: (json['userNotes'] ?? json['user_notes']) as String?,
        updatedAtIso:
            (json['updatedAtIso'] ?? json['updated_at_iso'] ?? '') as String,
      );
}

/// Persistent study checklist item for an assessment (migrated from v6 `completed_topics`).
class ChecklistItem {
  const ChecklistItem({
    required this.id,
    required this.assessmentId,
    required this.topicKey,
    required this.text,
    this.isDone = false,
    this.sortOrder = 0,
  });

  final String id;
  final String assessmentId;
  final String topicKey;
  final String text;
  final bool isDone;
  final int sortOrder;

  ChecklistItem copyWith({
    String? assessmentId,
    String? text,
    bool? isDone,
    int? sortOrder,
  }) => ChecklistItem(
    id: id,
    assessmentId: assessmentId ?? this.assessmentId,
    topicKey: topicKey,
    text: text ?? this.text,
    isDone: isDone ?? this.isDone,
    sortOrder: sortOrder ?? this.sortOrder,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'assessmentId': assessmentId,
    'topicKey': topicKey,
    'text': text,
    'isDone': isDone,
    'sortOrder': sortOrder,
  };

  factory ChecklistItem.fromJson(Map<String, dynamic> json) => ChecklistItem(
    id: (json['id'] as String).trim(),
    assessmentId:
        (json['assessmentId'] ?? json['assessment_id'] ?? '') as String,
    topicKey: (json['topicKey'] ?? json['topic_key'] ?? '') as String,
    text: (json['text'] ?? json['label'] ?? '') as String,
    isDone: json['isDone'] == true || json['is_done'] == 1,
    sortOrder: (json['sortOrder'] ?? json['sort_order'] ?? 0) as int,
  );
}
