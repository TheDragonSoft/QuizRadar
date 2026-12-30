import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../core/plan/event_time_classifier.dart';
import '../../core/util/external_url_guard.dart';
import '../../theme/tokens.dart';
import 'schedule_tile.dart';

/// Crisp pure-surface timed assessment tile rendered directly on the hourly
/// Schedule grid (`UC-03.1`), zero muddy dark tint wash. Honors Honesty Doctrine:
/// displays strictly `startTime` alone when `endTime == null`.
class ScheduleAssessmentTile extends StatelessWidget {
  const ScheduleAssessmentTile({
    super.key,
    required this.assessment,
    required this.courseName,
    required this.onTap,
    this.tileHeight,
  });

  final Assessment assessment;
  final String courseName;
  final VoidCallback onTap;
  final double? tileHeight;

  Widget _buildContent(
    BuildContext context,
    double maxHeight,
    ObservatoryColors c,
    Color secondaryInk,
    String timeLabel,
    String roomText,
  ) {
    final compact = maxHeight < 38;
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
                  decoration: BoxDecoration(color: c.critical, shape: BoxShape.circle),
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    assessment.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: c.ink),
                  ),
                ),
              ],
            ),
            if (!compact)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  '$timeLabel · $courseName',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ObservatoryType.mono(context, size: 10, color: c.solarGold, weight: FontWeight.w700),
                ),
              ),
            if (maxHeight >= 60)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  '${assessment.type.label} · $roomText',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 10, color: secondaryInk),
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
    final secondaryInk = isDark ? c.inkSecondary : c.inkMuted;
    final timeLabel = formatAssessmentTimeBadge(assessment);
    final roomText = formatRoomLabel(assessment.room);
    final border = c.critical.withValues(alpha: isDark ? 0.58 : 0.48);
    final knownInnerHeight = tileHeight == null ? null : (tileHeight! - 13.0).clamp(0.0, double.infinity);

    return Semantics(
      button: true,
      label: '${assessment.type.label}: $courseName, ${assessment.title}, $timeLabel, room $roomText',
      child: ScheduleTileSurface(
        onTap: onTap,
        backgroundColor: c.surface,
        borderColor: border,
        padding: const EdgeInsets.fromLTRB(8, 6, 7, 5),
        child: knownInnerHeight != null
            ? _buildContent(context, knownInnerHeight, c, secondaryInk, timeLabel, roomText)
            : LayoutBuilder(
                builder: (ctx, box) => _buildContent(
                  ctx,
                  box.maxHeight,
                  c,
                  secondaryInk,
                  timeLabel,
                  roomText,
                ),
              ),
      ),
    );
  }
}
