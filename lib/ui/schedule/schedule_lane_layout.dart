import 'dart:math' as math;

import '../../core/models/models.dart';

/// Strictly parses 24-hour `"HH:MM"` (`00:00`..`23:59`, 2-digit minutes).
/// Returns `null` for null, blank, or malformed strings so the Schedule grid
/// never fabricates `00:00` (`INV-01`).
int? parseStrictGridMinutes(String? hm) {
  if (hm == null) return null;
  final parts = hm.trim().split(':');
  if (parts.length != 2 || parts[1].length != 2) return null;
  final h = int.tryParse(parts[0]);
  final m = int.tryParse(parts[1]);
  if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) return null;
  return h * 60 + m;
}

/// Unified timed grid entry for connected-component interval lane packing.
class ScheduleGridEntry<T> {
  const ScheduleGridEntry({
    required this.startMinutes,
    required this.endMinutes,
    required this.payload,
  });

  final int startMinutes;
  final int endMinutes;
  final T payload;
}

class PlacedGridEntry<T> {
  const PlacedGridEntry({
    required this.entry,
    required this.lane,
    required this.laneCount,
  });

  final ScheduleGridEntry<T> entry;
  final int lane;
  final int laneCount;
}

/// Visual layout end-minute for a timed [Assessment] (`parseStrictGridMinutes(startTime) != null`).
/// Uses valid `endTime > startTime`, or a 60-min visual slot when `endTime` is
/// unknown — strictly for vertical layout height, never fabricated in UI text.
/// Safe even for late-night slots (`23:45–23:55`) without throwing `ArgumentError`.
int assessmentVisualEndMinutes(Assessment a) {
  final start = parseStrictGridMinutes(a.startTime) ?? 0;
  final end = parseStrictGridMinutes(a.endTime);
  if (end != null && end > start) {
    return math.min(24 * 60, math.max(end, start + 30));
  }
  return math.min(24 * 60, start + 60);
}

/// Visual layout end-minute for a timed [CustomCalendarEvent].
int customEventVisualEndMinutes(CustomCalendarEvent ev) {
  final start = parseStrictGridMinutes(ev.startTime) ?? 0;
  final end = parseStrictGridMinutes(ev.endTime);
  if (end != null && end > start) {
    return math.min(24 * 60, math.max(end, start + 30));
  }
  return math.min(24 * 60, start + 60);
}

/// Interval-graph connected-component lane packer.
List<PlacedGridEntry<T>> computeConnectedLanes<T>(List<ScheduleGridEntry<T>> entries) {
  if (entries.isEmpty) return const [];
  final sorted = List<ScheduleGridEntry<T>>.from(entries)
    ..sort((a, b) {
      final cmp = a.startMinutes.compareTo(b.startMinutes);
      return cmp != 0 ? cmp : b.endMinutes.compareTo(a.endMinutes);
    });

  final results = <PlacedGridEntry<T>>[];
  var i = 0;
  while (i < sorted.length) {
    final cluster = <ScheduleGridEntry<T>>[sorted[i]];
    var clusterEnd = sorted[i].endMinutes;
    var j = i + 1;
    while (j < sorted.length && sorted[j].startMinutes < clusterEnd) {
      cluster.add(sorted[j]);
      if (sorted[j].endMinutes > clusterEnd) clusterEnd = sorted[j].endMinutes;
      j++;
    }

    final laneEnds = <int>[];
    final assigned = <(ScheduleGridEntry<T>, int)>[];
    for (final item in cluster) {
      var targetLane = -1;
      for (var l = 0; l < laneEnds.length; l++) {
        if (laneEnds[l] <= item.startMinutes) {
          targetLane = l;
          break;
        }
      }
      if (targetLane == -1) {
        targetLane = laneEnds.length;
        laneEnds.add(item.endMinutes);
      } else {
        laneEnds[targetLane] = item.endMinutes;
      }
      assigned.add((item, targetLane));
    }

    final totalLanes = math.max(1, laneEnds.length);
    for (final (item, lane) in assigned) {
      results.add(PlacedGridEntry(entry: item, lane: lane, laneCount: totalLanes));
    }
    i = j;
  }
  return results;
}
