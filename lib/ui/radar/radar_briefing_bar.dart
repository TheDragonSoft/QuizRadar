import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../core/plan/conflict_detector.dart';
import '../../core/plan/schedule_resolver.dart';
import '../../core/util/date_formatters.dart';
import '../../core/util/external_url_guard.dart';
import '../../theme/tokens.dart';
import '../shared/observatory_ui.dart';

/// Quiet tonal Desktop Radar Briefing + Triage bar replacing the old 4-column
/// Pulse sidebar. Shows today's next class or 48h pressure on the left and
/// actionable conflict/update triage pills on the right (only when non-zero).
class RadarBriefingBar extends StatelessWidget {
  const RadarBriefingBar({
    super.key,
    required this.todayBriefing,
    required this.urgent48hCount,
    required this.conflictCount,
    required this.crunches,
    required this.collisions,
    required this.unseenChanges,
    required this.isReadOnly,
    required this.onInspectConflicts,
    required this.onOpenChanges,
    required this.onMarkAllSeen,
    required this.onOpenSchedule,
  });

  final TodayClassesBriefing todayBriefing;
  final int urgent48hCount;
  final int conflictCount;
  final List<CrunchCluster> crunches;
  final List<ClassCollision> collisions;
  final List<ChangeEvent> unseenChanges;
  final bool isReadOnly;
  final VoidCallback onInspectConflicts;
  final VoidCallback onOpenChanges;
  final VoidCallback onMarkAllSeen;
  final VoidCallback onOpenSchedule;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final nextClass = todayBriefing.nextClass;
    final hasTriage = conflictCount > 0 || crunches.isNotEmpty || collisions.isNotEmpty || unseenChanges.isNotEmpty;
    final hasStatus = nextClass != null || urgent48hCount > 0;

    if (!hasTriage && !hasStatus) return const SizedBox.shrink();

    final statusTitle = nextClass != null
        ? 'Next: ${nextClass.courseName}'
        : (urgent48hCount > 0
            ? '$urgent48hCount ${urgent48hCount == 1 ? 'item' : 'items'} due within 48h'
            : 'Clear horizon today');
    final statusMeta = nextClass != null
        ? formatInlineCardMeta([nextClass.startTime, formatRoomLabel(nextClass.room)])
        : (urgent48hCount > 0 ? 'Focus window' : '');

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: ObservatoryRadius.card,
        border: Border.all(color: c.hairline),
      ),
      child: Wrap(
        spacing: 12,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: WrapAlignment.spaceBetween,
        children: [
          InkWell(
            onTap: nextClass != null ? onOpenSchedule : null,
            borderRadius: ObservatoryRadius.chip,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    nextClass != null ? Icons.schedule_rounded : Icons.radar_rounded,
                    size: 15,
                    color: urgent48hCount > 0 && nextClass == null ? c.solarGold : c.accent,
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      statusTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.ink),
                    ),
                  ),
                  if (statusMeta.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Text(
                      statusMeta,
                      style: ObservatoryType.mono(context, size: 11.5, color: c.inkMuted),
                    ),
                  ],
                  if (nextClass != null && urgent48hCount > 0) ...[
                    const SizedBox(width: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: const BoxDecoration(
                        color: ObservatorySkyTokens.goldPillFill,
                        borderRadius: ObservatoryRadius.pill,
                      ),
                      child: Text(
                        '$urgent48hCount in 48h',
                        style: ObservatoryType.mono(
                          context,
                          size: 10.5,
                          weight: FontWeight.w800,
                          color: ObservatorySkyTokens.goldPillInk,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (hasTriage)
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (conflictCount > 0)
                  _TriagePill(
                    icon: Icons.warning_amber_rounded,
                    label: '$conflictCount ${conflictCount == 1 ? 'conflict' : 'conflicts'}',
                    color: c.critical,
                    onTap: onInspectConflicts,
                  )
                else if (collisions.isNotEmpty)
                  _TriagePill(
                    icon: Icons.event_busy_rounded,
                    label: '${collisions.length} class ${collisions.length == 1 ? 'overlap' : 'overlaps'}',
                    color: c.solarGold,
                    onTap: onOpenSchedule,
                  )
                else if (crunches.isNotEmpty)
                  _TriagePill(
                    icon: Icons.bolt_rounded,
                    label: '${crunches.length} crunch ${crunches.length == 1 ? 'window' : 'windows'}',
                    color: c.solarGold,
                    onTap: null,
                  ),
                if (unseenChanges.isNotEmpty)
                  _TriagePill(
                    icon: Icons.notifications_active_outlined,
                    label: '${unseenChanges.length} ${unseenChanges.length == 1 ? 'update' : 'updates'}',
                    color: c.calm,
                    onTap: onOpenChanges,
                  ),
                if (unseenChanges.isNotEmpty && !isReadOnly)
                  TextButton(
                    style: TextButton.styleFrom(
                      minimumSize: const Size(0, 36),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: onMarkAllSeen,
                    child: const Text('Mark seen', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _TriagePill extends StatelessWidget {
  const _TriagePill({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color.withValues(alpha: 0.13),
      borderRadius: ObservatoryRadius.pill,
      child: InkWell(
        onTap: onTap == null ? null : () { observatoryHaptic(); onTap!(); },
        borderRadius: ObservatoryRadius.pill,
        child: Container(
          constraints: const BoxConstraints(minHeight: 36),
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: ObservatoryRadius.pill,
            border: Border.all(color: color.withValues(alpha: 0.36)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: color),
              const SizedBox(width: 6),
              Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: color)),
            ],
          ),
        ),
      ),
    );
  }
}
