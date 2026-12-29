import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../core/plan/event_time_classifier.dart';
import '../../core/plan/schedule_resolver.dart';
import '../../core/util/date_formatters.dart';
import '../../core/util/external_url_guard.dart';
import '../../theme/tokens.dart';
import '../shared/observatory_ui.dart';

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
    final secondaryInk = isDark ? c.inkSecondary : c.inkMuted;
    final roomText = session.room?.trim().isNotEmpty == true
        ? session.room!.trim()
        : kUnknownDisplay;

    return Semantics(
      button: onTap != null,
      label:
          '${session.courseName}, ${session.startTime} to ${session.endTime}, Room $roomText'
          '${session.provenanceLabel != null ? ', ${session.provenanceLabel}' : ''}',
      child: ObservatoryInteractiveCard(
        onTap: onTap,
        backgroundColor: fill,
        borderColor: border,
        borderRadius: ObservatoryRadius.card,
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
                          formatInlineCardMeta([
                            '${session.startTime}–${session.endTime}',
                            formatRoomLabel(session.room),
                          ]),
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
    final secondaryInk = isDark ? c.inkSecondary : c.inkMuted;
    final timeStr = formatCustomEventTimeBadge(event);
    return Semantics(
      button: onTap != null,
      label: 'Personal event: ${event.title}${timeStr.isNotEmpty ? ', $timeStr' : ''}',
      child: ObservatoryInteractiveCard(
        onTap: onTap,
        backgroundColor: c.surface,
        borderColor: c.eventAccent.withValues(alpha: 0.50),
        borderRadius: ObservatoryRadius.card,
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
    );
  }
}
