import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../theme/tokens.dart';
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
/// Row 1: scrollable time buckets + conditional `Conflicts (N)` chip.
/// Row 2: search + inline Type/Course pickers (`>=520px`) or compact `Filters`
/// button with active count badge opening a bottom sheet on narrow mobile.
class RadarFilterBar extends StatelessWidget {
  const RadarFilterBar({
    super.key,
    required this.bucket,
    required this.typeFilter,
    required this.courseFilter,
    required this.courses,
    required this.searchCtrl,
    required this.conflictCount,
    required this.onBucketChanged,
    required this.onTypeChanged,
    required this.onCourseChanged,
    required this.onSearchChanged,
    required this.onReset,
  });

  final RadarTimeBucket bucket;
  final RadarTypeFilter typeFilter;
  final String? courseFilter;
  final List<Course> courses;
  final TextEditingController searchCtrl;
  final int conflictCount;
  final ValueChanged<RadarTimeBucket> onBucketChanged;
  final ValueChanged<RadarTypeFilter> onTypeChanged;
  final ValueChanged<String?> onCourseChanged;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onReset;

  bool get hasActiveFilters =>
      bucket != RadarTimeBucket.upcoming ||
      typeFilter != RadarTypeFilter.all ||
      courseFilter != null ||
      searchCtrl.text.trim().isNotEmpty;

  int get _secondaryFilterCount =>
      (typeFilter != RadarTypeFilter.all ? 1 : 0) + (courseFilter != null ? 1 : 0);

  void _openMobileFiltersSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) {
        final c = ctx.obs;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text('Filter assessments', style: Theme.of(ctx).textTheme.titleMedium),
                    const Spacer(),
                    if (hasActiveFilters)
                      TextButton(
                        onPressed: () { onReset(); Navigator.pop(ctx); },
                        child: const Text('Reset'),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Text('Type', style: TextStyle(fontSize: 12.5, color: c.inkMuted)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final t in RadarTypeFilter.values)
                      if (t != RadarTypeFilter.conflicts || conflictCount > 0)
                        ChoiceChip(
                          label: Text(t == RadarTypeFilter.conflicts ? 'Conflicts ($conflictCount)' : t.label),
                          selected: typeFilter == t,
                          onSelected: (_) { onTypeChanged(t); Navigator.pop(ctx); },
                        ),
                  ],
                ),
                if (courses.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Text('Course', style: TextStyle(fontSize: 12.5, color: c.inkMuted)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      ChoiceChip(
                        label: const Text('All courses'),
                        selected: courseFilter == null,
                        onSelected: (_) { onCourseChanged(null); Navigator.pop(ctx); },
                      ),
                      for (final course in courses)
                        ChoiceChip(
                          label: Text(course.displayName, overflow: TextOverflow.ellipsis),
                          selected: courseFilter == course.id,
                          onSelected: (_) { onCourseChanged(course.id); Navigator.pop(ctx); },
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final extraFilters = (typeFilter != RadarTypeFilter.all && typeFilter != RadarTypeFilter.conflicts ? 1 : 0) +
        (courseFilter != null ? 1 : 0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MobileRadarFilterPills(
          bucket: bucket,
          typeFilter: typeFilter,
          conflictCount: conflictCount,
          extraFilterCount: extraFilters,
          padding: EdgeInsets.zero,
          showFiltersPill: false,
          includeDismissed: true,
          onSelectBucket: (b) {
            if (typeFilter == RadarTypeFilter.conflicts) onTypeChanged(RadarTypeFilter.all);
            onBucketChanged(b);
          },
          onToggleConflicts: () => onTypeChanged(
            typeFilter == RadarTypeFilter.conflicts ? RadarTypeFilter.all : RadarTypeFilter.conflicts,
          ),
          onOpenFiltersSheet: () => _openMobileFiltersSheet(context),
        ),
        const SizedBox(height: 8),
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

            if (constraints.maxWidth < 520) {
              return Row(
                children: [
                  Expanded(child: searchField),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 48),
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
            final typeDropdown = _PickerBox(
              child: DropdownButton<RadarTypeFilter>(
                value: safeTypeValue,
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
            );

            return Row(
              children: [
                Expanded(child: searchField),
                const SizedBox(width: 8),
                typeDropdown,
                if (courses.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  _PickerBox(
                    child: DropdownButton<String?>(
                      value: courses.any((x) => x.id == courseFilter) ? courseFilter : null,
                      hint: const Text('All courses', style: TextStyle(fontSize: 13)),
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
                              child: Text(
                                course.displayName,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 13),
                              ),
                            ),
                          ),
                      ],
                      onChanged: onCourseChanged,
                    ),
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

class _PickerBox extends StatelessWidget {
  const _PickerBox({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return DropdownButtonHideUnderline(
      child: Container(
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: ObservatoryRadius.chip,
          border: Border.all(color: c.hairlineStrong),
        ),
        child: child,
      ),
    );
  }
}
