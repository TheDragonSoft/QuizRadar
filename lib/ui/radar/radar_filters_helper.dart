import '../../core/models/models.dart';
import '../../core/plan/event_time_classifier.dart';
import '../../core/plan/planner.dart';
import '../../core/plan/schedule_resolver.dart';
import '../../state/app_controller.dart';
import 'radar_filter_bar.dart';

/// Builds an O(1) lookup map from course ID to [Course].
Map<String, Course> indexCoursesById(List<Course> courses) => {
  for (final c in courses) c.id: c,
};

/// Groups custom checklist rows by `assessmentId` in O(N) once per build.
Map<String, List<ChecklistItem>> indexChecklistByAssessment(
  List<ChecklistItem> items,
) {
  final map = <String, List<ChecklistItem>>{};
  for (final item in items) {
    (map[item.assessmentId] ??= <ChecklistItem>[]).add(item);
  }
  return map;
}

/// Resolves a course in O(1) via [coursesById], falling back to alias scan.
Course? resolveCourseFast(
  String? courseId,
  ScheduleData schedule,
  Map<String, Course>? coursesById,
) {
  if (courseId == null) return null;
  if (coursesById != null) {
    final direct = coursesById[courseId];
    if (direct != null) return direct;
  }
  return schedule.findCourse(courseId);
}

/// Computes `(done, total)` checklist counts for an assessment across synced
/// topics (`completedTopics`) and custom checklist rows (`checklistItems`).
(int done, int total) topicProgressFor(
  Assessment a,
  AppState appState, {
  Map<String, List<ChecklistItem>>? checklistByAssessment,
}) {
  final custom = checklistByAssessment != null
      ? (checklistByAssessment[a.id] ?? const <ChecklistItem>[])
      : appState.checklistItems.where((i) => i.assessmentId == a.id).toList();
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
  List<Assessment>? sortedAssessments,
  Map<String, Course>? coursesById,
}) {
  final q = query.trim().toLowerCase();
  final source = sortedAssessments ?? appState.radarAssessments(now);
  return source.where((a) {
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

    final course = resolveCourseFast(a.courseId, appState.schedule, coursesById);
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
Assessment? findNextUpAssessment(
  AppState appState,
  DateTime now, {
  List<Assessment>? sortedAssessments,
}) {
  final source = sortedAssessments ?? appState.radarAssessments(now);
  for (final a in source) {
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

/// Memoizes expensive O(N log N) / O(N*M) Radar derived slices keyed on input
/// list identity + calendar day (and minute for Today's briefing) so search
/// typing, filter taps, and selection changes never recompute them.
class RadarDerivedCache {
  static const _detector = ConflictDetector();

  List<Course>? _coursesRef;
  Map<String, Course> coursesById = const {};

  List<ChecklistItem>? _checklistRef;
  Map<String, List<ChecklistItem>> checklistByAssessment = const {};

  List<ChangeEvent>? _changesRef;
  List<ChangeEvent> unseenChanges = const [];

  (int, int, int)? _sortDayKey;
  List<Assessment>? _sortAssessRef;
  List<Assessment> sortedAssessments = const [];
  int urgent48h = 0;
  int conflictCount = 0;
  Assessment? nextUp;

  (int, int, int)? _crunchDayKey;
  List<Assessment>? _crunchAssessRef;
  List<Course>? _crunchCoursesRef;
  List<CrunchCluster> crunches = const [];

  (int, int, int)? _collisionDayKey;
  List<Assessment>? _collisionAssessRef;
  List<Course>? _collisionCoursesRef;
  List<ScheduleSlot>? _collisionSlotsRef;
  List<ScheduleException>? _collisionExRef;
  String? _collisionAnchor;
  List<ClassCollision> collisions = const [];

  (int, int, int, int, int)? _briefingMinuteKey;
  List<Course>? _briefingCoursesRef;
  List<ScheduleSlot>? _briefingSlotsRef;
  List<ScheduleException>? _briefingExRef;
  Semester? _briefingSemRef;
  late TodayClassesBriefing todayBriefing;

  void update(AppState appState, DateTime now, {required bool isCompact}) {
    final dayKey = (now.year, now.month, now.day);
    final minuteKey = (now.year, now.month, now.day, now.hour, now.minute);
    final sem = appState.viewingSemester;

    if (!identical(_coursesRef, appState.courses)) {
      _coursesRef = appState.courses;
      coursesById = indexCoursesById(appState.courses);
    }
    if (!identical(_checklistRef, appState.checklistItems)) {
      _checklistRef = appState.checklistItems;
      checklistByAssessment = indexChecklistByAssessment(appState.checklistItems);
    }
    if (!identical(_changesRef, appState.changes)) {
      _changesRef = appState.changes;
      unseenChanges = appState.changes.where((e) => !e.seen).toList();
    }
    if (_sortDayKey != dayKey || !identical(_sortAssessRef, appState.assessments)) {
      _sortDayKey = dayKey;
      _sortAssessRef = appState.assessments;
      sortedAssessments = appState.radarAssessments(now);
      conflictCount = ConflictDetector.countActiveConflicts(appState.assessments, now);
      urgent48h = isCompact ? 0 : countUrgent48h(appState, now);
      nextUp = isCompact
          ? findNextUpAssessment(appState, now, sortedAssessments: sortedAssessments)
          : null;
    } else if (isCompact && nextUp == null && sortedAssessments.isNotEmpty) {
      nextUp = findNextUpAssessment(appState, now, sortedAssessments: sortedAssessments);
    } else if (!isCompact && urgent48h == 0 && appState.assessments.isNotEmpty) {
      urgent48h = countUrgent48h(appState, now);
    }

    if (isCompact) {
      crunches = const [];
      collisions = const [];
      return;
    }

    final anchor = sem?.weekAAnchorIso;
    if (conflictCount > 0) {
      collisions = const [];
      crunches = const [];
    } else {
      if (_collisionDayKey != dayKey ||
          !identical(_collisionAssessRef, appState.assessments) ||
          !identical(_collisionCoursesRef, appState.courses) ||
          !identical(_collisionSlotsRef, appState.slots) ||
          !identical(_collisionExRef, appState.scheduleExceptions) ||
          _collisionAnchor != anchor) {
        _collisionDayKey = dayKey;
        _collisionAssessRef = appState.assessments;
        _collisionCoursesRef = appState.courses;
        _collisionSlotsRef = appState.slots;
        _collisionExRef = appState.scheduleExceptions;
        _collisionAnchor = anchor;
        collisions = _detector.detectClassCollisions(
          assessments: appState.assessments,
          schedule: appState.schedule,
          exceptions: appState.scheduleExceptions,
          refDate: now,
          weekAAnchorIso: anchor,
        );
      }
      if (collisions.isNotEmpty) {
        crunches = const [];
      } else if (_crunchDayKey != dayKey ||
          !identical(_crunchAssessRef, appState.assessments) ||
          !identical(_crunchCoursesRef, appState.courses)) {
        _crunchDayKey = dayKey;
        _crunchAssessRef = appState.assessments;
        _crunchCoursesRef = appState.courses;
        crunches = _detector.detectCrunchClusters(
          appState.assessments,
          refDate: now,
          courses: appState.courses,
        );
      }
    }

    if (_briefingMinuteKey != minuteKey ||
        !identical(_briefingCoursesRef, appState.courses) ||
        !identical(_briefingSlotsRef, appState.slots) ||
        !identical(_briefingExRef, appState.scheduleExceptions) ||
        !identical(_briefingSemRef, sem)) {
      _briefingMinuteKey = minuteKey;
      _briefingCoursesRef = appState.courses;
      _briefingSlotsRef = appState.slots;
      _briefingExRef = appState.scheduleExceptions;
      _briefingSemRef = sem;
      todayBriefing = ScheduleResolver.todayBriefing(
        nowLocal: now,
        courses: appState.courses,
        slots: appState.slots,
        exceptions: appState.scheduleExceptions,
        semester: sem,
      );
    }
  }
}
