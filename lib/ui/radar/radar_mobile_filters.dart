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
                    onSelected: (_) { observatoryHaptic(); setSheetState(() => localGroup = g); onGroupByChanged(g); },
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
                      onSelected: (_) { observatoryHaptic(); setSheetState(() => localType = t); onTypeChanged(t); },
                    ),
              ]),
              if (courses.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text('Course', style: TextStyle(fontSize: 12.5, color: c.inkMuted)),
                const SizedBox(height: 6),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  ChoiceChip(
                    label: const Text('All courses'), selected: localCourse == null,
                    onSelected: (_) { observatoryHaptic(); setSheetState(() => localCourse = null); onCourseChanged(null); },
                  ),
                  for (final course in courses)
                    ChoiceChip(
                      label: Text(course.displayName, overflow: TextOverflow.ellipsis),
                      selected: localCourse == course.id,
                      onSelected: (_) { observatoryHaptic(); setSheetState(() => localCourse = course.id); onCourseChanged(course.id); },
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

/// Standalone rounded filter pills. Uses non-clipping `Wrap` on desktop (`wrap: true`)
/// and horizontal scroll on compact mobile (`wrap: false`).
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
    this.wrap = false,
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
  final bool wrap;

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
    }) => MouseRegion(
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
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: wrap ? 36 : ObservatoryTouch.mobileMin,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7.5),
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

    final pills = <Widget>[
      pill(label: 'Upcoming', active: !conflictActive && bucket == RadarTimeBucket.upcoming, onTap: () => onSelectBucket(RadarTimeBucket.upcoming)),
      if (conflictCount > 0) pill(label: 'Conflicts', active: conflictActive, countBadge: conflictCount, onTap: onToggleConflicts),
      pill(label: 'Next 48h', active: !conflictActive && bucket == RadarTimeBucket.next48h, onTap: () => onSelectBucket(RadarTimeBucket.next48h)),
      pill(label: 'This week', active: !conflictActive && bucket == RadarTimeBucket.thisWeek, onTap: () => onSelectBucket(RadarTimeBucket.thisWeek)),
      pill(label: 'Date TBA', active: !conflictActive && bucket == RadarTimeBucket.undated, onTap: () => onSelectBucket(RadarTimeBucket.undated)),
      pill(label: 'Past', active: !conflictActive && bucket == RadarTimeBucket.past, onTap: () => onSelectBucket(RadarTimeBucket.past)),
      if (includeDismissed) pill(label: 'Dismissed', active: !conflictActive && bucket == RadarTimeBucket.dismissed, onTap: () => onSelectBucket(RadarTimeBucket.dismissed)),
      if (showFiltersPill) pill(label: extraFilterCount > 0 ? 'Filters ($extraFilterCount)' : 'Filters', active: extraFilterCount > 0, onTap: onOpenFiltersSheet),
    ];

    if (wrap) {
      return Padding(
        padding: padding,
        child: Wrap(spacing: 8, runSpacing: 8, children: pills),
      );
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: padding,
      child: Row(
        children: [
          for (var i = 0; i < pills.length; i++) ...[
            pills[i],
            if (i < pills.length - 1) const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }
}

/// Calm sentence-case section splitter with optional color dot, subtle rule,
/// and right-aligned tabular item count.
class MobileDateSplitter extends StatelessWidget {
  const MobileDateSplitter({
    super.key,
    required this.label,
    this.count,
    this.dotColor,
    this.padding = const EdgeInsets.fromLTRB(16, 10, 16, 8),
  });

  final String label;
  final int? count;
  final Color? dotColor;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return Padding(
      padding: padding,
      child: Row(
        children: [
          if (dotColor != null) ...[
            Container(width: 7, height: 7, decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle)),
            const SizedBox(width: 7),
          ],
          Text(
            label,
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: c.inkMuted),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Container(
              height: 1,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [c.hairline, c.hairline.withValues(alpha: 0.15)],
                ),
              ),
            ),
          ),
          if (count != null) ...[
            const SizedBox(width: 8),
            Text(
              '$count',
              style: ObservatoryType.mono(context, size: 11, color: c.inkMuted),
            ),
          ],
        ],
      ),
    );
  }
}
