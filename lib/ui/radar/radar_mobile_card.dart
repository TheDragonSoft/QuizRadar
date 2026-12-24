import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/models/models.dart';
import '../../core/util/date_formatters.dart';
import '../../core/util/external_url_guard.dart';
import '../../theme/tokens.dart';

/// Groups sorted assessments into crisp Concept 2 section labels
/// (`TODAY`, `TOMORROW · FRI DEC 25`, `THIS WEEK`, `UPCOMING`, `DATE TBA`, `PAST`).
String mobileRadarGroupLabel(Assessment a, DateTime now) {
  final days = a.daysUntil(now);
  if (days == null) return 'DATE TBA';
  if (days < 0) return 'PAST';
  if (days == 0) return 'TODAY';
  if (days == 1) {
    final dt = DateTime(now.year, now.month, now.day + 1);
    return 'TOMORROW · ${_shortDayDate(dt)}';
  }
  if (days <= 7) return 'THIS WEEK';
  return 'LATER';
}

String _shortDayDate(DateTime d) {
  const days = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];
  const months = ['JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC'];
  return '${days[d.weekday - 1]} ${months[d.month - 1]} ${d.day}';
}

/// Concept 3 tactile 18px mobile assessment card: soft colored subject pill,
/// crisp status badge, bold exam title, bottom mono metadata + topic dot pills.
/// Zero vertical left stripe and zero linear progress bar.
class MobileRadarCard extends StatelessWidget {
  const MobileRadarCard({
    super.key,
    required this.assessment,
    required this.course,
    required this.isReadOnly,
    required this.completedTopicsCount,
    required this.totalTopicsCount,
    required this.onTap,
    required this.onToggleDone,
    required this.onDismissOrRestore,
  });

  final Assessment assessment;
  final Course? course;
  final bool isReadOnly;
  final int completedTopicsCount;
  final int totalTopicsCount;
  final VoidCallback onTap;
  final VoidCallback onToggleDone;
  final VoidCallback onDismissOrRestore;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final now = DateTime.now();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final subjectColor = parseHexColor(course?.colorHex ?? kDefaultCourseColorHex);
    final subjectLabel = course?.displayName ?? assessment.courseName ?? assessment.type.label;
    final lifecycle = assessment.effectiveLifecycleState;
    final isDone = lifecycle == AssessmentLifecycleState.submitted ||
        lifecycle == AssessmentLifecycleState.graded;
    final isDismissed = lifecycle == AssessmentLifecycleState.dismissed;
    final isConflict = lifecycle == AssessmentLifecycleState.conflicted ||
        assessment.effectiveConfidence == ConfidenceTier.conflicted;

    final dateText = formatHumanDateTime(assessment.dateIso, assessment.startTime, now: now);
    final roomText = formatRoomLabel(assessment.room);
    final secondaryInk = isDark ? const Color(0xFFCBD5E1) : c.inkMuted;

    final (statusLabel, statusFg, statusBg, statusBorder) = isConflict
        ? ('Conflict', c.critical, c.critical.withValues(alpha: 0.14), c.critical.withValues(alpha: 0.36))
        : isDone
            ? (lifecycle.label, c.calm, c.calm.withValues(alpha: 0.14), c.calm.withValues(alpha: 0.32))
            : assessment.submissionStatus == SubmissionStatus.notSubmitted
                ? ('Not submitted', c.solarGold, c.solarGold.withValues(alpha: 0.14), Colors.transparent)
                : (assessment.source.label, secondaryInk, c.surfaceElevated, c.hairline);

    final card = Material(
      color: c.surface,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.fromLTRB(15, 13, 15, 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: isConflict ? c.critical.withValues(alpha: 0.45) : c.hairline,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: subjectColor.withValues(alpha: isDark ? 0.15 : 0.10),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              color: isDismissed ? c.inkMuted : subjectColor,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              subjectLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: isDark
                                    ? Color.lerp(subjectColor, Colors.white, 0.32)!
                                    : Color.lerp(subjectColor, Colors.black, 0.12)!,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
                    decoration: BoxDecoration(
                      color: statusBg,
                      borderRadius: BorderRadius.circular(999),
                      border: statusBorder == Colors.transparent ? null : Border.all(color: statusBorder),
                    ),
                    child: Text(
                      statusLabel,
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: statusFg),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 9),
              Text(
                assessment.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 16.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.25,
                  color: isDismissed ? c.inkMuted : c.ink,
                  decoration: isDone ? TextDecoration.lineThrough : null,
                ),
              ),
              const SizedBox(height: 10),
              Divider(height: 1, color: c.hairline),
              const SizedBox(height: 9),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '$dateText · $roomText',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ObservatoryType.mono(context, size: 11.5, color: secondaryInk),
                    ),
                  ),
                  if (totalTopicsCount > 0) ...[
                    const SizedBox(width: 8),
                    _TopicDotsPill(done: completedTopicsCount, total: totalTopicsCount),
                  ] else if (assessment.weightPercent != null && assessment.weightPercent! > 0) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: c.surfaceElevated,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: c.hairline),
                      ),
                      child: Text(
                        '${assessment.weightPercent!.toStringAsFixed(0)}%',
                        style: ObservatoryType.mono(context, size: 11, weight: FontWeight.w700, color: c.ink),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );

    if (isReadOnly) return card;

    return Dismissible(
      key: ValueKey('m_swipe_${assessment.id}'),
      background: _MobileSwipeBg(
        color: c.calm,
        icon: Icons.check_circle_outline_rounded,
        label: isDone ? 'Active' : 'Done',
        alignLeft: true,
      ),
      secondaryBackground: _MobileSwipeBg(
        color: c.high,
        icon: Icons.visibility_off_outlined,
        label: isDismissed ? 'Restore' : 'Dismiss',
        alignLeft: false,
      ),
      confirmDismiss: (dir) async {
        await HapticFeedback.lightImpact();
        if (dir == DismissDirection.startToEnd) {
          onToggleDone();
        } else {
          onDismissOrRestore();
        }
        return false;
      },
      child: card,
    );
  }
}

class _TopicDotsPill extends StatelessWidget {
  const _TopicDotsPill({required this.done, required this.total});
  final int done;
  final int total;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final dotCount = total.clamp(1, 5);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: c.surfaceElevated,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: c.hairline),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < dotCount; i++) ...[
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: i < done ? c.accent : Colors.transparent,
                border: Border.all(color: i < done ? c.accent : c.inkMuted, width: 1.3),
              ),
            ),
            if (i < dotCount - 1) const SizedBox(width: 3),
          ],
          const SizedBox(width: 5),
          Text(
            '$done/$total',
            style: ObservatoryType.mono(context, size: 11, weight: FontWeight.w700, color: c.ink),
          ),
        ],
      ),
    );
  }
}

class _MobileSwipeBg extends StatelessWidget {
  const _MobileSwipeBg({
    required this.color,
    required this.icon,
    required this.label,
    required this.alignLeft,
  });

  final Color color;
  final IconData icon;
  final String label;
  final bool alignLeft;

  @override
  Widget build(BuildContext context) => Container(
    alignment: alignLeft ? Alignment.centerLeft : Alignment.centerRight,
    padding: const EdgeInsets.symmetric(horizontal: 18),
    decoration: BoxDecoration(color: color.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(18)),
    child: Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, size: 18, color: color),
      const SizedBox(width: 6),
      Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: color)),
    ]),
  );
}
