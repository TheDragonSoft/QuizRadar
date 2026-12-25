import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../core/plan/schedule_resolver.dart';
import '../../theme/tokens.dart';

/// Subject-first class tile honoring `WeekParity`, `Cancelled`, `Moved`,
/// and `Extra session` exceptions (`UC-03.1`, `UC-03.6`–`03.8`).
class ScheduleSessionTile extends StatelessWidget {
  const ScheduleSessionTile({
    super.key,
    required this.session,
    required this.onTap,
  });

  final ResolvedClassSession session;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = parseHexColor(session.colorHex);
    final fill = session.isCancelled ? c.surfaceElevated : c.surface;
    final border = session.isCancelled
        ? c.hairline
        : accent.withValues(alpha: isDark ? 0.55 : 0.42);
    final secondaryInk = isDark ? const Color(0xFFCBD5E1) : c.inkMuted;
    final roomText = session.room?.trim().isNotEmpty == true
        ? session.room!.trim()
        : kUnknownDisplay;

    return Semantics(
      button: onTap != null,
      label:
          '${session.courseName}, ${session.startTime} to ${session.endTime}, Room $roomText'
          '${session.provenanceLabel != null ? ', ${session.provenanceLabel}' : ''}',
      child: Material(
        color: fill,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.hardEdge,
        child: InkWell(
          onTap: onTap,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: border),
            ),
            padding: const EdgeInsets.fromLTRB(8, 6, 7, 5),
            child: LayoutBuilder(
              builder: (ctx, box) {
                final compact = box.maxHeight < 42;
                return ClipRect(
                  child: SingleChildScrollView(
                    physics: const NeverScrollableScrollPhysics(),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                color: session.isCancelled ? c.hairlineStrong : accent,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 5),
                            Expanded(
                              child: Text(
                                session.courseName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: session.isCancelled ? c.inkMuted : c.ink,
                                  decoration: session.isCancelled ? TextDecoration.lineThrough : null,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (!compact)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              '${session.startTime}–${session.endTime} · $roomText',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: ObservatoryType.mono(context, size: 10, color: secondaryInk),
                            ),
                          ),
                        if (box.maxHeight >= 56 && session.provenanceLabel != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              session.provenanceLabel!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: session.isCancelled ? c.critical : c.solarGold,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Visually distinct personal/custom calendar event tile (`UC-03.9`) using
/// the `eventAccent` semantic token + calendar icon for non-color clarity.
class ScheduleCustomEventTile extends StatelessWidget {
  const ScheduleCustomEventTile({
    super.key,
    required this.event,
    required this.onTap,
  });

  final CustomCalendarEvent event;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final secondaryInk = isDark ? const Color(0xFFCBD5E1) : c.inkMuted;
    final timeStr = event.startTime != null
        ? '${event.startTime}${event.endTime != null ? '–${event.endTime}' : ''}'
        : '';
    return Semantics(
      button: onTap != null,
      label: 'Personal event: ${event.title}${timeStr.isNotEmpty ? ', $timeStr' : ''}',
      child: Material(
        color: c.surface,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.hardEdge,
        child: InkWell(
          onTap: onTap,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: c.eventAccent.withValues(alpha: 0.50)),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Container(width: 7, height: 7, decoration: BoxDecoration(color: c.eventAccent, shape: BoxShape.circle)),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        event.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: c.ink),
                      ),
                    ),
                  ],
                ),
                if (timeStr.isNotEmpty)
                  Text(
                    timeStr,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ObservatoryType.mono(context, size: 10, color: secondaryInk),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Compact All-Day / Unscheduled-time deadlines & personal events pill strip.
class ScheduleAllDayStripCell extends StatelessWidget {
  const ScheduleAllDayStripCell({
    super.key,
    required this.assessments,
    required this.allDayEvents,
    required this.onSelectAssessment,
    required this.onTapOverflow,
  });

  final List<Assessment> assessments;
  final List<CustomCalendarEvent> allDayEvents;
  final ValueChanged<Assessment> onSelectAssessment;
  final VoidCallback onTapOverflow;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final total = assessments.length + allDayEvents.length;
    if (total == 0) return const SizedBox.shrink();

    final visibleAssess = assessments.take(2).toList();
    final remainingCap = (2 - visibleAssess.length).clamp(0, 2);
    final visibleEvents = allDayEvents.take(remainingCap).toList();

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final a in visibleAssess)
            Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: InkWell(
                onTap: () => onSelectAssessment(a),
                borderRadius: ObservatoryRadius.chip,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: c.critical.withValues(alpha: 0.12),
                    borderRadius: ObservatoryRadius.chip,
                  ),
                  child: Text(
                    a.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: c.critical),
                  ),
                ),
              ),
            ),
          for (final ev in visibleEvents)
            Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: InkWell(
                onTap: onTapOverflow,
                borderRadius: ObservatoryRadius.chip,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: c.accentSoft,
                    borderRadius: ObservatoryRadius.chip,
                  ),
                  child: Text(
                    ev.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: c.accent),
                  ),
                ),
              ),
            ),
          if (total > 2)
            InkWell(
              onTap: onTapOverflow,
              child: Text(
                '+${total - 2} more',
                style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: c.accent),
              ),
            ),
        ],
      ),
    );
  }
}
