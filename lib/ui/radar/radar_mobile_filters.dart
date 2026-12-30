import 'package:flutter/material.dart';

import '../../theme/tokens.dart';
import '../shared/observatory_ui.dart';
import 'radar_filter_bar.dart';

export 'radar_filters_sheet.dart';

/// Celestial Observatory filter strip.
/// Uses non-clipping `Wrap` on desktop (`wrap: true`) and a horizontal
/// scrollable strip with right-edge fade + pinned `Filters` chip on mobile (`wrap: false`).
class MobileRadarFilterPills extends StatelessWidget {
  const MobileRadarFilterPills({
    super.key, required this.bucket, required this.typeFilter, required this.conflictCount,
    required this.extraFilterCount, required this.onSelectBucket, required this.onToggleConflicts,
    required this.onOpenFiltersSheet, this.padding = const EdgeInsets.symmetric(horizontal: 16),
    this.showFiltersPill = true, this.includeDismissed = false, this.wrap = false,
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
    final conflictActive = typeFilter == RadarTypeFilter.conflicts;
    final duration = ObservatoryMotion.resolve(context, ObservatoryMotion.micro);

    Widget pill({
      required String label,
      required bool active,
      required VoidCallback onTap,
      int? countBadge,
      bool isCritical = false,
    }) {
      final activeBg = isCritical ? c.critical.withValues(alpha: 0.14) : c.accentSoft;
      final activeBorder = isCritical ? c.critical : c.accent;
      final activeFg = isCritical ? c.critical : c.accent;
      return Semantics(
        button: true,
        selected: active,
        label: countBadge != null && countBadge > 0 ? '$label, $countBadge' : label,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: AnimatedContainer(
            duration: duration,
            curve: ObservatoryMotion.enterCurve,
            decoration: BoxDecoration(
              color: active ? activeBg : c.surface,
              borderRadius: ObservatoryRadius.pill,
              border: Border.all(color: active ? activeBorder : c.hairline),
            ),
            child: Material(
              type: MaterialType.transparency,
              borderRadius: ObservatoryRadius.pill,
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                borderRadius: ObservatoryRadius.pill,
                onTap: () { ObservatoryHaptics.selection(); onTap(); },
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
                            color: active ? activeFg : c.inkMuted,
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
        ),
      );
    }

    final bucketPills = <Widget>[
      pill(label: 'Upcoming', active: !conflictActive && bucket == RadarTimeBucket.upcoming, onTap: () => onSelectBucket(RadarTimeBucket.upcoming)),
      if (conflictCount > 0) pill(label: 'Conflicts', active: conflictActive, countBadge: conflictCount, isCritical: true, onTap: onToggleConflicts),
      pill(label: 'Next 48h', active: !conflictActive && bucket == RadarTimeBucket.next48h, onTap: () => onSelectBucket(RadarTimeBucket.next48h)),
      pill(label: 'This week', active: !conflictActive && bucket == RadarTimeBucket.thisWeek, onTap: () => onSelectBucket(RadarTimeBucket.thisWeek)),
      pill(label: 'Date TBA', active: !conflictActive && bucket == RadarTimeBucket.undated, onTap: () => onSelectBucket(RadarTimeBucket.undated)),
      pill(label: 'Past', active: !conflictActive && bucket == RadarTimeBucket.past, onTap: () => onSelectBucket(RadarTimeBucket.past)),
      if (includeDismissed) pill(label: 'Dismissed', active: !conflictActive && bucket == RadarTimeBucket.dismissed, onTap: () => onSelectBucket(RadarTimeBucket.dismissed)),
    ];

    if (wrap) {
      return Padding(
        padding: padding,
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ...bucketPills,
            if (showFiltersPill)
              pill(
                label: extraFilterCount > 0 ? 'Filters ($extraFilterCount)' : 'Filters',
                active: extraFilterCount > 0,
                onTap: onOpenFiltersSheet,
              ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(right: 12),
      child: Row(
        children: [
          Expanded(
            child: ShaderMask(
              shaderCallback: (bounds) => const LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                stops: [0.0, 0.88, 1.0],
                colors: [Colors.white, Colors.white, Colors.transparent],
              ).createShader(bounds),
              blendMode: BlendMode.dstIn,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(16, 0, 22, 0),
                child: Row(
                  children: [
                    for (var i = 0; i < bucketPills.length; i++) ...[
                      bucketPills[i],
                      if (i < bucketPills.length - 1) const SizedBox(width: 8),
                    ],
                  ],
                ),
              ),
            ),
          ),
          if (showFiltersPill) ...[
            const SizedBox(width: 6),
            _PinnedFiltersButton(
              activeCount: extraFilterCount,
              onTap: onOpenFiltersSheet,
            ),
          ],
        ],
      ),
    );
  }
}

class _PinnedFiltersButton extends StatelessWidget {
  const _PinnedFiltersButton({required this.activeCount, required this.onTap});

  final int activeCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final active = activeCount > 0;
    return Semantics(
      button: true,
      selected: active,
      label: active ? 'Filters, $activeCount active' : 'Filters',
      child: Tooltip(
        message: active ? 'Filters ($activeCount active)' : 'Filters',
        child: Material(
          color: active ? c.accentSoft : c.surface,
          shape: RoundedRectangleBorder(
            borderRadius: ObservatoryRadius.pill,
            side: BorderSide(color: active ? c.accent : c.hairlineStrong),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () { ObservatoryHaptics.selection(); onTap(); },
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minWidth: ObservatoryTouch.mobileMin,
                minHeight: ObservatoryTouch.mobileMin,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 11),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.tune_rounded, size: 17, color: active ? c.accent : c.inkSecondary),
                    if (active) ...[
                      const SizedBox(width: 5),
                      Text(
                        '$activeCount',
                        style: ObservatoryType.mono(context, size: 11.5, weight: FontWeight.w800, color: c.accent),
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
      child: LayoutBuilder(
        builder: (context, constraints) {
          final maxLabelW = (constraints.maxWidth - (count != null ? 56 : 32)).clamp(80.0, double.infinity);
          return Row(
            children: [
              if (dotColor != null) ...[
                ExcludeSemantics(
                  child: Container(width: 7, height: 7, decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle)),
                ),
                const SizedBox(width: 7),
              ],
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxLabelW),
                child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: c.inkMuted)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Container(
                  height: 1,
                  decoration: BoxDecoration(gradient: LinearGradient(colors: [c.hairline, c.hairline.withValues(alpha: 0.15)])),
                ),
              ),
              if (count != null) ...[
                const SizedBox(width: 8),
                Text('$count', style: ObservatoryType.mono(context, size: 11, color: c.inkMuted)),
              ],
            ],
          );
        },
      ),
    );
  }
}
