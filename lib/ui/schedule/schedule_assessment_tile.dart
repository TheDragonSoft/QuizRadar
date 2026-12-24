import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../core/util/external_url_guard.dart';
import '../../theme/tokens.dart';

/// Crimson-accented timed assessment tile rendered directly on the hourly
/// Schedule grid (`UC-03.1`). Honors Honesty Doctrine: displays strictly
/// `startTime` alone when `endTime == null` (never fabricates an end time).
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
    final start = assessment.startTime?.trim() ?? kUnknownDisplay;
    final end = assessment.endTime?.trim();
    final timeLabel = (end != null && end.isNotEmpty) ? '$start–$end' : start;
    final roomText = formatRoomLabel(assessment.room);
    final fill = c.critical.withValues(alpha: isDark ? 0.22 : 0.12);
    final border = c.critical.withValues(alpha: isDark ? 0.62 : 0.50);

    return Semantics(
      button: true,
      label: '${assessment.type.label}: $courseName, ${assessment.title}, $timeLabel, room $roomText',
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: ObservatoryRadius.chip,
          boxShadow: isDark
              ? [BoxShadow(color: c.critical.withValues(alpha: 0.16), blurRadius: 10)]
              : null,
        ),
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
                  Container(width: 3, color: c.critical),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(6, 4, 5, 4),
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
                                      Icon(Icons.track_changes_rounded, size: 11, color: c.critical),
                                      const SizedBox(width: 4),
                                      Expanded(
                                        child: Text(
                                          assessment.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w700,
                                            color: c.ink,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (!compact)
                                    Text(
                                      '$timeLabel · $courseName',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: ObservatoryType.mono(
                                        context,
                                        size: 10,
                                        color: c.critical,
                                        weight: FontWeight.w600,
                                      ),
                                    ),
                                  if (box.maxHeight >= 64)
                                    Text(
                                      '${assessment.type.label} · $roomText',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontSize: 10, color: c.inkMuted),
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
      ),
    );
  }
}
