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

/// Pure-Dart N-way 48h crunch & cross-course class collision engine (`UC-08.6`).
class ConflictDetector {
  const ConflictDetector();

  static const int _maxCrunchGapMinutes = 48 * 60;

  static bool _isClosed(Assessment a) {
    final st = a.effectiveLifecycleState;
    return st == AssessmentLifecycleState.dismissed ||
        st == AssessmentLifecycleState.submitted ||
        st == AssessmentLifecycleState.archived ||
        a.lifecycleState == AssessmentLifecycleState.graded ||
        a.submissionStatus == SubmissionStatus.submitted ||
        a.submissionStatus == SubmissionStatus.graded;
  }

  static bool isActiveConflict(Assessment a, DateTime refDate) {
    if (_isClosed(a)) return false;
    if (a.effectiveLifecycleState != AssessmentLifecycleState.conflicted &&
        a.effectiveConfidence != ConfidenceTier.conflicted) {
      return false;
    }
    final d = a.daysUntil(refDate);
    return d == null || d >= 0;
  }

  static int countActiveConflicts(List<Assessment> assessments, DateTime refDate) =>
      assessments.where((a) => isActiveConflict(a, refDate)).length;

  static bool _isActiveUpcoming(Assessment a, DateTime refDate) {
    if (_isClosed(a)) return false;
    final d = a.daysUntil(refDate);
    return d != null && d >= 0;
  }

  /// Detects N-way connected 48-hour crunch clusters (catching 3+ exam crunches).
  List<CrunchCluster> detectCrunchClusters(
    List<Assessment> assessments, {
    required DateTime refDate,
    List<Course> courses = const [],
  }) {
    final courseNames = {
      for (final c in courses) Course.normalizeCourseCode(c.id): c.displayName,
    };
    final dated = <(Assessment, DateTime)>[];
    for (final a in assessments) {
      if (!_isActiveUpcoming(a, refDate)) continue;
      final dt = _assessmentStartDateTime(a);
      if (dt != null) dated.add((a, dt));
    }
    if (dated.length < 2) return const [];
    dated.sort((a, b) => a.$2.compareTo(b.$2));

    final clusters = <CrunchCluster>[];
    var bucket = <(Assessment, DateTime)>[dated.first];

    void flushBucket() {
      if (bucket.length < 2) return;
      final items = [for (final p in bucket) p.$1];
      final spanMinutes = bucket.last.$2.difference(bucket.first.$2).inMinutes.abs();
      final spanHours = (spanMinutes / 60).ceil();

      final baseNames = <String>[
        for (final a in items)
          (a.courseId != null ? courseNames[Course.normalizeCourseCode(a.courseId!)] : null) ??
              a.courseName ??
              a.title,
      ];
      final counts = <String, int>{};
      for (final n in baseNames) {
        counts[n] = (counts[n] ?? 0) + 1;
      }
      final labels = <String>[
        for (var i = 0; i < items.length; i++)
          (counts[baseNames[i]] ?? 0) > 1 && baseNames[i] != items[i].title
              ? '${baseNames[i]} (${items[i].title})'
              : baseNames[i],
      ];

      clusters.add(
        CrunchCluster(
          id: 'crunch_${items.map((a) => a.id).join('_')}',
          assessments: items,
          spanHours: spanHours,
          windowStartIso: items.first.dateIso!,
          windowEndIso: items.last.dateIso!,
          summary: _formatCrunchSummary(items.length, spanHours, labels),
        ),
      );
    }

    for (var i = 1; i < dated.length; i++) {
      final gapMinutes = dated[i].$2.difference(bucket.last.$2).inMinutes.abs();
      if (gapMinutes <= _maxCrunchGapMinutes) {
        bucket.add(dated[i]);
      } else {
        flushBucket();
        bucket = [dated[i]];
      }
    }
    flushBucket();
    return clusters;
  }

  /// Detects cross-course collisions between timed upcoming assessments and
  /// active weekly `ScheduleSlot`s (applying `WeekParity` & `ScheduleException`s).
  List<ClassCollision> detectClassCollisions({
    required List<Assessment> assessments,
    required ScheduleData schedule,
    required DateTime refDate,
    List<ScheduleException> exceptions = const [],
    String? weekAAnchorIso,
  }) {
    final courseNames = {
      for (final c in schedule.courses) Course.normalizeCourseCode(c.id): c.displayName,
    };
    final exBySlotDate = <String, ScheduleException>{
      for (final ex in exceptions) '${ex.slotId}|${ex.dateIso}': ex,
    };
    final collisions = <ClassCollision>[];

    for (final a in assessments) {
      if (!_isActiveUpcoming(a, refDate)) continue;
      if (a.type == AssessmentType.assignment) continue;
      if (a.dateIso == null || a.startTime == null) continue; // INV-01
      final aStartMin = _parseMinutes(a.startTime);
      if (aStartMin == null) continue;
      final aEndMin = _parseMinutes(a.endTime);
      if (a.type == AssessmentType.onlineQuiz &&
          aEndMin != null &&
          (aEndMin - aStartMin >= 240 || aEndMin == 23 * 60 + 59)) {
        continue;
      }
      final date = DateTime.tryParse(a.dateIso!);
      if (date == null) continue;

      final dow = date.weekday == DateTime.sunday ? 0 : date.weekday;
      final parity = weekParityForSemesterDate(date, weekAAnchorIso: weekAAnchorIso);
      final aCourse = schedule.findCourse(a.courseId);
      final aCourseName = aCourse?.displayName ??
          (a.courseId != null ? courseNames[Course.normalizeCourseCode(a.courseId!)] : null) ??
          a.courseName ??
          a.title;
      final aLabel = (aCourseName == a.title ||
              a.title.toLowerCase().startsWith(aCourseName.toLowerCase()))
          ? a.title
          : '$aCourseName ${a.title}';

      for (final slot in schedule.slots) {
        if (_isSameCourse(a.courseId, aCourse, slot.courseId, schedule)) continue;
        final ex = exBySlotDate['${slot.id}|${a.dateIso}'];
        final isExtraOnDate = ex?.kind == ScheduleExceptionKind.extraSession;
        if (!isExtraOnDate) {
          if (slot.dayIndex != dow) continue;
          if (slot.weekParity != WeekParity.every && slot.weekParity != parity) continue;
        }
        if (ex?.kind == ScheduleExceptionKind.cancelled) continue;

        final effStartStr = ex?.newStartTime ?? slot.startTime;
        final effEndStr = ex?.newEndTime ?? slot.endTime;
        final sStart = _parseMinutes(effStartStr);
        final sEnd = _parseMinutes(effEndStr);
        if (sStart == null || sEnd == null || sEnd <= sStart) continue;

        int? overlap;
        bool collides;
        if (aEndMin != null && aEndMin > aStartMin) {
          final startMax = aStartMin > sStart ? aStartMin : sStart;
          final endMin = aEndMin < sEnd ? aEndMin : sEnd;
          collides = startMax < endMin;
          if (collides) overlap = endMin - startMax;
        } else {
          collides = aStartMin >= sStart && aStartMin < sEnd;
          overlap = null;
        }

        if (collides) {
          final sCourseName = courseNames[Course.normalizeCourseCode(slot.courseId)] ?? slot.courseId;
          final sKind = (slot.slotType ?? 'class').trim().toLowerCase();
          final dayShort = const ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'][dow];
          final summary =
              '$aLabel ($dayShort ${a.startTime}) overlaps $sCourseName $sKind ($dayShort $effStartStr–$effEndStr)';
          collisions.add(
            ClassCollision(
              assessmentId: a.id,
              assessmentTitle: a.title,
              assessmentCourseName: aCourseName,
              slotId: slot.id,
              slotCourseName: sCourseName,
              slotKind: sKind,
              dateIso: a.dateIso!,
              assessmentStartTime: a.startTime!,
              assessmentEndTime: a.endTime,
              slotStartTime: effStartStr,
              slotEndTime: effEndStr,
              overlapMinutes: overlap,
              summary: summary,
            ),
          );
        }
      }
    }
    return collisions;
  }

  static bool _isSameCourse(String? aId, Course? aCourse, String sId, ScheduleData schedule) {
    if (aId != null && Course.normalizeCourseCode(sId) == Course.normalizeCourseCode(aId)) return true;
    final sCourse = schedule.findCourse(sId);
    if (aCourse == null || sCourse == null) return false;
    return Course.normalizeCourseCode(aCourse.id) == Course.normalizeCourseCode(sCourse.id) ||
        (aCourse.moodleId != null && aCourse.moodleId == sCourse.moodleId);
  }

  static String _formatCrunchSummary(int count, int spanHours, List<String> names) {
    final prefix = spanHours <= 48
        ? '$count assessments within 48 hours: '
        : '$count back-to-back assessments over ${(spanHours / 24).ceil()} days: ';
    if (names.length <= 2) return '$prefix${names.join(' and ')}';
    if (names.length == 3) return '$prefix${names[0]}, ${names[1]}, and ${names[2]}';
    return '$prefix${names[0]}, ${names[1]}, and ${names.length - 2} more';
  }

  static DateTime? _assessmentStartDateTime(Assessment a) {
    if (a.dateIso == null) return null;
    final d = DateTime.tryParse(a.dateIso!);
    if (d == null) return null;
    final mins = _parseMinutes(a.startTime);
    return DateTime.utc(d.year, d.month, d.day, (mins ?? 540) ~/ 60, (mins ?? 540) % 60);
  }

  static int? _parseMinutes(String? hhmm) {
    if (hhmm == null || !hhmm.contains(':')) return null;
    final parts = hhmm.trim().split(':');
    if (parts.length != 2) return null;
    final h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) return null;
    return h * 60 + m;
  }
}
