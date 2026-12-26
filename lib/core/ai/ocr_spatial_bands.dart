import 'dart:math' as math;

import 'ocr_cell_parser.dart';
import 'ocr_confidence_scorer.dart';
import 'ocr_document.dart';
import 'ocr_grid_detector.dart';

class SpatialDayBand {
  const SpatialDayBand(this.dayIndex, this.x, this.right, this.y, this.bottom);
  final int dayIndex;
  final double x, right, y, bottom;
  double get centerX => (x + right) * 0.5;
  double get centerY => (y + bottom) * 0.5;
}

class SpatialTimeBand {
  const SpatialTimeBand(
    this.left, this.right, this.top, this.bottom,
    this.startTime, this.endTime, this.endInferred,
  );
  final double left, right, top, bottom;
  final String? startTime, endTime;
  final bool endInferred;
  double get centerX => (left + right) * 0.5;
  double get height => bottom - top;
}

/// Spatial axis & wrapped-row helpers for `OcrSpatialGridParser` (`UC-07.1`).
class OcrSpatialBands {
  const OcrSpatialBands._();

  /// Merges short wrapped continuation rows (e.g. room/type or course code on
  /// the line immediately below a time row in narrow phone portal tables).
  static List<String> mergeWrappedRows(List<String> rows) {
    if (rows.length < 2) return rows;
    final out = <String>[];
    for (final raw in rows) {
      final line = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (line.isEmpty) continue;
      if (out.isEmpty || OcrGridDetector.isHeaderRow(line)) {
        out.add(line);
        continue;
      }
      final hasDay = OcrGridDetector.detectDay(line) != null;
      final hasTime = OcrCellParser.extractTimeRange(line) != null;
      final prev = out.last;
      final prevHasTime = OcrCellParser.extractTimeRange(prev) != null;
      final prevHasCourse = OcrCellParser.extractCourseId(prev, const []) != null;
      final lineHasCourse = OcrCellParser.extractCourseId(line, const []) != null;
      final isSlotMeta = OcrCellParser.detectType(line) != null || OcrCellParser.extractRoom(line, null) != null;
      final isLegend = !hasDay && !hasTime && !isSlotMeta && OcrGridDetector.parseCourseLegendRow(line) != null;

      if (!hasDay && !hasTime && !isLegend && prevHasTime && (!prevHasCourse || !lineHasCourse)) {
        out[out.length - 1] = '$prev $line';
      } else {
        out.add(line);
      }
    }
    return out;
  }

  static List<SpatialDayBand> findHorizontalDayHeaders(List<OcrWordBox> boxes) {
    final dayWords = <SpatialDayBand>[];
    for (final b in boxes) {
      final d = OcrGridDetector.detectDay(b.text);
      if (d != null) dayWords.add(SpatialDayBand(d, b.x, b.right, b.y, b.bottom));
    }
    if (dayWords.length < 2) return const [];
    var best = <SpatialDayBand>[];
    for (final anchor in dayWords) {
      final cluster = <int, SpatialDayBand>{};
      for (final cand in dayWords) {
        if ((cand.centerY - anchor.centerY).abs() <= 0.045) {
          cluster.putIfAbsent(cand.dayIndex, () => cand);
        }
      }
      if (cluster.length > best.length) {
        best = cluster.values.toList()..sort((a, b) => a.centerX.compareTo(b.centerX));
      }
    }
    return best.length >= 2 ? best : const [];
  }

  static List<SpatialDayBand> findVerticalDayHeaders(List<OcrWordBox> boxes) {
    final byDay = <int, SpatialDayBand>{};
    for (final b in boxes) {
      if (b.centerX > 0.25) continue;
      final d = OcrGridDetector.detectDay(b.text);
      if (d != null) byDay.putIfAbsent(d, () => SpatialDayBand(d, b.x, b.right, b.y, b.bottom));
    }
    final sorted = byDay.values.toList()..sort((a, b) => a.centerY.compareTo(b.centerY));
    return sorted.length >= 2 ? sorted : const [];
  }

  static List<SpatialTimeBand> buildTimeRowBands(List<OcrWordBox> axisBoxes) {
    final lines = groupIntoLines(axisBoxes);
    final bands = <SpatialTimeBand>[];
    for (final line in lines) {
      final text = line.map((b) => b.text).join(' ');
      final top = line.map((b) => b.y).reduce(math.min);
      final bottom = line.map((b) => b.bottom).reduce(math.max);
      final right = line.map((b) => b.right).reduce(math.max);
      final left = line.map((b) => b.x).reduce(math.min);
      final range = OcrCellParser.extractTimeRange(text);
      if (range != null) {
        bands.add(SpatialTimeBand(left, right, top, bottom, range.start, range.end, false));
        continue;
      }
      final single = OcrCellParser.extractSingleTime(text);
      if (single != null) {
        bands.add(SpatialTimeBand(left, right, top, bottom, single, null, true));
      }
    }
    final resolved = <SpatialTimeBand>[];
    for (var i = 0; i < bands.length; i++) {
      final cur = bands[i];
      if (cur.endTime != null) {
        resolved.add(cur);
      } else if (i + 1 < bands.length && bands[i + 1].startTime != null) {
        final nextStart = bands[i + 1].startTime!;
        final a = OcrConfidenceScorer.toMinutes(cur.startTime!);
        final b = OcrConfidenceScorer.toMinutes(nextStart);
        if (a != null && b != null && b > a && (b - a) <= 240) {
          resolved.add(SpatialTimeBand(cur.left, cur.right, cur.top, cur.bottom, cur.startTime, nextStart, true));
        }
      }
    }
    return resolved;
  }

  static List<SpatialTimeBand> buildTimeColBands(List<OcrWordBox> headerBoxes) {
    if (headerBoxes.isEmpty) return const [];
    final sorted = [...headerBoxes]..sort((a, b) => a.x.compareTo(b.x));
    final groups = <List<OcrWordBox>>[];
    for (final b in sorted) {
      if (groups.isEmpty || (b.x - groups.last.last.right) > 0.04) {
        groups.add([b]);
      } else {
        groups.last.add(b);
      }
    }
    final cols = <SpatialTimeBand>[];
    for (final g in groups) {
      final range = OcrCellParser.extractTimeRange(g.map((b) => b.text).join(' '));
      if (range == null) continue;
      cols.add(SpatialTimeBand(
        g.map((b) => b.x).reduce(math.min), g.map((b) => b.right).reduce(math.max),
        g.map((b) => b.y).reduce(math.min), g.map((b) => b.bottom).reduce(math.max),
        range.start, range.end, false,
      ));
    }
    return cols;
  }

  static double colHalfWidth(List<SpatialDayBand> cols, int idx) {
    if (cols.length < 2) return 0.12;
    final gap = idx + 1 < cols.length
        ? cols[idx + 1].centerX - cols[idx].centerX
        : cols[idx].centerX - cols[idx - 1].centerX;
    return math.max(0.06, gap * 0.5);
  }

  static List<List<OcrWordBox>> groupIntoLines(List<OcrWordBox> boxes) {
    if (boxes.isEmpty) return const [];
    final sorted = [...boxes]..sort((a, b) => a.centerY.compareTo(b.centerY));
    final heights = sorted.map((b) => b.h).toList()..sort();
    final tol = math.max(0.012, heights[heights.length ~/ 2] * 0.65);
    final lines = <List<OcrWordBox>>[];
    for (final b in sorted) {
      if (lines.isEmpty || (b.centerY - lines.last.first.centerY).abs() > tol) {
        lines.add([b]);
      } else {
        lines.last.add(b);
      }
    }
    for (final l in lines) {
      l.sort((a, b) => a.x.compareTo(b.x));
    }
    return lines;
  }
}
