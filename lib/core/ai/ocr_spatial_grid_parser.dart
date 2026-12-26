import 'dart:math' as math;

import '../models/models.dart';
import 'ocr_cell_parser.dart';
import 'ocr_confidence_scorer.dart';
import 'ocr_document.dart';
import 'ocr_grid_detector.dart';
import 'ocr_spatial_bands.dart';

/// 2D spatial grid & wrapped multi-line mobile timetable parser (`UC-07.1`).
/// Uses normalized `[0.0, 1.0]` OCR word bounding boxes so weekly column-day
/// grids, transposed grids, and wrapped phone cells parse accurately without
/// fabricating missing fields.
class OcrSpatialGridParser {
  static List<String> mergeWrappedRows(List<String> rows) =>
      OcrSpatialBands.mergeWrappedRows(rows);

  /// Parses a single OCR pass's 2D word boxes into courses & confidence-scored slots.
  static ({List<Course> courses, Set<String> legendIds, List<ScoredOcrSlot> slots})
  parseBoxes(
    List<OcrWordBox> boxes, {
    List<Course> knownCourses = const [],
  }) {
    if (boxes.length < 4) {
      return (courses: const [], legendIds: const {}, slots: const []);
    }
    final coursesById = <String, Course>{for (final c in knownCourses) c.id: c};
    final legendIds = <String>{for (final c in knownCourses) c.id};

    for (final line in OcrSpatialBands.groupIntoLines(boxes)) {
      final text = line.map((b) => b.text).join(' ');
      if (OcrCellParser.extractTimeRange(text) == null &&
          OcrGridDetector.detectDay(text) == null) {
        final legend = OcrGridDetector.parseCourseLegendRow(text);
        if (legend != null) {
          coursesById.putIfAbsent(legend.id, () => legend);
          legendIds.add(legend.id);
        }
      }
    }

    final colResult = _parseColumnDayGrid(boxes, coursesById, legendIds, knownCourses);
    final transResult = _parseTransposedGrid(boxes, coursesById, legendIds, knownCourses);
    final bestSlots = colResult.length >= transResult.length ? colResult : transResult;

    final usedCourseIds = {for (final s in bestSlots) s.slot.courseId};
    final courses = <Course>[
      for (final id in usedCourseIds) coursesById[id] ?? Course(id: id, name: id),
    ];
    return (courses: courses, legendIds: legendIds, slots: bestSlots);
  }

  static List<ScoredOcrSlot> _parseColumnDayGrid(
    List<OcrWordBox> boxes,
    Map<String, Course> coursesById,
    Set<String> legendIds,
    List<Course> knownCourses,
  ) {
    final dayHeaders = OcrSpatialBands.findHorizontalDayHeaders(boxes);
    if (dayHeaders.length < 2) return const [];

    final headerBottom = dayHeaders.map((h) => h.bottom).reduce(math.max);
    final firstColLeft = dayHeaders.first.x;
    final timeAxis = boxes.where((b) => b.centerY > headerBottom && b.centerX < firstColLeft + 0.04).toList();
    final timeRows = OcrSpatialBands.buildTimeRowBands(timeAxis);
    if (timeRows.isEmpty) return const [];

    final slots = <ScoredOcrSlot>[];
    final seen = <String>{};

    for (var r = 0; r < timeRows.length; r++) {
      final row = timeRows[r];
      final yMin = r == 0 ? headerBottom : (timeRows[r - 1].bottom + row.top) * 0.5;
      final yMax = r + 1 < timeRows.length
          ? (row.bottom + timeRows[r + 1].top) * 0.5
          : math.min(1.0, row.bottom + math.max(0.14, row.height * 2.5));

      for (var c = 0; c < dayHeaders.length; c++) {
        final col = dayHeaders[c];
        final xMin = c == 0
            ? math.max(row.right, col.centerX - OcrSpatialBands.colHalfWidth(dayHeaders, c))
            : (dayHeaders[c - 1].centerX + col.centerX) * 0.5;
        final xMax = c + 1 < dayHeaders.length
            ? (col.centerX + dayHeaders[c + 1].centerX) * 0.5
            : math.min(1.0, col.centerX + OcrSpatialBands.colHalfWidth(dayHeaders, c));

        final cellText = _extractCellText(boxes, xMin, xMax, yMin, yMax);
        if (cellText == null) continue;
        final cellTime = OcrCellParser.extractTimeRange(cellText);
        final start = cellTime?.start ?? row.startTime;
        final end = cellTime?.end ?? row.endTime;
        if (start == null || end == null) continue;

        final scored = _scoreCell(
          id: 'ocr-grid-${slots.length + 1}',
          cellText: cellText,
          dayIndex: col.dayIndex,
          startTime: start,
          endTime: end,
          endInferred: cellTime == null && row.endInferred,
          timeNormalized: cellTime?.normalized ?? false,
          coursesById: coursesById,
          legendIds: legendIds,
          knownCourses: knownCourses,
          seen: seen,
        );
        if (scored != null) slots.add(scored);
      }
    }
    return slots;
  }

  static List<ScoredOcrSlot> _parseTransposedGrid(
    List<OcrWordBox> boxes,
    Map<String, Course> coursesById,
    Set<String> legendIds,
    List<Course> knownCourses,
  ) {
    final dayRows = OcrSpatialBands.findVerticalDayHeaders(boxes);
    if (dayRows.length < 2) return const [];

    final topLimit = dayRows.first.y;
    final headerBoxes = boxes.where((b) => b.centerY < topLimit + 0.03 && b.centerX > dayRows.first.right).toList();
    final timeCols = OcrSpatialBands.buildTimeColBands(headerBoxes);
    if (timeCols.isEmpty) return const [];

    final slots = <ScoredOcrSlot>[];
    final seen = <String>{};

    for (var r = 0; r < dayRows.length; r++) {
      final day = dayRows[r];
      final yMin = r == 0 ? topLimit - 0.01 : (dayRows[r - 1].centerY + day.centerY) * 0.5;
      final yMax = r + 1 < dayRows.length
          ? (day.centerY + dayRows[r + 1].centerY) * 0.5
          : math.min(1.0, day.centerY + 0.14);

      for (var c = 0; c < timeCols.length; c++) {
        final col = timeCols[c];
        if (col.startTime == null || col.endTime == null) continue;
        final xMin = c == 0 ? day.right : (timeCols[c - 1].centerX + col.centerX) * 0.5;
        final xMax = c + 1 < timeCols.length ? (col.centerX + timeCols[c + 1].centerX) * 0.5 : 1.0;

        final cellText = _extractCellText(boxes, xMin, xMax, yMin, yMax);
        if (cellText == null) continue;
        final scored = _scoreCell(
          id: 'ocr-tgrid-${slots.length + 1}',
          cellText: cellText,
          dayIndex: day.dayIndex,
          startTime: col.startTime!,
          endTime: col.endTime!,
          endInferred: col.endInferred,
          timeNormalized: false,
          coursesById: coursesById,
          legendIds: legendIds,
          knownCourses: knownCourses,
          seen: seen,
        );
        if (scored != null) slots.add(scored);
      }
    }
    return slots;
  }

  static String? _extractCellText(List<OcrWordBox> boxes, double xMin, double xMax, double yMin, double yMax) {
    final words = boxes
        .where((b) => b.centerY >= yMin && b.centerY <= yMax && b.centerX >= xMin && b.centerX <= xMax)
        .toList()
      ..sort((a, b) => (a.centerY - b.centerY).abs() > 0.015 ? a.centerY.compareTo(b.centerY) : a.x.compareTo(b.x));
    return words.isEmpty ? null : words.map((w) => w.text).join(' ');
  }

  static ScoredOcrSlot? _scoreCell({
    required String id,
    required String cellText,
    required int dayIndex,
    required String startTime,
    required String endTime,
    required bool endInferred,
    required bool timeNormalized,
    required Map<String, Course> coursesById,
    required Set<String> legendIds,
    required List<Course> knownCourses,
    required Set<String> seen,
  }) {
    final course = OcrCellParser.extractCourseId(cellText, coursesById.keys, knownCourses: knownCourses);
    if (course == null) return null;
    final parity = OcrCellParser.detectWeekParity(cellText);
    if (!seen.add('${course.courseId}|$dayIndex|$startTime|$endTime|${parity.name}')) return null;
    return OcrConfidenceScorer.scoreSlot(
      slot: ScheduleSlot(
        id: id,
        courseId: course.courseId,
        dayIndex: dayIndex,
        startTime: startTime,
        endTime: endTime,
        room: OcrCellParser.extractRoom(cellText, course.courseId),
        slotType: OcrCellParser.detectType(cellText),
        group: OcrCellParser.extractGroup(cellText),
        weekParity: parity,
      ),
      legendCourseIds: legendIds,
      endTimeInferred: endInferred,
      timeNormalized: timeNormalized,
      courseFuzzyMatched: course.fuzzy,
      courseMatchedByName: course.matchedByName,
    );
  }
}
