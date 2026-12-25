import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../core/plan/schedule_resolver.dart';
import '../../core/util/external_url_guard.dart';
import '../../theme/tokens.dart';
import '../shared/observatory_ui.dart';

/// Starlit Next Up focus card inside Concept 3's Radar Pulse Column.
class PulseNextUpCard extends StatelessWidget {
  const PulseNextUpCard({
    super.key, required this.assessment, required this.courseName,
    required this.urgent48hCount, required this.now, required this.onTap,
  });

  final Assessment assessment;
  final String courseName;
  final int urgent48hCount;
  final DateTime now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final extra48h = (urgent48hCount - 1).clamp(0, 99);
    final days = assessment.daysUntil(now);
    final when = days == null
        ? 'Date TBA'
        : (days == 0 ? 'Today' : (days == 1 ? 'Tomorrow' : (days > 1 ? 'In $days days' : assessment.dateIso ?? 'Past')));
    final meta = [
      when,
      if (assessment.startTime != null && assessment.startTime!.isNotEmpty) assessment.startTime!,
      if (assessment.room != null && assessment.room!.isNotEmpty) 'Room ${assessment.room!}',
    ].join(' · ');

    const dark = ObservatoryColors.obsidianNight;
    return ObservatoryPressScale(
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Material(
          color: Colors.transparent,
          borderRadius: ObservatoryRadius.sheet,
          child: InkWell(
            onTap: () { observatoryHaptic(); onTap(); },
            borderRadius: ObservatoryRadius.sheet,
            child: Container(
              padding: const EdgeInsets.all(15),
              decoration: BoxDecoration(
                borderRadius: ObservatoryRadius.sheet,
                border: Border.all(color: dark.dockBorder),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color.lerp(dark.surfaceElevated, dark.accent, 0.10)!, dark.skyBottom],
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                        decoration: const BoxDecoration(color: ObservatorySkyTokens.goldPillFill, borderRadius: ObservatoryRadius.pill),
                        child: const Text(
                          'NEXT UP',
                          style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: ObservatorySkyTokens.goldPillInk, letterSpacing: 0.4),
                        ),
                      ),
                      const Spacer(),
                      if (extra48h > 0)
                        Text(
                          '+$extra48h in 48h',
                          style: ObservatoryType.mono(context, size: 10.5, weight: FontWeight.w700, color: ObservatorySkyTokens.goldSoftText),
                        ),
                    ],
                  ),
                  const SizedBox(height: 9),
                  Text(assessment.title, maxLines: 2, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: Colors.white, letterSpacing: -0.2)),
                  const SizedBox(height: 3),
                  Text(courseName, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color.lerp(dark.accent, Colors.white, 0.30)!)),
                  const SizedBox(height: 6),
                  Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: ObservatoryType.mono(context, size: 11, color: dark.inkSecondary)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Source conflict / crunch summary card for the Pulse Column.
class PulseConflictCard extends StatelessWidget {
  const PulseConflictCard({
    super.key, required this.conflictCount, required this.crunchCount,
    required this.collisionCount, required this.onReview,
  });

  final int conflictCount, crunchCount, collisionCount;
  final VoidCallback? onReview;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final headline = conflictCount > 0
        ? '$conflictCount source ${conflictCount == 1 ? 'disagreement' : 'disagreements'}'
        : collisionCount > 0
            ? '$collisionCount class ${collisionCount == 1 ? 'collision' : 'collisions'}'
            : '$crunchCount heavy crunch ${crunchCount == 1 ? 'window' : 'windows'}';
    final detail = conflictCount > 0
        ? 'Different dates or rooms were reported across connected sources.'
        : 'Multiple deadlines or class times overlap this week.';

    return ObservatoryInteractiveCard(
      onTap: onReview,
      borderRadius: ObservatoryRadius.sheet,
      backgroundColor: c.critical.withValues(alpha: 0.12),
      borderColor: c.critical.withValues(alpha: 0.36),
      haptic: true,
      padding: const EdgeInsets.all(13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.warning_amber_rounded, size: 15, color: c.critical),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  headline,
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.critical),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(detail, style: TextStyle(fontSize: 11.5, color: c.inkMuted, height: 1.35)),
          if (onReview != null) ...[
            const SizedBox(height: 6),
            Text('Review conflict →', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: c.accent)),
          ],
        ],
      ),
    );
  }
}

/// Unseen changes card for the Pulse Column.
class PulseChangesCard extends StatelessWidget {
  const PulseChangesCard({
    super.key, required this.events, required this.isReadOnly,
    required this.onSelect, required this.onMarkAllSeen,
  });

  final List<ChangeEvent> events;
  final bool isReadOnly;
  final ValueChanged<ChangeEvent> onSelect;
  final VoidCallback onMarkAllSeen;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: c.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'What changed (${events.length})',
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: c.inkMuted),
                ),
              ),
              if (!isReadOnly)
                InkWell(
                  onTap: onMarkAllSeen,
                  borderRadius: BorderRadius.circular(6),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                    child: Text('Mark seen', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: c.accent)),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          for (final ev in events.take(3))
            ObservatoryHoverTile(
              onTap: () => onSelect(ev),
              borderRadius: ObservatoryRadius.chip,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
              haptic: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(width: 7, height: 7, decoration: BoxDecoration(color: c.calm, shape: BoxShape.circle)),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          ev.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.ink),
                        ),
                      ),
                    ],
                  ),
                  if (ev.summary.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(left: 14, top: 2),
                      child: Text(
                        ev.summary,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ObservatoryType.mono(context, size: 11, color: c.calm, weight: FontWeight.w600),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Next class footer pill card inside the Pulse Column.
class PulseNextClassCard extends StatelessWidget {
  const PulseNextClassCard({super.key, required this.briefing, required this.onTap});

  final TodayClassesBriefing briefing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final next = briefing.nextClass;
    final roomLabel = next == null ? '' : formatRoomLabel(next.room);
    final detail = next == null
        ? 'No more classes today'
        : '${next.startTime}${roomLabel.isNotEmpty && roomLabel != '—' ? ' · $roomLabel' : ''}';

    return ObservatoryInteractiveCard(
      onTap: onTap,
      borderRadius: ObservatoryRadius.card,
      haptic: true,
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('Next class · ', style: TextStyle(fontSize: 11.5, color: c.inkMuted)),
              Expanded(
                child: Text(
                  detail,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ObservatoryType.mono(context, size: 11, weight: FontWeight.w700, color: c.ink),
                ),
              ),
            ],
          ),
          if (next != null) ...[
            const SizedBox(height: 3),
            Text(
              next.courseName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.inkMuted),
            ),
          ],
        ],
      ),
    );
  }
}
