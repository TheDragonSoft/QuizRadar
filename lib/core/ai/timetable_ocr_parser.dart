import 'dart:math' as math;

import '../models/models.dart';
import '../perf/perf_monitor.dart';
import 'ocr_cell_parser.dart';
import 'ocr_confidence_scorer.dart';
import 'ocr_grid_detector.dart';
import 'vision_extractor.dart';

export 'ocr_confidence_scorer.dart';

/// Deterministic, Honesty-Doctrine-compliant coordinator for row-grouped OCR
/// text extracted from university timetable screenshots (`UC-07.1`–`07.3`).
class TimetableOcrParser {
  static final _wsRe = RegExp(r'\s+');
  static final _fromToRe = RegExp(r'\b(from|to)\b', caseSensitive: false);

  /// Parses multiple complementary OCR passes and unions validated slots
  /// without fabricating any missing rooms, times, or courses.
  static ExtractedTimetableResult parseMultiPass(
    List<List<String>> passes, {
    String modelLabel = 'On-Device OCR + Table Parser',
  }) {
    final draft = parseMultiPassDraft(passes, modelLabel: modelLabel);
    return ExtractedTimetableResult(
      schedule: draft.toScheduleData(),
      droppedRows: draft.droppedRows,
      modelUsed: draft.modelUsed,
      scoredSlots: draft.slots,
    );
  }

  /// Parses multiple OCR passes into a rich [TimetableDraft] carrying per-slot
  /// confidence tiers and review reasons (`UC-07.3`).
  static TimetableDraft parseMultiPassDraft(
    List<List<String>> passes, {
    String modelLabel = 'On-Device OCR + Table Parser',
  }) => PerfMonitor.instance.measureSync(
    'parse.ocr.multipass',
    PerfCategory.parse,
    () => _parseMultiPassDraftImpl(passes, modelLabel: modelLabel),
  );

  static TimetableDraft _parseMultiPassDraftImpl(
    List<List<String>> passes, {
    required String modelLabel,
  }) {
    final nonEmpty = passes.where((p) => p.isNotEmpty).toList();
    if (nonEmpty.isEmpty) {
      return TimetableDraft(
        courses: const [],
        slots: const [],
        droppedRows: 0,
        modelUsed: modelLabel,
      );
    }
    if (nonEmpty.length == 1) {
      final p = _parsePassDetailed(nonEmpty.first);
      return TimetableDraft(
        courses: assignDistinctCourseColors(p.courses),
        slots: p.scoredSlots,
        droppedRows: p.dropped,
        modelUsed: modelLabel,
      );
    }

    final coursesById = <String, Course>{};
    final legendIds = <String>{};
    final mergedSlots = <String, ScoredOcrSlot>{};
    var maxEffectiveRows = 0;

    for (final passRows in nonEmpty) {
      final parsed = _parsePassDetailed(passRows);
      maxEffectiveRows = math.max(
        maxEffectiveRows,
        parsed.scoredSlots.length + parsed.dropped,
      );
      legendIds.addAll(parsed.legendIds);

      for (final course in parsed.courses) {
        final prev = coursesById[course.id];
        if (prev == null || (prev.name == prev.id && course.name != course.id)) {
          coursesById[course.id] = course;
        }
      }

      for (final scored in parsed.scoredSlots) {
        final slot = scored.slot;
        final key =
            '${slot.courseId}|${slot.dayIndex}|${slot.startTime}|${slot.endTime}|${slot.weekParity.name}';
        final prev = mergedSlots[key];
        if (prev == null) {
          mergedSlots[key] = scored;
        } else {
          final mergedSlot = ScheduleSlot(
            id: prev.slot.id,
            courseId: prev.slot.courseId,
            dayIndex: prev.slot.dayIndex,
            startTime: prev.slot.startTime,
            endTime: prev.slot.endTime,
            room: OcrCellParser.pickBetterRoom(prev.slot.room, slot.room),
            slotType: prev.slot.slotType ?? slot.slotType,
            group: prev.slot.group ?? slot.group,
            weekParity: prev.slot.weekParity != WeekParity.every
                ? prev.slot.weekParity
                : slot.weekParity,
          );
          // Re-score merged slot using best (least-noisy) reasons shared by both passes
          final sharedReasons = prev.reasons
              .where((r) => scored.reasons.contains(r))
              .toList();
          if (mergedSlot.room == null &&
              !sharedReasons.contains(OcrReviewReason.missingRoom)) {
            sharedReasons.add(OcrReviewReason.missingRoom);
          } else if (mergedSlot.room != null) {
            sharedReasons.remove(OcrReviewReason.missingRoom);
          }
          mergedSlots[key] = ScoredOcrSlot(
            slot: mergedSlot,
            confidence: sharedReasons.isEmpty
                ? OcrSlotConfidence.high
                : OcrSlotConfidence.needsReview,
            reasons: sharedReasons,
          );
        }
      }
    }

    final sorted = mergedSlots.values.toList()
      ..sort((a, b) {
        final d = a.slot.dayIndex.compareTo(b.slot.dayIndex);
        if (d != 0) return d;
        final ma = OcrConfidenceScorer.toMinutes(a.slot.startTime) ?? 0;
        final mb = OcrConfidenceScorer.toMinutes(b.slot.startTime) ?? 0;
        if (ma != mb) return ma.compareTo(mb);
        return a.slot.courseId.compareTo(b.slot.courseId);
      });

    final indexed = [
      for (var i = 0; i < sorted.length; i++)
        sorted[i].copyWith(
          slot: ScheduleSlot(
            id: 'ocr-${i + 1}',
            courseId: sorted[i].slot.courseId,
            dayIndex: sorted[i].slot.dayIndex,
            startTime: sorted[i].slot.startTime,
            endTime: sorted[i].slot.endTime,
            room: sorted[i].slot.room,
            slotType: sorted[i].slot.slotType,
            group: sorted[i].slot.group,
            weekParity: sorted[i].slot.weekParity,
          ),
        ),
    ];

    return TimetableDraft(
      courses: assignDistinctCourseColors(coursesById.values.toList()),
      slots: indexed,
      droppedRows: math.max(0, maxEffectiveRows - indexed.length),
      modelUsed: modelLabel,
    );
  }

  /// Parses row-grouped OCR lines from a single pass into validated [Course]s
  /// and [ScheduleSlot]s.
  static ExtractedTimetableResult parseRows(
    List<String> rows, {
    String modelLabel = 'On-Device OCR + Table Parser',
  }) => parseMultiPass([rows], modelLabel: modelLabel);

  static _PassResult _parsePassDetailed(List<String> rows) {
    final coursesById = <String, Course>{};
    final legendIds = <String>{};
    final preParsed = <({String row, int? day, ({String start, String end, bool normalized})? time})>[];

    for (final rawRow in rows) {
      final trimmed = rawRow.trim();
      if (trimmed.isEmpty) continue;
      final row =
          (trimmed.contains('  ') || trimmed.contains('\t') || trimmed.contains('\n'))
              ? trimmed.replaceAll(_wsRe, ' ')
              : trimmed;
      if (OcrGridDetector.isHeaderRow(row)) continue;
      final day = OcrGridDetector.detectDay(row);
      final time = OcrCellParser.extractTimeRange(row);
      final hasTime = time != null || day != null || _fromToRe.hasMatch(row);
      if (!hasTime) {
        final legend = OcrGridDetector.parseCourseLegendRow(row);
        if (legend != null) {
          coursesById.putIfAbsent(legend.id, () => legend);
          legendIds.add(legend.id);
          continue;
        }
      }
      preParsed.add((row: row, day: day, time: time));
    }

    final candidates = <OcrRowCandidate>[];
    for (final entry in preParsed) {
      final row = entry.row;
      final day = entry.day;
      final time = entry.time;
      final course = OcrCellParser.extractCourseId(row, legendIds);
      final type = OcrCellParser.detectType(row);
      if (day == null && time == null && course == null && type == null) {
        continue;
      }
      candidates.add(
        OcrRowCandidate(
          raw: row,
          dayIndex: day,
          startTime: time?.start,
          endTime: time?.end,
          courseId: course?.courseId,
          room: OcrCellParser.extractRoom(row, course?.courseId),
          slotType: type,
          group: OcrCellParser.extractGroup(row),
          weekParity: OcrCellParser.detectWeekParity(row),
          timeNormalized: time?.normalized ?? false,
          courseFuzzyMatched: course?.fuzzy ?? false,
        ),
      );
    }

    OcrGridDetector.propagateDays(candidates);

    final scoredSlots = <ScoredOcrSlot>[];
    final seenKeys = <String>{};
    var dropped = 0;

    for (final c in candidates) {
      final day = c.dayIndex;
      final st = c.startTime;
      final et = c.endTime;
      final cid = c.courseId;
      if (day == null || st == null || et == null || cid == null) {
        dropped++;
        continue;
      }
      final ma = OcrConfidenceScorer.toMinutes(st);
      final mb = OcrConfidenceScorer.toMinutes(et);
      if (ma == null || mb == null || mb <= ma) {
        dropped++;
        continue;
      }
      coursesById.putIfAbsent(cid, () => Course(id: cid, name: cid));
      final dedupeKey = '$cid|$day|$st|$et|${c.weekParity.name}';
      if (!seenKeys.add(dedupeKey)) continue;

      final slot = ScheduleSlot(
        id: 'ocr-${scoredSlots.length + 1}',
        courseId: cid,
        dayIndex: day,
        startTime: st,
        endTime: et,
        room: c.room,
        slotType: c.slotType,
        group: c.group,
        weekParity: c.weekParity,
      );
      scoredSlots.add(
        OcrConfidenceScorer.scoreSlot(
          slot: slot,
          legendCourseIds: legendIds,
          dayInferred: c.dayInferred,
          timeNormalized: c.timeNormalized,
          courseFuzzyMatched: c.courseFuzzyMatched,
        ),
      );
    }

    return _PassResult(
      courses: coursesById.values.toList(),
      legendIds: legendIds,
      scoredSlots: scoredSlots,
      dropped: dropped,
    );
  }
}

class _PassResult {
  const _PassResult({
    required this.courses,
    required this.legendIds,
    required this.scoredSlots,
    required this.dropped,
  });

  final List<Course> courses;
  final Set<String> legendIds;
  final List<ScoredOcrSlot> scoredSlots;
  final int dropped;
}
