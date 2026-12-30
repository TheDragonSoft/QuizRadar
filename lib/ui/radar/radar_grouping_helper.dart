import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../core/plan/conflict_detector.dart';
import '../../core/plan/event_time_classifier.dart';
import '../../theme/tokens.dart';
import 'radar_filter_bar.dart';

enum RadarGroupBy {
  date('Date'),
  course('Course'),
  type('Type');

  const RadarGroupBy(this.label);
  final String label;
}

class RadarAssessmentGroup {
  const RadarAssessmentGroup({
    required this.label,
    required this.items,
    this.dotColor,
  });

  final String label;
  final List<Assessment> items;
  final Color? dotColor;
}

sealed class RadarListRow {
  const RadarListRow();
}

final class RadarGroupHeaderRow extends RadarListRow {
  const RadarGroupHeaderRow(this.group);
  final RadarAssessmentGroup group;
}

final class RadarAssessmentRow extends RadarListRow {
  const RadarAssessmentRow(this.assessment);
  final Assessment assessment;
}

final class RadarUnscheduledRow extends RadarListRow {
  const RadarUnscheduledRow(this.undated);
  final List<Assessment> undated;
}

/// Flattens grouped Radar sections + optional Unscheduled shelf into a single
/// virtualizable row list for `SliverList.builder`.
List<RadarListRow> buildRadarListRows(
  List<RadarAssessmentGroup> groups,
  List<Assessment> undated,
) => [
  for (final group in groups) ...[
    RadarGroupHeaderRow(group),
    for (final a in group.items) RadarAssessmentRow(a),
  ],
  if (undated.isNotEmpty) RadarUnscheduledRow(undated),
];

/// Partitions visible Radar assessments into structured display groups and an
/// optional `Unscheduled (N)` shelf for undated items (`dateIso == null`).
({List<RadarAssessmentGroup> groups, List<Assessment> undated}) partitionAndGroupRadar({
  required List<Assessment> visible,
  required RadarGroupBy groupBy,
  required RadarTimeBucket bucket,
  required ScheduleData schedule,
  required DateTime now,
  Map<String, Course>? coursesById,
}) {
  final isolateUndated = bucket != RadarTimeBucket.undated &&
      bucket != RadarTimeBucket.dismissed &&
      bucket != RadarTimeBucket.past;

  final undated = <Assessment>[];
  final mainItems = <Assessment>[];
  for (final a in visible) {
    if (isolateUndated && classifyAssessmentTime(a) == EventTimeKind.undated) {
      undated.add(a);
    } else {
      mainItems.add(a);
    }
  }

  if (mainItems.isEmpty) {
    return (groups: const [], undated: undated);
  }

  final byKey = <String, List<Assessment>>{};
  final colorByKey = <String, Color?>{};
  final order = <String>[];

  for (final a in mainItems) {
    late final String label;
    Color? dot;
    switch (groupBy) {
      case RadarGroupBy.date:
        if (ConflictDetector.isActiveConflict(a, now)) {
          label = 'Conflicts';
        } else if (a.isPinned &&
            a.effectiveLifecycleState != AssessmentLifecycleState.submitted &&
            a.effectiveLifecycleState != AssessmentLifecycleState.graded &&
            a.effectiveLifecycleState != AssessmentLifecycleState.dismissed) {
          label = 'Pinned';
        } else {
          label = radarDateGroupLabel(a, now);
        }
      case RadarGroupBy.course:
        final crs = (a.courseId != null && coursesById != null ? coursesById[a.courseId!] : null) ??
            schedule.findCourse(a.courseId);
        label = crs?.displayName ?? a.courseName ?? 'General';
        dot = parseHexColor(crs?.colorHex ?? kDefaultCourseColorHex);
      case RadarGroupBy.type:
        label = a.type.label;
    }
    if (!byKey.containsKey(label)) {
      byKey[label] = <Assessment>[];
      colorByKey[label] = dot;
      order.add(label);
    }
    byKey[label]!.add(a);
  }

  return (
    groups: [
      for (final key in order)
        RadarAssessmentGroup(
          label: key,
          items: byKey[key]!,
          dotColor: colorByKey[key],
        ),
    ],
    undated: undated,
  );
}

/// Flattens grouped display order for Up/Down keyboard navigation.
List<Assessment> flattenGroupedRadar(List<RadarAssessmentGroup> groups) => [
  for (final g in groups) ...g.items,
];

/// Calm sentence-case date section label with day-by-day clarity for the current week.
String radarDateGroupLabel(Assessment a, DateTime now) {
  final days = a.daysUntil(now);
  if (days == null) return 'Date TBA';
  if (days < 0) return 'Past';
  if (days == 0) return 'Today';
  if (days == 1) {
    final dt = DateTime(now.year, now.month, now.day + 1);
    return 'Tomorrow · ${_shortDayDate(dt)}';
  }
  if (days <= 6) {
    final dt = DateTime(now.year, now.month, now.day + days);
    return _shortDayDate(dt);
  }
  if (days <= 13) return 'Next week';
  return 'Later';
}

String _shortDayDate(DateTime d) {
  const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${days[d.weekday - 1]}, ${months[d.month - 1]} ${d.day}';
}
