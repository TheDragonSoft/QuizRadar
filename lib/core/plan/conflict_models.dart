import '../models/models.dart';

/// Connected cluster of >= 2 upcoming active assessments within 48 hours (`UC-08.6`).
class CrunchCluster {
  const CrunchCluster({
    required this.id,
    required this.assessments,
    required this.spanHours,
    required this.windowStartIso,
    required this.windowEndIso,
    required this.summary,
  });

  final String id;
  final List<Assessment> assessments;
  final int spanHours;
  final String windowStartIso;
  final String windowEndIso;
  final String summary;
}

/// Cross-course overlap between a timed assessment and another course's active
/// scheduled class slot (`UC-08.6`), respecting `WeekParity` & `ScheduleException`s.
class ClassCollision {
  const ClassCollision({
    required this.assessmentId,
    required this.assessmentTitle,
    required this.assessmentCourseName,
    required this.slotId,
    required this.slotCourseName,
    required this.slotKind,
    required this.dateIso,
    required this.assessmentStartTime,
    this.assessmentEndTime,
    required this.slotStartTime,
    required this.slotEndTime,
    this.overlapMinutes,
    required this.summary,
  });

  final String assessmentId;
  final String assessmentTitle;
  final String assessmentCourseName;
  final String slotId;
  final String slotCourseName;
  final String slotKind;
  final String dateIso;
  final String assessmentStartTime;
  final String? assessmentEndTime;
  final String slotStartTime;
  final String slotEndTime;

  /// Nullable per `INV-01`: remains `null` when `assessmentEndTime == null`.
  final int? overlapMinutes;
  final String summary;
}
