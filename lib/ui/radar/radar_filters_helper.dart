import '../../core/models/models.dart';
import '../../core/plan/event_time_classifier.dart';
import '../../core/plan/planner.dart';
import '../../state/app_controller.dart';
import 'radar_filter_bar.dart';

/// Computes `(done, total)` checklist counts for an assessment across synced
/// topics (`completedTopics`) and custom checklist rows (`checklistItems`).
(int done, int total) topicProgressFor(Assessment a, AppState appState) {
  final custom = appState.checklistItems.where((i) => i.assessmentId == a.id).toList();
  final total = a.topics.length + custom.length;
  if (total == 0) return (0, 0);
  var done = 0;
  for (final t in a.topics) {
    if (appState.completedTopics.contains(topicKeyFor(a.id, t))) done++;
  }
  for (final item in custom) {
    if (item.isDone) done++;
  }
  return (done, total);
}

/// Pure Radar assessment filtering & Next-Up selection helpers (`UC-04.1`–`04.2`).
List<Assessment> filterRadarAssessments({
  required AppState appState,
  required DateTime now,
  required RadarTimeBucket bucket,
  required RadarTypeFilter typeFilter,
  required String? courseFilter,
  required String query,
}) {
  final q = query.trim().toLowerCase();
  return appState.radarAssessments(now).where((a) {
    final life = a.effectiveLifecycleState;
    final days = a.daysUntil(now);
    final bucketOk = typeFilter == RadarTypeFilter.conflicts
        ? ConflictDetector.isActiveConflict(a, now)
        : switch (bucket) {
            RadarTimeBucket.upcoming => life != AssessmentLifecycleState.dismissed && a.isUpcomingAt(now),
            RadarTimeBucket.next48h => life != AssessmentLifecycleState.dismissed && days != null && days >= 0 && days <= 2,
            RadarTimeBucket.thisWeek => life != AssessmentLifecycleState.dismissed && days != null && days >= 0 && days <= 7,
            RadarTimeBucket.undated => life != AssessmentLifecycleState.dismissed && classifyAssessmentTime(a) == EventTimeKind.undated,
            RadarTimeBucket.past => life != AssessmentLifecycleState.dismissed && !a.isUpcomingAt(now) && classifyAssessmentTime(a) != EventTimeKind.undated,
            RadarTimeBucket.dismissed => life == AssessmentLifecycleState.dismissed,
          };
    if (!bucketOk) return false;
    if (courseFilter != null && a.courseId != courseFilter) return false;

    final typeOk = switch (typeFilter) {
      RadarTypeFilter.all => true,
      RadarTypeFilter.quizzes => a.type == AssessmentType.classQuiz || a.type == AssessmentType.onlineQuiz,
      RadarTypeFilter.exams => a.type == AssessmentType.midtermExam || a.type == AssessmentType.finalExam,
      RadarTypeFilter.labs => a.type == AssessmentType.labAssessment,
      RadarTypeFilter.assignments => a.type == AssessmentType.assignment,
      RadarTypeFilter.conflicts => ConflictDetector.isActiveConflict(a, now),
    };
    if (!typeOk) return false;
    if (q.isEmpty) return true;

    final course = appState.schedule.findCourse(a.courseId);
    final hay = [
      a.title,
      a.courseId ?? '',
      a.courseName ?? '',
      course?.displayName ?? '',
      ...?course?.aliases,
      a.room ?? '',
      ...a.topics,
      appState.overrides[a.id]?.userNotes ?? '',
    ].join(' ').toLowerCase();
    return hay.contains(q);
  }).toList();
}

/// Returns the highest-priority active upcoming assessment for the Hero spotlight.
Assessment? findNextUpAssessment(AppState appState, DateTime now) {
  for (final a in appState.radarAssessments(now)) {
    final l = a.effectiveLifecycleState;
    if (l != AssessmentLifecycleState.dismissed &&
        l != AssessmentLifecycleState.submitted &&
        l != AssessmentLifecycleState.graded &&
        a.isUpcomingAt(now)) {
      return a;
    }
  }
  return null;
}

/// Counts active upcoming assessments due within 48 hours.
int countUrgent48h(AppState appState, DateTime now) => appState.assessments.where((a) {
  final l = a.effectiveLifecycleState;
  if (l == AssessmentLifecycleState.dismissed ||
      l == AssessmentLifecycleState.submitted ||
      l == AssessmentLifecycleState.graded) {
    return false;
  }
  final d = a.daysUntil(now);
  return d != null && d >= 0 && d <= 2;
}).length;
