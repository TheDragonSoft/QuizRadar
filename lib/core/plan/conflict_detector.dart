import '../models/models.dart';
import '../util/iso_date_fast.dart';
import 'conflict_models.dart';

export 'conflict_models.dart';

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
    if (assessments.isEmpty || schedule.slots.isEmpty) return const [];
    final refDay = daysFromCivil(refDate.year, refDate.month, refDate.day);
    final anchorMonday = parseWeekAAnchorMonday(weekAAnchorIso);
    final courseNames = <String, String>{
      for (final c in schedule.courses)
        Course.normalizeCourseCode(c.id): c.displayName,
    };

    final slotsByDay = List<List<_IndexedSlot>>.generate(7, (_) => []);
    final slotById = <String, _IndexedSlot>{};
    for (final slot in schedule.slots) {
      final normCid = Course.normalizeCourseCode(slot.courseId);
      final course = schedule.findCourse(slot.courseId);
      final canonNorm = course != null ? Course.normalizeCourseCode(course.id) : null;
      final indexed = (
        slot: slot,
        normCid: normCid,
        canonNorm: canonNorm,
        course: course,
        startMin: _parseMinutes(slot.startTime),
        endMin: _parseMinutes(slot.endTime),
      );
      slotById[slot.id] = indexed;
      if (slot.dayIndex >= 0 && slot.dayIndex < 7) {
        slotsByDay[slot.dayIndex].add(indexed);
      }
    }

    final exByDate = <String, Map<String, ScheduleException>>{};
    final extraByDate = <String, List<(_IndexedSlot, ScheduleException)>>{};
    for (final ex in exceptions) {
      (exByDate[ex.dateIso] ??= {})[ex.slotId] = ex;
      if (ex.kind == ScheduleExceptionKind.extraSession) {
        final s = slotById[ex.slotId];
        if (s != null) (extraByDate[ex.dateIso] ??= []).add((s, ex));
      }
    }

    const dayShorts = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
    final collisions = <ClassCollision>[];

    for (final a in assessments) {
      if (_isClosed(a) || a.type == AssessmentType.assignment) continue;
      final dateIso = a.dateIso;
      final startStr = a.startTime;
      if (dateIso == null || startStr == null) continue; // INV-01
      final aStartMin = _parseMinutes(startStr);
      if (aStartMin == null) continue;
      final aEndMin = _parseMinutes(a.endTime);
      if (a.type == AssessmentType.onlineQuiz &&
          aEndMin != null &&
          (aEndMin - aStartMin >= 240 || aEndMin == 23 * 60 + 59)) {
        continue;
      }
      var targetDay = parseIsoDateDays(dateIso);
      if (targetDay == null) {
        final dt = DateTime.tryParse(dateIso);
        if (dt == null) continue;
        targetDay = daysFromCivil(dt.year, dt.month, dt.day);
      }
      if (targetDay < refDay) continue;

      final dow = (targetDay + 4) % 7;
      final daySlots = slotsByDay[dow];
      final extras = extraByDate[dateIso];
      if (daySlots.isEmpty && extras == null) continue;

      final parity = weekParityForEpochDay(targetDay, anchorMondayDay: anchorMonday);
      final dayEx = exByDate[dateIso];
      final aNormId = a.courseId != null ? Course.normalizeCourseCode(a.courseId!) : null;
      final aCourse = schedule.findCourse(a.courseId);
      final aCanonNorm = aCourse != null ? Course.normalizeCourseCode(aCourse.id) : null;
      String? aCourseName;
      String? aLabel;

      void checkSlot(_IndexedSlot s, ScheduleException? ex, bool isExtra) {
        if (!isExtra &&
            s.slot.weekParity != WeekParity.every &&
            s.slot.weekParity != parity) {
          return;
        }
        if (ex?.kind == ScheduleExceptionKind.cancelled) return;
        if (aNormId != null && s.normCid == aNormId) return;
        if (aCourse != null &&
            s.course != null &&
            (aCanonNorm == s.canonNorm ||
                (aCourse.moodleId != null && aCourse.moodleId == s.course!.moodleId))) {
          return;
        }

        final effStartStr = ex?.newStartTime ?? s.slot.startTime;
        final effEndStr = ex?.newEndTime ?? s.slot.endTime;
        final sStart = ex?.newStartTime != null ? _parseMinutes(effStartStr) : s.startMin;
        final sEnd = ex?.newEndTime != null ? _parseMinutes(effEndStr) : s.endMin;
        if (sStart == null || sEnd == null || sEnd <= sStart) return;

        int? overlap;
        final bool collides;
        if (aEndMin != null && aEndMin > aStartMin) {
          final startMax = aStartMin > sStart ? aStartMin : sStart;
          final endMin = aEndMin < sEnd ? aEndMin : sEnd;
          collides = startMax < endMin;
          if (collides) overlap = endMin - startMax;
        } else {
          collides = aStartMin >= sStart && aStartMin < sEnd;
          overlap = null;
        }
        if (!collides) return;

        aCourseName ??= aCourse?.displayName ??
            (aNormId != null ? courseNames[aNormId] : null) ??
            a.courseName ??
            a.title;
        aLabel ??= (aCourseName == a.title ||
                a.title.toLowerCase().startsWith(aCourseName!.toLowerCase()))
            ? a.title
            : '$aCourseName ${a.title}';
        final sCourseName = courseNames[s.normCid] ?? s.slot.courseId;
        final sKind = (s.slot.slotType ?? 'class').trim().toLowerCase();
        final dayShort = dayShorts[dow];
        collisions.add(
          ClassCollision(
            assessmentId: a.id,
            assessmentTitle: a.title,
            assessmentCourseName: aCourseName!,
            slotId: s.slot.id,
            slotCourseName: sCourseName,
            slotKind: sKind,
            dateIso: dateIso,
            assessmentStartTime: startStr,
            assessmentEndTime: a.endTime,
            slotStartTime: effStartStr,
            slotEndTime: effEndStr,
            overlapMinutes: overlap,
            summary:
                '$aLabel ($dayShort $startStr) overlaps $sCourseName $sKind ($dayShort $effStartStr–$effEndStr)',
          ),
        );
      }

      for (final s in daySlots) {
        final ex = dayEx?[s.slot.id];
        checkSlot(s, ex, ex?.kind == ScheduleExceptionKind.extraSession);
      }
      if (extras != null) {
        for (final pair in extras) {
          if (pair.$1.slot.dayIndex == dow) continue;
          checkSlot(pair.$1, pair.$2, true);
        }
      }
    }
    return collisions;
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
    final iso = a.dateIso;
    if (iso == null) return null;
    final d = parseStrictIsoDateUtc(iso) ?? DateTime.tryParse(iso);
    if (d == null) return null;
    final mins = _parseMinutes(a.startTime) ?? 540;
    return DateTime.utc(d.year, d.month, d.day, mins ~/ 60, mins % 60);
  }

  static int? _parseMinutes(String? hhmm) => parseClockMinutesStrict(hhmm);
}

typedef _IndexedSlot = ({
  ScheduleSlot slot, String normCid, String? canonNorm,
  Course? course, int? startMin, int? endMin,
});
