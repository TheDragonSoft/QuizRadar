import '../models/models.dart';
import '../util/iso_date_fast.dart';

/// Confidence tier for an OCR/AI-extracted timetable slot (`UC-07.3`).
enum OcrSlotConfidence {
  high('High confidence'),
  needsReview('Needs review');

  const OcrSlotConfidence(this.label);
  final String label;
}

/// Specific, honest reason why a slot is flagged for student review.
enum OcrReviewReason {
  missingRoom('Room missing'),
  ambiguousCourseCode('Check course code'),
  inferredDay('Day inferred from row above'),
  fuzzyTimeNormalization('Check time'),
  unknownCourseLegend('Full course name not found');

  const OcrReviewReason(this.label);
  final String label;
}

/// Strategy when committing a reviewed timetable draft to SQLite (`UC-07.4`).
enum TimetableCommitMode {
  merge('Merge into current schedule'),
  replace('Replace current weekly slots');

  const TimetableCommitMode(this.label);
  final String label;
}

class ScoredOcrSlot {
  const ScoredOcrSlot({
    required this.slot,
    required this.confidence,
    this.reasons = const [],
  });

  final ScheduleSlot slot;
  final OcrSlotConfidence confidence;
  final List<OcrReviewReason> reasons;

  bool get needsReview => confidence == OcrSlotConfidence.needsReview;

  ScoredOcrSlot copyWith({
    ScheduleSlot? slot,
    OcrSlotConfidence? confidence,
    List<OcrReviewReason>? reasons,
  }) => ScoredOcrSlot(
    slot: slot ?? this.slot,
    confidence: confidence ?? this.confidence,
    reasons: reasons ?? this.reasons,
  );
}

class SlotOverlapWarning {
  const SlotOverlapWarning({
    required this.dayIndex,
    required this.slotAId,
    required this.slotBId,
    required this.summary,
  });

  final int dayIndex;
  final String slotAId;
  final String slotBId;
  final String summary;
}

class TimetableDraft {
  const TimetableDraft({
    required this.courses,
    required this.slots,
    required this.droppedRows,
    required this.modelUsed,
    this.semesterName,
  });

  final List<Course> courses;
  final List<ScoredOcrSlot> slots;
  final int droppedRows;
  final String modelUsed;
  final String? semesterName;

  List<ScoredOcrSlot> get reviewSlots =>
      slots.where((s) => s.needsReview).toList();
  List<ScoredOcrSlot> get verifiedSlots =>
      slots.where((s) => !s.needsReview).toList();

  List<SlotOverlapWarning> detectOverlaps() =>
      OcrConfidenceScorer.detectOverlaps(
        [for (final s in slots) s.slot],
        courses,
      );

  ScheduleData toScheduleData() => ScheduleData(
    semester: semesterName,
    courses: courses,
    slots: [for (final s in slots) s.slot],
  );
}

/// Pure confidence scorer and live overlap detector for timetable imports (`UC-07.3`).
class OcrConfidenceScorer {
  static const _days = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];

  static ScoredOcrSlot scoreSlot({
    required ScheduleSlot slot,
    required Set<String> legendCourseIds,
    bool dayInferred = false,
    bool timeNormalized = false,
    bool courseFuzzyMatched = false,
  }) {
    final reasons = <OcrReviewReason>[];
    if (slot.room == null || slot.room!.trim().isEmpty) {
      reasons.add(OcrReviewReason.missingRoom);
    }
    if (courseFuzzyMatched) {
      reasons.add(OcrReviewReason.ambiguousCourseCode);
    }
    if (dayInferred) {
      reasons.add(OcrReviewReason.inferredDay);
    }
    if (timeNormalized) {
      reasons.add(OcrReviewReason.fuzzyTimeNormalization);
    }
    if (legendCourseIds.isNotEmpty && !legendCourseIds.contains(slot.courseId)) {
      reasons.add(OcrReviewReason.unknownCourseLegend);
    }
    return ScoredOcrSlot(
      slot: slot,
      confidence: reasons.isEmpty
          ? OcrSlotConfidence.high
          : OcrSlotConfidence.needsReview,
      reasons: reasons,
    );
  }

  /// Scores slots produced by a VLM/JSON backend where OCR flags are absent.
  static List<ScoredOcrSlot> scoreExtractedSchedule(ScheduleData schedule) {
    final namedLegend = {
      for (final c in schedule.courses)
        if (c.name.trim().isNotEmpty && c.name.trim() != c.id.trim()) c.id,
    };
    return [
      for (final s in schedule.slots)
        scoreSlot(slot: s, legendCourseIds: namedLegend),
    ];
  }

  /// Detects same-day overlapping class slots in O(S log S) via sweep-line
  /// (honoring alternating `WeekParity` so Week A + Week B in the same block
  /// do NOT produce a false alarm).
  static List<SlotOverlapWarning> detectOverlaps(
    List<ScheduleSlot> slots,
    List<Course> courses,
  ) {
    if (slots.length < 2) return const [];
    final courseName = {for (final c in courses) c.id: c.displayName};
    final byDay = List<List<({ScheduleSlot slot, int start, int end})>>.generate(
      7,
      (_) => [],
    );
    for (final s in slots) {
      final start = toMinutes(s.startTime);
      final end = toMinutes(s.endTime);
      if (start == null || end == null || end <= start) continue;
      byDay[s.dayIndex.clamp(0, 6)].add((slot: s, start: start, end: end));
    }

    final warnings = <SlotOverlapWarning>[];
    for (var dayIdx = 0; dayIdx < 7; dayIdx++) {
      final daySlots = byDay[dayIdx];
      if (daySlots.length < 2) continue;
      daySlots.sort((a, b) {
        final cmp = a.start.compareTo(b.start);
        return cmp != 0 ? cmp : a.end.compareTo(b.end);
      });
      final dayLabel = _days[dayIdx];
      for (var i = 0; i < daySlots.length; i++) {
        final a = daySlots[i];
        for (var j = i + 1; j < daySlots.length; j++) {
          final b = daySlots[j];
          if (b.start >= a.end) break;
          if (!_parityOverlaps(a.slot.weekParity, b.slot.weekParity)) continue;
          final nameA = courseName[a.slot.courseId] ?? a.slot.courseId;
          final nameB = courseName[b.slot.courseId] ?? b.slot.courseId;
          warnings.add(
            SlotOverlapWarning(
              dayIndex: a.slot.dayIndex,
              slotAId: a.slot.id,
              slotBId: b.slot.id,
              summary:
                  '$dayLabel ${a.slot.startTime}–${a.slot.endTime}: $nameA overlaps $nameB (${b.slot.startTime}–${b.slot.endTime})',
            ),
          );
        }
      }
    }
    return warnings;
  }

  static bool _parityOverlaps(WeekParity a, WeekParity b) {
    if (a == WeekParity.every || b == WeekParity.every) return true;
    return a == b;
  }

  /// Pure helper for `UC-07.4` Merge vs Replace schedule commit.
  static ({List<Course> courses, List<ScheduleSlot> slotsToWrite})
  mergeCoursesAndRemapSlots({
    required List<Course> existingCourses,
    required ScheduleData extracted,
    required String semesterId,
  }) {
    final matchedIds = <String, String>{};
    final merged = <String, Course>{for (final c in existingCourses) c.id: c};
    for (final inc in extracted.courses) {
      Course? found;
      for (final c in merged.values) {
        if (c.id == inc.id || c.matchesCode(inc.id)) {
          found = c;
          break;
        }
      }
      if (found != null) {
        matchedIds[inc.id] = found.id;
        final keepName = found.nameOverridden || inc.name.isEmpty || inc.name == inc.id;
        merged[found.id] = found.copyWith(
          name: keepName ? found.name : inc.name,
          colorHex: found.colorHex != kDefaultCourseColorHex ? found.colorHex : inc.colorHex,
        );
      } else {
        matchedIds[inc.id] = inc.id;
        merged[inc.id] = inc.copyWith(semesterId: semesterId);
      }
    }
    return (
      courses: assignDistinctCourseColors(merged.values.toList()),
      slotsToWrite: [
        for (final s in extracted.slots)
          s.copyWith(courseId: matchedIds[s.courseId] ?? s.courseId),
      ],
    );
  }

  static int? toMinutes(String hhmm) => parseClockMinutesStrict(hhmm);
}
