import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../theme/tokens.dart';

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

/// Filter chips, course picker, and local keyword search for Radar (`UC-04.2`).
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

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final b in RadarTimeBucket.values)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(b.label),
                    selected: bucket == b,
                    onSelected: (_) => onBucketChanged(b),
                  ),
                ),
            ],
          ),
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
                        onPressed: () {
                          searchCtrl.clear();
                          onSearchChanged('');
                        },
                        icon: const Icon(Icons.close_rounded, size: 16),
                      )
                    : null,
              ),
            );
            final courseDropdown = courses.isEmpty
                ? null
                : DropdownButtonHideUnderline(
                    child: Container(
                      height: 44,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(
                        color: c.surface,
                        borderRadius: ObservatoryRadius.chip,
                        border: Border.all(color: c.hairlineStrong),
                      ),
                      child: DropdownButton<String?>(
                        isExpanded: constraints.maxWidth < 520,
                        value: courses.any((x) => x.id == courseFilter)
                            ? courseFilter
                            : null,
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
                                constraints: const BoxConstraints(maxWidth: 180),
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
                  );

            if (courseDropdown == null) return searchField;
            if (constraints.maxWidth < 520) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  searchField,
                  const SizedBox(height: 8),
                  courseDropdown,
                ],
              );
            }
            return Row(
              children: [
                Expanded(child: searchField),
                const SizedBox(width: 8),
                courseDropdown,
              ],
            );
          },
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final t in RadarTypeFilter.values)
                if (t != RadarTypeFilter.conflicts || conflictCount > 0)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: FilterChip(
                      label: Text(
                        t == RadarTypeFilter.conflicts
                            ? 'Conflicts ($conflictCount)'
                            : t.label,
                      ),
                      selected: typeFilter == t,
                      onSelected: (_) => onTypeChanged(t),
                    ),
                  ),
              if (hasActiveFilters)
                TextButton(
                  onPressed: onReset,
                  child: const Text('Reset filters'),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
