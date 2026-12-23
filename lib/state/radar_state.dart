import '../core/models/models.dart';

class RadarState {
  const RadarState({
    required this.semesterId,
    this.assessments = const [],
    this.evidence = const [],
    this.overrides = const {},
    this.checklistItems = const [],
    this.grades = const [],
    this.forumPosts = const [],
    this.changes = const [],
    this.completedTopics = const {},
    this.customEvents = const [],
  });

  final String semesterId;
  final List<Assessment> assessments;
  final List<AssessmentEvidence> evidence;
  final Map<String, AssessmentOverride> overrides;
  final List<ChecklistItem> checklistItems;
  final List<GradeItem> grades;
  final List<ForumPost> forumPosts;
  final List<ChangeEvent> changes;
  final Set<String> completedTopics;
  final List<CustomCalendarEvent> customEvents;

  RadarState copyWith({
    List<Assessment>? assessments,
    List<AssessmentEvidence>? evidence,
    Map<String, AssessmentOverride>? overrides,
    List<ChecklistItem>? checklistItems,
    List<GradeItem>? grades,
    List<ForumPost>? forumPosts,
    List<ChangeEvent>? changes,
    Set<String>? completedTopics,
    List<CustomCalendarEvent>? customEvents,
  }) => RadarState(
    semesterId: semesterId,
    assessments: assessments ?? this.assessments,
    evidence: evidence ?? this.evidence,
    overrides: overrides ?? this.overrides,
    checklistItems: checklistItems ?? this.checklistItems,
    grades: grades ?? this.grades,
    forumPosts: forumPosts ?? this.forumPosts,
    changes: changes ?? this.changes,
    completedTopics: completedTopics ?? this.completedTopics,
    customEvents: customEvents ?? this.customEvents,
  );
}
