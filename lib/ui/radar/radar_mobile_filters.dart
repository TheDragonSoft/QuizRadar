import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../theme/tokens.dart';
import '../shared/observatory_ui.dart';
import 'radar_filter_bar.dart';

/// Shared Observatory bottom sheet for filtering Radar assessments by type and course.
Future<void> showRadarFiltersSheet(
  BuildContext context, {
  required RadarTypeFilter typeFilter,
  required String? courseFilter,
  required List<Course> courses,
  required int conflictCount,
  required bool showReset,
  required VoidCallback onReset,
  required ValueChanged<RadarTypeFilter> onTypeChanged,
  required ValueChanged<String?> onCourseChanged,
}) => showObservatorySheet<void>(
  context,
  builder: (ctx) {
    final c = ctx.obs;
    return ObservatorySheetFrame(
      title: 'Filter assessments',
      trailing: showReset
          ? TextButton(
              onPressed: () { onReset(); Navigator.pop(ctx); },
              child: const Text('Reset'),
            )
          : null,
      contentPadding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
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
                      onSelected: (_) { observatoryHaptic(); onTypeChanged(t); Navigator.pop(ctx); },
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
                    onSelected: (_) { observatoryHaptic(); onCourseChanged(null); Navigator.pop(ctx); },
                  ),
                  for (final course in courses)
                    ChoiceChip(
                      label: Text(course.displayName, overflow: TextOverflow.ellipsis),
                      selected: courseFilter == course.id,
                      onSelected: (_) { observatoryHaptic(); onCourseChanged(course.id); Navigator.pop(ctx); },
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

/// Concept 3 standalone rounded filter pills (no heavy outer track bar).
class MobileRadarFilterPills extends StatelessWidget {
  const MobileRadarFilterPills({
    super.key,
    required this.bucket,
    required this.typeFilter,
    required this.conflictCount,
    required this.extraFilterCount,
    required this.onSelectBucket,
    required this.onToggleConflicts,
    required this.onOpenFiltersSheet,
    this.padding = const EdgeInsets.symmetric(horizontal: 16),
    this.showFiltersPill = true,
    this.includeDismissed = false,
  });

  final RadarTimeBucket bucket;
  final RadarTypeFilter typeFilter;
  final int conflictCount;
  final int extraFilterCount;
  final ValueChanged<RadarTimeBucket> onSelectBucket;
  final VoidCallback onToggleConflicts;
  final VoidCallback onOpenFiltersSheet;
  final EdgeInsetsGeometry padding;
  final bool showFiltersPill;
  final bool includeDismissed;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final activeBg = c.ink;
    final activeInk = isDark ? c.rail : Colors.white;
    final conflictActive = typeFilter == RadarTypeFilter.conflicts;
    final duration = ObservatoryMotion.resolve(context, ObservatoryMotion.micro);

    Widget pill({
      required String label,
      required bool active,
      required VoidCallback onTap,
      int? countBadge,
    }) =>
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: AnimatedContainer(
              duration: duration,
              curve: ObservatoryMotion.enterCurve,
              decoration: BoxDecoration(
                color: active ? activeBg : c.surface,
                borderRadius: ObservatoryRadius.pill,
                border: Border.all(color: active ? activeBg : c.hairline),
              ),
              child: Material(
                type: MaterialType.transparency,
                borderRadius: ObservatoryRadius.pill,
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  borderRadius: ObservatoryRadius.pill,
                  onTap: () { observatoryHaptic(); onTap(); },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          label,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: active ? activeInk : c.inkMuted,
                          ),
                        ),
                        if (countBadge != null && countBadge > 0) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                            decoration: BoxDecoration(
                              color: active ? c.badgeCritical : c.critical.withValues(alpha: 0.14),
                              borderRadius: ObservatoryRadius.pill,
                            ),
                            child: Text(
                              '$countBadge',
                              style: ObservatoryType.mono(
                                context,
                                size: 10.5,
                                weight: FontWeight.w800,
                                color: active ? Colors.white : c.critical,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: padding,
      child: Row(
        children: [
          pill(label: 'Upcoming', active: !conflictActive && bucket == RadarTimeBucket.upcoming, onTap: () => onSelectBucket(RadarTimeBucket.upcoming)),
          if (conflictCount > 0) pill(label: 'Conflicts', active: conflictActive, countBadge: conflictCount, onTap: onToggleConflicts),
          pill(label: 'Next 48h', active: !conflictActive && bucket == RadarTimeBucket.next48h, onTap: () => onSelectBucket(RadarTimeBucket.next48h)),
          pill(label: 'This week', active: !conflictActive && bucket == RadarTimeBucket.thisWeek, onTap: () => onSelectBucket(RadarTimeBucket.thisWeek)),
          pill(label: 'Date TBA', active: !conflictActive && bucket == RadarTimeBucket.undated, onTap: () => onSelectBucket(RadarTimeBucket.undated)),
          pill(label: 'Past', active: !conflictActive && bucket == RadarTimeBucket.past, onTap: () => onSelectBucket(RadarTimeBucket.past)),
          if (includeDismissed) pill(label: 'Dismissed', active: !conflictActive && bucket == RadarTimeBucket.dismissed, onTap: () => onSelectBucket(RadarTimeBucket.dismissed)),
          if (showFiltersPill) pill(label: extraFilterCount > 0 ? 'Filters ($extraFilterCount)' : 'Filters', active: extraFilterCount > 0, onTap: onOpenFiltersSheet),
        ],
      ),
    );
  }
}

/// Concept 2 uppercase mono date-group splitter with subtle horizontal rule.
class MobileDateSplitter extends StatelessWidget {
  const MobileDateSplitter({super.key, required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Row(
        children: [
          Text(
            label.toUpperCase(),
            style: ObservatoryType.mono(
              context,
              size: 10.5,
              weight: FontWeight.w700,
              color: c.inkMuted,
            ).copyWith(letterSpacing: 0.9),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Container(
              height: 1,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [c.hairline, c.hairline.withValues(alpha: 0)],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
