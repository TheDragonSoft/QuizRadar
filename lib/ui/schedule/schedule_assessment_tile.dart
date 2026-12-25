import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../core/util/external_url_guard.dart';
import '../../theme/tokens.dart';

/// Crisp pure-surface timed assessment tile rendered directly on the hourly
/// Schedule grid (`UC-03.1`), zero muddy dark tint wash. Honors Honesty Doctrine:
/// displays strictly `startTime` alone when `endTime == null`.
class ScheduleAssessmentTile extends StatelessWidget {
  const ScheduleAssessmentTile({
    super.key,
    required this.assessment,
    required this.courseName,
    required this.onTap,
  });

  final Assessment assessment;
  final String courseName;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final secondaryInk = isDark ? const Color(0xFFCBD5E1) : c.inkMuted;
    final start = assessment.startTime?.trim() ?? kUnknownDisplay;
    final end = assessment.endTime?.trim();
    final timeLabel = (end != null && end.isNotEmpty) ? '$start–$end' : start;
    final roomText = formatRoomLabel(assessment.room);
    final border = c.critical.withValues(alpha: isDark ? 0.58 : 0.48);

    return Semantics(
      button: true,
      label: '${assessment.type.label}: $courseName, ${assessment.title}, $timeLabel, room $roomText',
      child: Material(
        color: c.surface,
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
                final compact = box.maxHeight < 38;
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
                        if (box.maxHeight >= 60)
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
              },
            ),
          ),
        ),
      ),
    );
  }
}
