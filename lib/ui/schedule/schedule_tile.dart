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
    final fill = session.isCancelled
        ? c.surfaceElevated
        : c.subjectTileFill(accent, isDark: isDark);
    final border = session.isCancelled
        ? c.hairline
        : accent.withValues(alpha: 0.45);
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
        borderRadius: ObservatoryRadius.chip,
        clipBehavior: Clip.hardEdge,
        child: InkWell(
          onTap: onTap,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: ObservatoryRadius.chip,
              border: Border.all(color: border),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  width: 3,
                  color: session.isCancelled ? c.hairlineStrong : accent,
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(6, 4, 5, 4),
                    child: LayoutBuilder(
                      builder: (ctx, box) {
                        final compact = box.maxHeight < 46;
                        return ClipRect(
                          child: SingleChildScrollView(
                            physics: const NeverScrollableScrollPhysics(),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  session.courseName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: session.isCancelled ? c.inkMuted : c.ink,
                                    decoration: session.isCancelled
                                        ? TextDecoration.lineThrough
                                        : null,
                                  ),
                                ),
                                if (!compact)
                                  Text(
                                    '${session.startTime}–${session.endTime} · $roomText',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: ObservatoryType.mono(
                                      context,
                                      size: 10,
                                      color: c.inkMuted,
                                    ),
                                  ),
                                if (box.maxHeight >= 60 &&
                                    session.provenanceLabel != null)
                                  Text(
                                    session.provenanceLabel!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
                                      color: session.isCancelled
                                          ? c.critical
                                          : c.high,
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
              ],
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
    final timeStr = event.startTime != null
        ? '${event.startTime}${event.endTime != null ? '–${event.endTime}' : ''}'
        : '';
    return Semantics(
      button: onTap != null,
      label: 'Personal event: ${event.title}${timeStr.isNotEmpty ? ', $timeStr' : ''}',
      child: Material(
        color: c.eventAccent.withValues(alpha: isDark ? 0.18 : 0.10),
        borderRadius: ObservatoryRadius.chip,
        clipBehavior: Clip.hardEdge,
        child: InkWell(
          onTap: onTap,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: ObservatoryRadius.chip,
              border: Border.all(color: c.eventAccent.withValues(alpha: 0.48)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(width: 3, color: c.eventAccent),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.event_rounded, size: 11, color: c.eventAccent),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                event.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: c.ink),
                              ),
                            ),
                          ],
                        ),
                        if (timeStr.isNotEmpty)
                          Text(
                            timeStr,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: ObservatoryType.mono(context, size: 10, color: c.inkMuted),
                          ),
                      ],
                    ),
                  ),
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
