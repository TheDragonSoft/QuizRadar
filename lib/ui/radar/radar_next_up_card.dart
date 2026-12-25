import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../core/util/date_formatters.dart';
import '../../core/util/external_url_guard.dart';
import '../../theme/tokens.dart';
import '../shared/observatory_ui.dart';

/// Actionable "Next Up" spotlight nested inside `RadarBriefingHeader`.
/// Uses filled Solar Gold (`#FACC15`) with dark `#141923` ink (>11:1 contrast)
/// and dark-glass backing so stars stay luminous without harming readability.
class RadarNextUpCard extends StatelessWidget {
  const RadarNextUpCard({
    super.key,
    required this.nextUp,
    required this.course,
    required this.urgent48hCount,
    required this.onInspect,
  });

  final Assessment? nextUp;
  final Course? course;
  final int urgent48hCount;
  final ValueChanged<Assessment> onInspect;

  @override
  Widget build(BuildContext context) {
    final item = nextUp;
    if (item == null) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: ObservatorySkyTokens.glassPillDark,
          borderRadius: ObservatoryRadius.card,
          border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
        ),
        child: const Text(
          'Clear sky — no upcoming exams or deadlines.',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: Colors.white),
        ),
      );
    }

    final now = DateTime.now();
    final days = item.daysUntil(now);
    final badgeText = formatCountdownLabel(days);
    final subject = course?.displayName ?? item.courseName ?? item.type.label;
    final whenText = formatHumanDateTime(item.dateIso, item.startTime, now: now, useRelative: true);
    final roomText = formatRoomLabel(item.room);
    final isUrgent = days != null && days >= 0 && days <= 2;

    return Semantics(
      button: true,
      label: 'Next up: $subject, ${item.title}, $badgeText, $whenText, room $roomText',
      child: ObservatoryPressScale(
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: Material(
            color: ObservatorySkyTokens.glassFillDark,
            borderRadius: ObservatoryRadius.card,
            child: InkWell(
              onTap: () { observatoryHaptic(); onInspect(item); },
              borderRadius: ObservatoryRadius.card,
          child: Container(
            width: double.infinity,
            constraints: const BoxConstraints(minHeight: 56),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            decoration: BoxDecoration(
              borderRadius: ObservatoryRadius.card,
              border: Border.all(
                color: isUrgent
                    ? ObservatorySkyTokens.goldUrgentBorder
                    : Colors.white.withValues(alpha: 0.18),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                            decoration: const BoxDecoration(
                              color: ObservatorySkyTokens.goldPillFill,
                              borderRadius: ObservatoryRadius.chip,
                            ),
                            child: Text(
                              badgeText,
                              style: ObservatoryType.mono(
                                context,
                                size: 11.5,
                                weight: FontWeight.w700,
                                color: ObservatorySkyTokens.goldPillInk,
                              ),
                            ),
                          ),
                          Text(
                            subject,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                          if (urgent48hCount > 1)
                            Text(
                              '+${urgent48hCount - 1} more in 48h',
                              style: ObservatoryType.mono(
                                context,
                                size: 11,
                                color: ObservatorySkyTokens.goldSoftText,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '$whenText · $roomText',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ObservatoryType.mono(
                          context,
                          size: 11.5,
                          color: Colors.white.withValues(alpha: 0.84),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: Colors.white.withValues(alpha: 0.80),
                ),
              ],
            ),
          ),
        ),
      ),
        ),
      ),
    );
  }
}
