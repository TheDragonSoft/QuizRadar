import '../core/models/models.dart';

class SyncPayload {
  const SyncPayload({
    this.courses = const [],
    this.assessments = const [],
    this.grades = const [],
    this.forumPosts = const [],
    this.errors = const [],
    this.notes = const [],
  });

  final List<Course> courses;
  final List<Assessment> assessments;
  final List<GradeItem> grades;
  final List<ForumPost> forumPosts;
  final List<String> errors;
  final List<String> notes;

  bool get hasErrors => errors.isNotEmpty;
}

abstract class SourceConnector {
  String get id;
  String get displayName;

  Future<SyncPayload> sync({
    required ScheduleData schedule,
    required DateTime nowUtc,
  });
}
