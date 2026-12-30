import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../theme/tokens.dart';
import '../shared/observatory_ui.dart';
import 'radar_filter_bar.dart';
import 'radar_grouping_helper.dart';

/// Shared Observatory bottom sheet for filtering & grouping Radar assessments.
Future<void> showRadarFiltersSheet(
  BuildContext context, {
  required RadarTypeFilter typeFilter,
  required String? courseFilter,
  required RadarGroupBy groupBy,
  required List<Course> courses,
  required int conflictCount,
  required bool showReset,
  required VoidCallback onReset,
  required ValueChanged<RadarTypeFilter> onTypeChanged,
  required ValueChanged<String?> onCourseChanged,
  required ValueChanged<RadarGroupBy> onGroupByChanged,
}) => showObservatorySheet<void>(
  context,
  builder: (ctx) {
    final c = ctx.obs;
    var localType = typeFilter;
    var localCourse = courseFilter;
    var localGroup = groupBy;
    return StatefulBuilder(
      builder: (ctx, setSheetState) => ObservatorySheetFrame(
        title: 'Filter & group',
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          if (showReset || localType != RadarTypeFilter.all || localCourse != null || localGroup != RadarGroupBy.date)
            TextButton(onPressed: () { onReset(); Navigator.pop(ctx); }, child: const Text('Reset')),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Done')),
        ]),
        contentPadding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Group by', style: TextStyle(fontSize: 12.5, color: c.inkMuted)),
              const SizedBox(height: 6),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final g in RadarGroupBy.values)
                  ChoiceChip(
                    label: Text(g.label), selected: localGroup == g,
                    onSelected: (_) { ObservatoryHaptics.selection(); setSheetState(() => localGroup = g); onGroupByChanged(g); },
                  ),
              ]),
              const SizedBox(height: 14),
              Text('Type', style: TextStyle(fontSize: 12.5, color: c.inkMuted)),
              const SizedBox(height: 6),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final t in RadarTypeFilter.values)
                  if (t != RadarTypeFilter.conflicts || conflictCount > 0)
                    ChoiceChip(
                      label: Text(t == RadarTypeFilter.conflicts ? 'Conflicts ($conflictCount)' : t.label),
                      selected: localType == t,
                      onSelected: (_) { ObservatoryHaptics.selection(); setSheetState(() => localType = t); onTypeChanged(t); },
                    ),
              ]),
              if (courses.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text('Course', style: TextStyle(fontSize: 12.5, color: c.inkMuted)),
                const SizedBox(height: 6),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  ChoiceChip(
                    label: const Text('All courses'), selected: localCourse == null,
                    onSelected: (_) { ObservatoryHaptics.selection(); setSheetState(() => localCourse = null); onCourseChanged(null); },
                  ),
                  for (final course in courses)
                    ChoiceChip(
                      label: Text(course.displayName, overflow: TextOverflow.ellipsis),
                      selected: localCourse == course.id,
                      onSelected: (_) { ObservatoryHaptics.selection(); setSheetState(() => localCourse = course.id); onCourseChanged(course.id); },
                    ),
                ]),
              ],
            ],
          ),
        ),
      ),
    );
  },
);
