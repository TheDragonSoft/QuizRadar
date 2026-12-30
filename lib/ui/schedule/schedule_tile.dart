import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../core/plan/event_time_classifier.dart';
import '../../core/plan/schedule_resolver.dart';
import '../../core/util/date_formatters.dart';
import '../../core/util/external_url_guard.dart';
import '../../theme/tokens.dart';

/// Lightweight interactive tile container for dense 60+ slot Schedule grids.
/// Avoids per-tile `Material` + `InkWell` + `FocusNode` overhead while keeping
/// exact Observatory surface styling, click cursor, and tap responsiveness.
class ScheduleTileSurface extends StatelessWidget {
  const ScheduleTileSurface({
    super.key,
    required this.backgroundColor,
    required this.borderColor,
    required this.padding,
    required this.child,
    this.onTap,
  });

  final Color backgroundColor;
  final Color borderColor;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final box = DecoratedBox(
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: ObservatoryRadius.card,
        border: Border.all(color: borderColor),
      ),
      child: Padding(padding: padding, child: child),
    );
    if (onTap == null) return box;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: box,
      ),
    );
  }
}

/// Subject-first class tile honoring `WeekParity`, `Cancelled`, `Moved`,
/// and `Extra session` exceptions (`UC-03.1`, `UC-03.6`–`03.8`).
class ScheduleSessionTile extends StatelessWidget {
  const ScheduleSessionTile({
    super.key,
    required this.session,
    required this.onTap,
    this.tileHeight,
  });

  final ResolvedClassSession session;
  final VoidCallback? onTap;
  final double? tileHeight;

  Widget _buildContent(
    BuildContext context,
    double maxHeight,
    ObservatoryColors c,
    Color accent,
    Color secondaryInk,
  ) {
    final compact = maxHeight < 42;
    return ClipRect(
      child: OverflowBox(
        alignment: Alignment.topLeft,
        minHeight: 0,
        maxHeight: double.infinity,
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
            if (maxHeight >= 56 && session.provenanceLabel != null)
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
  }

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
    final knownInnerHeight = tileHeight == null ? null : (tileHeight! - 13.0).clamp(0.0, double.infinity);

    return Semantics(
      button: onTap != null,
      label:
          '${session.courseName}, ${session.startTime} to ${session.endTime}, Room $roomText'
          '${session.provenanceLabel != null ? ', ${session.provenanceLabel}' : ''}',
      child: ScheduleTileSurface(
        onTap: onTap,
        backgroundColor: fill,
        borderColor: border,
        padding: const EdgeInsets.fromLTRB(8, 6, 7, 5),
        child: knownInnerHeight != null
            ? _buildContent(context, knownInnerHeight, c, accent, secondaryInk)
            : LayoutBuilder(
                builder: (ctx, box) =>
                    _buildContent(ctx, box.maxHeight, c, accent, secondaryInk),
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
      child: ScheduleTileSurface(
        onTap: onTap,
        backgroundColor: c.surface,
        borderColor: c.eventAccent.withValues(alpha: 0.50),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        child: ClipRect(
          child: OverflowBox(
            alignment: Alignment.topLeft,
            minHeight: 0,
            maxHeight: double.infinity,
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
