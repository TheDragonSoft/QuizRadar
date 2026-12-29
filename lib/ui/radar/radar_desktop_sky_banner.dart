import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../core/plan/conflict_detector.dart';
import '../../core/plan/event_time_classifier.dart';
import '../../core/plan/schedule_resolver.dart';
import '../../core/util/date_formatters.dart';
import '../../core/util/external_url_guard.dart';
import '../../theme/celestial_sky.dart';
import '../../theme/tokens.dart';
import '../shared/observatory_ui.dart';

/// Compact signature Desktop `CelestialSky` horizon banner (`~98–114px`) restoring
/// the 3-layer glowing Sun (`Solar Dawn`) and 44 twinkling stars + constellations
/// + radar azimuth arcs (`Obsidian Night`) with frosted-glass triage pills.
class RadarDesktopSkyBanner extends StatelessWidget {
  const RadarDesktopSkyBanner({
    super.key,
    required this.themeMode,
    required this.now,
    required this.nextUp,
    required this.nextUpCourse,
    required this.todayBriefing,
    required this.urgent48hCount,
    required this.conflictCount,
    required this.crunches,
    required this.collisions,
    required this.unseenChanges,
    required this.isReadOnly,
    required this.onInspectNextUp,
    required this.onInspectConflicts,
    required this.onOpenChanges,
    required this.onMarkAllSeen,
    required this.onOpenSchedule,
  });

  final AppThemeMode themeMode;
  final DateTime now;
  final Assessment? nextUp;
  final Course? nextUpCourse;
  final TodayClassesBriefing todayBriefing;
  final int urgent48hCount;
  final int conflictCount;
  final List<CrunchCluster> crunches;
  final List<ClassCollision> collisions;
  final List<ChangeEvent> unseenChanges;
  final bool isReadOnly;
  final ValueChanged<Assessment> onInspectNextUp;
  final VoidCallback onInspectConflicts;
  final VoidCallback onOpenChanges;
  final VoidCallback onMarkAllSeen;
  final VoidCallback onOpenSchedule;

  @override
  Widget build(BuildContext context) {
    final nextClass = todayBriefing.nextClass;
    final item = nextUp;
    final days = item?.daysUntil(now);
    final countdownBadge = item == null
        ? 'Clear sky'
        : (days == null ? 'Date TBA' : formatCountdownLabel(days));
    final primaryLine = item != null
        ? '${nextUpCourse?.displayName ?? item.courseName ?? item.type.label} · ${item.title}'
        : (nextClass != null
            ? 'Next class: ${nextClass.courseName}'
            : 'No upcoming deadlines right now.');
    final metaLine = item != null
        ? formatInlineCardMeta([
            formatHumanDate(item.dateIso, now: now, useRelative: true),
            formatAssessmentTimeBadge(item),
            formatRoomLabel(item.room),
          ])
        : (nextClass != null
            ? formatInlineCardMeta(['${nextClass.startTime}–${nextClass.endTime}', formatRoomLabel(nextClass.room)])
            : 'All upcoming deadlines and classes stay tracked here.');
    final isDawn = themeMode == AppThemeMode.solarDawn;
    final glassFill = isDawn ? ObservatorySkyTokens.glassFillDawn : ObservatorySkyTokens.glassPillDark;

    return CelestialSky(
      mode: themeMode,
      borderRadius: ObservatoryRadius.card,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        child: Wrap(
          spacing: 18,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: WrapAlignment.spaceBetween,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: InkWell(
                onTap: item != null
                    ? () => onInspectNextUp(item)
                    : (nextClass != null ? onOpenSchedule : null),
                borderRadius: ObservatoryRadius.chip,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8.5, vertical: 2.5),
                            decoration: const BoxDecoration(
                              color: ObservatorySkyTokens.goldPillFill,
                              borderRadius: ObservatoryRadius.pill,
                            ),
                            child: Text(
                              countdownBadge,
                              style: ObservatoryType.mono(
                                context,
                                size: 10.5,
                                weight: FontWeight.w800,
                                color: ObservatorySkyTokens.goldPillInk,
                              ),
                            ),
                          ),
                          if (urgent48hCount > 0)
                            Text(
                              '$urgent48hCount due in 48h',
                              style: ObservatoryType.mono(
                                context,
                                size: 11,
                                weight: FontWeight.w700,
                                color: ObservatorySkyTokens.goldSoftText,
                              ),
                            ),
                          if (nextClass != null && item != null)
                            InkWell(
                              onTap: onOpenSchedule,
                              borderRadius: ObservatoryRadius.pill,
                              child: Text(
                                '· Next class ${nextClass.startTime}',
                                style: ObservatoryType.mono(
                                  context,
                                  size: 11,
                                  color: Colors.white.withValues(alpha: 0.80),
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        primaryLine,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.25,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 2.5),
                      Text(
                        metaLine,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ObservatoryType.mono(
                          context,
                          size: 11.5,
                          color: Colors.white.withValues(alpha: 0.82),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (conflictCount > 0)
                  _SkyGlassPill(
                    icon: Icons.warning_amber_rounded,
                    label: '$conflictCount ${conflictCount == 1 ? 'conflict' : 'conflicts'}',
                    fill: glassFill,
                    accent: ObservatoryColors.obsidianNight.critical,
                    onTap: onInspectConflicts,
                  )
                else if (collisions.isNotEmpty)
                  _SkyGlassPill(
                    icon: Icons.event_busy_rounded,
                    label: '${collisions.length} class ${collisions.length == 1 ? 'overlap' : 'overlaps'}',
                    fill: glassFill,
                    accent: ObservatorySkyTokens.goldPillFill,
                    onTap: onOpenSchedule,
                  )
                else if (crunches.isNotEmpty)
                  _SkyGlassPill(
                    icon: Icons.bolt_rounded,
                    label: '${crunches.length} crunch ${crunches.length == 1 ? 'window' : 'windows'}',
                    fill: glassFill,
                    accent: ObservatorySkyTokens.goldPillFill,
                    onTap: null,
                  ),
                if (unseenChanges.isNotEmpty)
                  _SkyGlassPill(
                    icon: Icons.notifications_active_outlined,
                    label: '${unseenChanges.length} ${unseenChanges.length == 1 ? 'update' : 'updates'}',
                    fill: glassFill,
                    accent: ObservatoryColors.obsidianNight.calm,
                    onTap: onOpenChanges,
                  ),
                if (unseenChanges.isNotEmpty && !isReadOnly)
                  _SkyGlassPill(
                    icon: Icons.done_all_rounded,
                    label: 'Mark seen',
                    fill: glassFill,
                    accent: Colors.white,
                    onTap: onMarkAllSeen,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SkyGlassPill extends StatelessWidget {
  const _SkyGlassPill({
    required this.icon,
    required this.label,
    required this.fill,
    required this.accent,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color fill;
  final Color accent;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: fill,
      borderRadius: ObservatoryRadius.pill,
      child: InkWell(
        onTap: onTap == null ? null : () { observatoryHaptic(); onTap!(); },
        borderRadius: ObservatoryRadius.pill,
        child: Container(
          constraints: const BoxConstraints(minHeight: 36),
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: ObservatoryRadius.pill,
            border: Border.all(color: accent.withValues(alpha: 0.48)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: accent),
              const SizedBox(width: 6),
              Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white)),
            ],
          ),
        ),
      ),
    );
  }
}
