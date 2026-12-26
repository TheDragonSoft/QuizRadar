import 'dart:math' as math;

import '../models/models.dart';
import 'ocr_cell_parser.dart';
import 'ocr_confidence_scorer.dart';
import 'ocr_document.dart';
import 'ocr_grid_detector.dart';
import 'ocr_spatial_grid_parser.dart';
import 'vision_extractor.dart';

export 'ocr_confidence_scorer.dart';
export 'ocr_document.dart';

/// Deterministic, Honesty-Doctrine-compliant coordinator for row-grouped and
/// 2D-bounding-box OCR extracted from university timetable screenshots (`UC-07.1`–`07.3`).
class TimetableOcrParser {
  static ExtractedTimetableResult parseMultiPass(
    List<List<String>> passes, {
    List<Course> knownCourses = const [],
    String modelLabel = 'On-Device OCR + Table Parser',
  }) => parseDocumentPasses([for (final rows in passes) OcrPassDocument(rows: rows)], knownCourses: knownCourses, modelLabel: modelLabel);

  /// Parses structured multi-pass OCR documents (row lines + 2D word boxes).
  static ExtractedTimetableResult parseDocumentPasses(
    List<OcrPassDocument> passes, {
    List<Course> knownCourses = const [],
    String modelLabel = 'On-Device OCR + Table Parser',
  }) {
    final draft = parseDocumentPassesDraft(passes, knownCourses: knownCourses, modelLabel: modelLabel);
    return ExtractedTimetableResult(
      schedule: draft.toScheduleData(), droppedRows: draft.droppedRows, modelUsed: draft.modelUsed, scoredSlots: draft.slots,
    );
  }

  /// Parses multiple row-only OCR passes into a rich [TimetableDraft].
  static TimetableDraft parseMultiPassDraft(
    List<List<String>> passes, {
    List<Course> knownCourses = const [],
    String modelLabel = 'On-Device OCR + Table Parser',
  }) => parseDocumentPassesDraft([for (final rows in passes) OcrPassDocument(rows: rows)], knownCourses: knownCourses, modelLabel: modelLabel);

  /// Parses structured OCR passes (combining 1D row parsing, wrapped mobile row
  /// merging, and 2D spatial grid parsing) into a [TimetableDraft].
  static TimetableDraft parseDocumentPassesDraft(
    List<OcrPassDocument> passes, {
    List<Course> knownCourses = const [],
    String modelLabel = 'On-Device OCR + Table Parser',
  }) {
    final nonEmpty = passes.where((p) => p.isNotEmpty).toList();
    if (nonEmpty.isEmpty) {
      return TimetableDraft(
        courses: const [], slots: const [], droppedRows: 0, modelUsed: modelLabel,
      );
    }
    if (nonEmpty.length == 1) {
      final p = _parseSingleDocument(nonEmpty.first, knownCourses);
      return TimetableDraft(
        courses: assignDistinctCourseColors(p.courses),
        slots: p.scoredSlots,
        droppedRows: p.dropped,
        modelUsed: modelLabel,
      );
    }

    final coursesById = <String, Course>{};
    final mergedSlots = <String, ScoredOcrSlot>{};
    var maxEffectiveRows = 0;

    for (final doc in nonEmpty) {
      final parsed = _parseSingleDocument(doc, knownCourses);
      maxEffectiveRows = math.max(maxEffectiveRows, parsed.scoredSlots.length + parsed.dropped);

      for (final course in parsed.courses) {
        final prev = coursesById[course.id];
        if (prev == null || (prev.name == prev.id && course.name != course.id)) {
          coursesById[course.id] = course;
        }
      }

      for (final scored in parsed.scoredSlots) {
        final slot = scored.slot;
        final key = '${slot.courseId}|${slot.dayIndex}|${slot.startTime}|${slot.endTime}|${slot.weekParity.name}';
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
            weekParity: prev.slot.weekParity != WeekParity.every ? prev.slot.weekParity : slot.weekParity,
          );
          final sharedReasons = prev.reasons.where((r) => scored.reasons.contains(r)).toList();
          if (mergedSlot.room == null && !sharedReasons.contains(OcrReviewReason.missingRoom)) {
            sharedReasons.add(OcrReviewReason.missingRoom);
          } else if (mergedSlot.room != null) {
            sharedReasons.remove(OcrReviewReason.missingRoom);
          }
          mergedSlots[key] = ScoredOcrSlot(
            slot: mergedSlot,
            confidence: sharedReasons.isEmpty ? OcrSlotConfidence.high : OcrSlotConfidence.needsReview,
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
            id: 'ocr-${i + 1}', courseId: sorted[i].slot.courseId,
            dayIndex: sorted[i].slot.dayIndex, startTime: sorted[i].slot.startTime,
            endTime: sorted[i].slot.endTime, room: sorted[i].slot.room,
            slotType: sorted[i].slot.slotType, group: sorted[i].slot.group,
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

  /// Parses row-grouped OCR lines from a single pass into validated [Course]s & slots.
  static ExtractedTimetableResult parseRows(
    List<String> rows, {
    List<Course> knownCourses = const [],
    String modelLabel = 'On-Device OCR + Table Parser',
  }) => parseMultiPass([rows], knownCourses: knownCourses, modelLabel: modelLabel);

  static _PassResult _parseSingleDocument(OcrPassDocument doc, List<Course> knownCourses) {
    final directRow = _parsePassDetailed(doc.rows, knownCourses);
    final mergedRow = doc.rows.length >= 2
        ? _parsePassDetailed(OcrSpatialGridParser.mergeWrappedRows(doc.rows), knownCourses)
        : directRow;
    var best = mergedRow.scoredSlots.length > directRow.scoredSlots.length ? mergedRow : directRow;

    if (doc.boxes.isNotEmpty) {
      final grid = OcrSpatialGridParser.parseBoxes(doc.boxes, knownCourses: knownCourses);
      if (grid.slots.length > best.scoredSlots.length) {
        best = _PassResult(courses: grid.courses, legendIds: grid.legendIds, scoredSlots: grid.slots, dropped: 0);
      }
    }
    return best;
  }

  static _PassResult _parsePassDetailed(List<String> rows, List<Course> knownCourses) {
    final cleanedRows = rows
        .map((r) => r.replaceAll(RegExp(r'\s+'), ' ').trim())
        .where((r) => r.isNotEmpty)
        .toList();

    final coursesById = <String, Course>{};
    final knownById = {for (final c in knownCourses) c.id: c};
    final legendIds = <String>{for (final c in knownCourses) c.id};
    final candidateRows = <String>[];

    for (final row in cleanedRows) {
      if (OcrGridDetector.isHeaderRow(row)) continue;
      final hasTime = OcrCellParser.extractTimeRange(row) != null ||
          RegExp(r'\b(from|to)\b', caseSensitive: false).hasMatch(row) ||
          OcrGridDetector.detectDay(row) != null;
      if (!hasTime) {
        final legend = OcrGridDetector.parseCourseLegendRow(row);
        if (legend != null) {
          coursesById.putIfAbsent(legend.id, () => legend);
          legendIds.add(legend.id);
          continue;
        }
      }
      candidateRows.add(row);
    }

    final candidates = <OcrRowCandidate>[];
    final nameMatched = <int>{};
    for (final row in candidateRows) {
      final day = OcrGridDetector.detectDay(row);
      final time = OcrCellParser.extractTimeRange(row);
      final course = OcrCellParser.extractCourseId(
        row, coursesById.keys, knownCourses: knownCourses,
      );
      final type = OcrCellParser.detectType(row);
      if (day == null && time == null && course == null && type == null) continue;
      if (course?.matchedByName ?? false) nameMatched.add(candidates.length);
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

    for (var i = 0; i < candidates.length; i++) {
      final c = candidates[i];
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
      coursesById.putIfAbsent(cid, () => knownById[cid] ?? Course(id: cid, name: cid));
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
          courseMatchedByName: nameMatched.contains(i),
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
