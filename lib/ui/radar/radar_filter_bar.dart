import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../theme/tokens.dart';
import '../shared/observatory_ui.dart';
import 'radar_grouping_helper.dart';
import 'radar_mobile_filters.dart';

enum RadarTimeBucket {
  upcoming('Upcoming'),
  next48h('Next 48h'),
  thisWeek('This week'),
  undated('Date TBA'),
  past('Past & graded'),
  dismissed('Dismissed');

  const RadarTimeBucket(this.label);
  final String label;
}

enum RadarTypeFilter {
  all('All types'),
  quizzes('Quizzes'),
  exams('Exams'),
  labs('Labs'),
  assignments('Assignments'),
  conflicts('Conflicts');

  const RadarTypeFilter(this.label);
  final String label;
}

/// Strictly 2-row Radar filter bar (`UC-04.2`):
/// Row 1: non-clipping `Wrap` time buckets + conditional `Conflicts (N)` chip.
/// Row 2: search + inline Type/Course/Group-By pickers (`>=520px`) or compact
/// `Filters` button opening a bottom sheet on narrow layouts.
class RadarFilterBar extends StatelessWidget {
  const RadarFilterBar({
    super.key,
    required this.bucket,
    required this.typeFilter,
    required this.courseFilter,
    required this.groupBy,
    required this.courses,
    required this.searchCtrl,
    required this.conflictCount,
    required this.onBucketChanged,
    required this.onTypeChanged,
    required this.onCourseChanged,
    required this.onGroupByChanged,
    required this.onSearchChanged,
    required this.onReset,
  });

  final RadarTimeBucket bucket;
  final RadarTypeFilter typeFilter;
  final String? courseFilter;
  final RadarGroupBy groupBy;
  final List<Course> courses;
  final TextEditingController searchCtrl;
  final int conflictCount;
  final ValueChanged<RadarTimeBucket> onBucketChanged;
  final ValueChanged<RadarTypeFilter> onTypeChanged;
  final ValueChanged<String?> onCourseChanged;
  final ValueChanged<RadarGroupBy> onGroupByChanged;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onReset;

  bool get hasActiveFilters =>
      bucket != RadarTimeBucket.upcoming ||
      typeFilter != RadarTypeFilter.all ||
      courseFilter != null ||
      groupBy != RadarGroupBy.date ||
      searchCtrl.text.trim().isNotEmpty;

  int get _secondaryFilterCount =>
      (typeFilter != RadarTypeFilter.all ? 1 : 0) +
      (courseFilter != null ? 1 : 0) +
      (groupBy != RadarGroupBy.date ? 1 : 0);

  void _openMobileFiltersSheet(BuildContext context) => showRadarFiltersSheet(
    context,
    typeFilter: typeFilter,
    courseFilter: courseFilter,
    groupBy: groupBy,
    courses: courses,
    conflictCount: conflictCount,
    showReset: hasActiveFilters,
    onReset: onReset,
    onTypeChanged: onTypeChanged,
    onCourseChanged: onCourseChanged,
    onGroupByChanged: onGroupByChanged,
  );

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MobileRadarFilterPills(
          bucket: bucket,
          typeFilter: typeFilter,
          conflictCount: conflictCount,
          extraFilterCount: _secondaryFilterCount,
          padding: EdgeInsets.zero,
          showFiltersPill: false,
          includeDismissed: true,
          wrap: true,
          onSelectBucket: (b) {
            if (typeFilter == RadarTypeFilter.conflicts) onTypeChanged(RadarTypeFilter.all);
            onBucketChanged(b);
          },
          onToggleConflicts: () => onTypeChanged(
            typeFilter == RadarTypeFilter.conflicts ? RadarTypeFilter.all : RadarTypeFilter.conflicts,
          ),
          onOpenFiltersSheet: () => _openMobileFiltersSheet(context),
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            final searchField = TextField(
              controller: searchCtrl,
              onChanged: onSearchChanged,
              decoration: InputDecoration(
                isDense: true,
                hintText: 'Search title, course, room, or topic…',
                prefixIcon: const Icon(Icons.search_rounded, size: 18),
                suffixIcon: searchCtrl.text.isNotEmpty
                    ? IconButton(
                        tooltip: 'Clear search',
                        onPressed: () { searchCtrl.clear(); onSearchChanged(''); },
                        icon: const Icon(Icons.close_rounded, size: 16),
                      )
                    : null,
              ),
            );

            if (constraints.maxWidth < 740) {
              return Row(
                children: [
                  Expanded(child: searchField),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 44),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      backgroundColor: _secondaryFilterCount > 0 ? c.accentSoft : c.surface,
                      side: BorderSide(color: _secondaryFilterCount > 0 ? c.accent : c.hairlineStrong),
                    ),
                    onPressed: () => _openMobileFiltersSheet(context),
                    icon: const Icon(Icons.tune_rounded, size: 17),
                    label: Text(_secondaryFilterCount > 0 ? 'Filters ($_secondaryFilterCount)' : 'Filters'),
                  ),
                ],
              );
            }

            final safeTypeValue = (typeFilter == RadarTypeFilter.conflicts && conflictCount == 0)
                ? RadarTypeFilter.all
                : typeFilter;

            return Row(
              children: [
                Expanded(child: searchField),
                const SizedBox(width: 8),
                ObservatoryDropdown<RadarGroupBy>(
                  value: groupBy,
                  semanticLabel: 'Group assessments by',
                  items: [
                    for (final g in RadarGroupBy.values)
                      DropdownMenuItem(
                        value: g,
                        child: Text('Group: ${g.label}', style: const TextStyle(fontSize: 13)),
                      ),
                  ],
                  onChanged: (g) { if (g != null) onGroupByChanged(g); },
                ),
                const SizedBox(width: 8),
                ObservatoryDropdown<RadarTypeFilter>(
                  value: safeTypeValue,
                  semanticLabel: 'Filter by assessment type',
                  items: [
                    for (final t in RadarTypeFilter.values)
                      if (t != RadarTypeFilter.conflicts || conflictCount > 0)
                        DropdownMenuItem(
                          value: t,
                          child: Text(
                            t == RadarTypeFilter.conflicts ? 'Conflicts ($conflictCount)' : t.label,
                            style: const TextStyle(fontSize: 13),
                          ),
                        ),
                  ],
                  onChanged: (t) { if (t != null) onTypeChanged(t); },
                ),
                if (courses.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  ObservatoryDropdown<String?>(
                    value: courses.any((x) => x.id == courseFilter) ? courseFilter : null,
                    hint: const Text('All courses', style: TextStyle(fontSize: 13)),
                    semanticLabel: 'Filter by course',
                    items: [
                      const DropdownMenuItem<String?>(
                        value: null,
                        child: Text('All courses', style: TextStyle(fontSize: 13)),
                      ),
                      for (final course in courses)
                        DropdownMenuItem<String?>(
                          value: course.id,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 160),
                            child: Text(course.displayName, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
                          ),
                        ),
                    ],
                    onChanged: onCourseChanged,
                  ),
                ],
                if (hasActiveFilters) ...[
                  const SizedBox(width: 6),
                  TextButton(onPressed: onReset, child: const Text('Reset')),
                ],
              ],
            );
          },
        ),
      ],
    );
  }
}
