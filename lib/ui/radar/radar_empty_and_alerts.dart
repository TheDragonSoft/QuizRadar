import 'package:flutter/material.dart';

import '../../core/plan/conflict_detector.dart';
import '../../theme/tokens.dart';
import '../shared/observatory_ui.dart';

/// Calm conflict / crunch / collision summary banner on Radar (`UC-08.4`, `UC-08.6`).
class RadarConflictBanner extends StatelessWidget {
  const RadarConflictBanner({
    super.key,
    required this.conflictCount,
    required this.crunches,
    required this.collisions,
    this.onInspectConflicts,
  });

  final int conflictCount;
  final List<CrunchCluster> crunches;
  final List<ClassCollision> collisions;
  final VoidCallback? onInspectConflicts;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final msg = conflictCount > 0
        ? '$conflictCount ${conflictCount == 1 ? 'assessment has' : 'assessments have'} disagreeing source details.'
        : (collisions.isNotEmpty ? collisions.first.summary : crunches.first.summary);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: (conflictCount > 0 ? c.critical : c.solarGold).withValues(alpha: 0.12),
        borderRadius: ObservatoryRadius.card,
        border: Border.all(
          color: (conflictCount > 0 ? c.critical : c.solarGold).withValues(alpha: 0.45),
        ),
      ),
      child: Row(
        children: [
          Icon(
            conflictCount > 0 ? Icons.compare_arrows_rounded : Icons.bolt_rounded,
            size: 18,
            color: conflictCount > 0 ? c.critical : c.high,
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(msg, style: TextStyle(fontSize: 13, color: c.ink))),
          if (onInspectConflicts != null)
            TextButton(onPressed: onInspectConflicts, child: const Text('Review')),
        ],
      ),
    );
  }
}

/// Honest empty state for Radar (`UC-04.1` A1/A2, `UC-04.2` reset),
/// presenting a cohesive syncing state when initial sync is still running,
/// and [ObservatoryEmptyState] with `radarClearSky` emblem on mobile.
class RadarEmptyState extends StatelessWidget {
  const RadarEmptyState({
    super.key,
    required this.hasAnyAssessments,
    required this.hasConnectedSources,
    required this.isReadOnly,
    required this.onResetFilters,
    required this.onOpenSettings,
    required this.onImportTimetable,
    required this.onAddAssessment,
    this.isSyncing = false,
    this.currentSyncSource,
    this.useCelestialEmblem = false,
  });

  final bool hasAnyAssessments, hasConnectedSources, isReadOnly, isSyncing;
  final bool useCelestialEmblem;
  final String? currentSyncSource;
  final VoidCallback onResetFilters, onOpenSettings, onImportTimetable, onAddAssessment;

  static String syncingTitleFor(String? source) => switch (source) {
    'moodle' => 'Syncing Moodle…',
    'gmail' => 'Syncing Gmail…',
    'ics' => 'Syncing calendar feeds…',
    _ => 'Syncing your sources…',
  };

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final showInitialSync = !hasAnyAssessments && isSyncing;

    final title = hasAnyAssessments
        ? 'No assessments match these filters'
        : showInitialSync
            ? syncingTitleFor(currentSyncSource)
            : 'No assessments tracked yet';

    final body = hasAnyAssessments
        ? 'Try switching time buckets or clearing your search.'
        : showInitialSync
            ? 'Courses and deadlines will appear here as soon as sync finishes.'
            : hasConnectedSources
                ? 'No upcoming assessments found yet. Sync again anytime, import your timetable, or add one manually.'
                : 'Connect Moodle or Gmail in Settings, import your timetable, or add your first assessment manually.';

    if (useCelestialEmblem && !showInitialSync) {
      final Widget? primaryAction = hasAnyAssessments
          ? FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(0, ObservatoryTouch.mobileMin)),
              onPressed: onResetFilters,
              child: const Text('Reset filters'),
            )
          : (!isReadOnly
              ? FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size(0, ObservatoryTouch.mobileMin)),
                  onPressed: onAddAssessment,
                  child: const Text('Add assessment'),
                )
              : null);
      final Widget? secondaryAction = hasAnyAssessments
          ? null
          : (!hasConnectedSources && !isSyncing
              ? OutlinedButton(
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, ObservatoryTouch.mobileMin)),
                  onPressed: onOpenSettings,
                  child: const Text('Connect Moodle'),
                )
              : (!isReadOnly
                  ? OutlinedButton(
                      style: OutlinedButton.styleFrom(minimumSize: const Size(0, ObservatoryTouch.mobileMin)),
                      onPressed: onImportTimetable,
                      child: const Text('Import timetable'),
                    )
                  : null));

      return ObservatoryEmptyState(
        emblem: ObservatoryEmptyEmblemKind.radarClearSky,
        title: title,
        body: body,
        primaryAction: primaryAction,
        secondaryAction: secondaryAction,
      );
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (showInitialSync)
              Semantics(
                liveRegion: true,
                child: Row(
                  children: [
                    ObservatorySpinner(size: 16, color: c.accent),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(title, style: Theme.of(context).textTheme.titleMedium),
                    ),
                  ],
                ),
              )
            else
              Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 6),
            Text(body, style: TextStyle(fontSize: 13, color: c.inkMuted, height: 1.4)),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (hasAnyAssessments)
                  FilledButton(onPressed: onResetFilters, child: const Text('Reset filters'))
                else ...[
                  if (!isReadOnly)
                    FilledButton(onPressed: onAddAssessment, child: const Text('Add assessment')),
                  if (!hasConnectedSources && !isSyncing)
                    OutlinedButton(onPressed: onOpenSettings, child: const Text('Connect Moodle')),
                  if (!isReadOnly)
                    OutlinedButton(onPressed: onImportTimetable, child: const Text('Import timetable')),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
