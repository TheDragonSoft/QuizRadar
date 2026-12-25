import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../core/util/date_formatters.dart';
import '../../core/util/external_url_guard.dart';
import '../../theme/tokens.dart';
import '../shared/busy_label.dart';
import 'radar_empty_and_alerts.dart';

/// Understated Concept 1 Next-Up Focal Card nested inside MobileStarryTopBar.
class MobileRadarNextUpCard extends StatelessWidget {
  const MobileRadarNextUpCard({
    super.key,
    required this.nextUp,
    required this.course,
    required this.conflictCount,
    required this.doneTopics,
    required this.totalTopics,
    required this.onInspect,
    this.onTapConflict,
    this.isSyncing = false,
    this.currentSyncSource,
  });

  final Assessment? nextUp;
  final Course? course;
  final int conflictCount;
  final int doneTopics;
  final int totalTopics;
  final ValueChanged<Assessment> onInspect;
  final VoidCallback? onTapConflict;
  final bool isSyncing;
  final String? currentSyncSource;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final item = nextUp;
    final cardBg = isDark ? const Color(0xF20D121D) : Colors.white.withValues(alpha: 0.96);
    final borderCol = c.accent.withValues(alpha: isDark ? 0.28 : 0.20);

    if (item == null) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 14),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: borderCol),
        ),
        child: isSyncing
            ? Semantics(
                liveRegion: true,
                child: Row(
                  children: [
                    ObservatorySpinner(size: 15, color: c.accent),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        RadarEmptyState.syncingTitleFor(currentSyncSource),
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.ink),
                      ),
                    ),
                  ],
                ),
              )
            : Text(
                'Clear sky — no upcoming exams or deadlines.',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.ink),
              ),
      );
    }

    final now = DateTime.now();
    final days = item.daysUntil(now);
    final badgeText = formatCountdownLabel(days);
    final subject = course?.displayName ?? item.courseName ?? item.type.label;
    final whenText = formatHumanDateTime(item.dateIso, item.startTime, now: now, useRelative: true);
    final roomText = formatRoomLabel(item.room);
    final isConflict = item.effectiveLifecycleState == AssessmentLifecycleState.conflicted ||
        item.effectiveConfidence == ConfidenceTier.conflicted;

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.50 : 0.10),
            blurRadius: 20,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Material(
        color: cardBg,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => onInspect(item),
          borderRadius: BorderRadius.circular(20),
          child: Container(
            padding: const EdgeInsets.fromLTRB(15, 13, 15, 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: borderCol),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
                      decoration: BoxDecoration(
                        color: ObservatorySkyTokens.goldPillFill,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        badgeText,
                        style: ObservatoryType.mono(
                          context,
                          size: 11.5,
                          weight: FontWeight.w800,
                          color: ObservatorySkyTokens.goldPillInk,
                        ),
                      ),
                    ),
                    const Spacer(),
                    if (isConflict || conflictCount > 0)
                      InkWell(
                        onTap: onTapConflict,
                        borderRadius: BorderRadius.circular(999),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                          decoration: BoxDecoration(
                            color: c.critical.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: c.critical.withValues(alpha: 0.36)),
                          ),
                          child: Text(
                            conflictCount > 1 ? '$conflictCount Conflicts' : 'Conflict · Review',
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: c.critical),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 9),
                Text(
                  subject,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, letterSpacing: -0.3, color: c.ink),
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: c.accent),
                      ),
                    ),
                    if (totalTopics > 0)
                      Text('$doneTopics/$totalTopics topics', style: ObservatoryType.mono(context, size: 11, color: c.inkMuted)),
                  ],
                ),
                const SizedBox(height: 9),
                Divider(height: 1, color: c.hairline),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '$whenText · $roomText',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ObservatoryType.mono(context, size: 11.5, color: c.inkMuted),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                      decoration: BoxDecoration(
                        color: c.surfaceElevated,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: c.hairline),
                      ),
                      child: Text(
                        item.source.label,
                        style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: c.inkMuted),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
