import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/models/models.dart';
import '../../core/util/date_formatters.dart';
import '../../core/util/external_url_guard.dart';
import '../../theme/tokens.dart';

/// Subject-first tactile 18px assessment card (`UC-04.1`, `UC-04.6`–`04.8`):
/// soft colored subject pill, bold exam title, bottom mono metadata + topic dots.
/// Matches the mobile Radar visual language with desktop hover/selection & menu.
class RadarAssessmentCard extends StatelessWidget {
  const RadarAssessmentCard({
    super.key,
    required this.assessment,
    required this.course,
    required this.isSelected,
    required this.hasOverride,
    required this.isCompact,
    required this.isReadOnly,
    required this.onTap,
    required this.onToggleDone,
    required this.onDismissOrRestore,
    required this.onTogglePin,
    required this.onEdit,
    this.completedTopicsCount = 0,
    this.totalTopicsCount = 0,
  });

  final Assessment assessment;
  final Course? course;
  final bool isSelected, hasOverride, isCompact, isReadOnly;
  final int completedTopicsCount, totalTopicsCount;
  final VoidCallback onTap, onToggleDone, onDismissOrRestore, onTogglePin, onEdit;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final now = DateTime.now();
    final subjectColor = parseHexColor(course?.colorHex ?? kDefaultCourseColorHex);
    final subjectLabel = course?.displayName ?? assessment.courseName ?? assessment.type.label;
    final lifecycle = assessment.effectiveLifecycleState;
    final isDone = lifecycle == AssessmentLifecycleState.submitted ||
        lifecycle == AssessmentLifecycleState.graded;
    final isDismissed = lifecycle == AssessmentLifecycleState.dismissed;
    final isConflict = lifecycle == AssessmentLifecycleState.conflicted ||
        assessment.effectiveConfidence == ConfidenceTier.conflicted;

    final days = assessment.daysUntil(now);
    final countdown = formatCountdownLabel(days, compact: true);
    final dateText = formatHumanDateTime(assessment.dateIso, assessment.startTime, now: now);
    final roomText = formatRoomLabel(assessment.room);
    final secondaryInk = isDark ? const Color(0xFFCBD5E1) : c.inkMuted;

    final borderColor = isSelected
        ? c.accent
        : isConflict
            ? c.critical.withValues(alpha: 0.50)
            : c.hairline;

    final (statusLabel, statusFg, statusBg, statusBorder) = isConflict
        ? ('Conflict', c.critical, c.critical.withValues(alpha: 0.14), c.critical.withValues(alpha: 0.36))
        : isDone
            ? (lifecycle.label, c.calm, c.calm.withValues(alpha: 0.14), c.calm.withValues(alpha: 0.32))
            : assessment.submissionStatus == SubmissionStatus.notSubmitted
                ? ('Not submitted', c.solarGold, c.solarGold.withValues(alpha: 0.14), Colors.transparent)
                : (assessment.source.label, secondaryInk, c.surfaceElevated, c.hairline);

    return Semantics(
      selected: isSelected,
      child: Material(
        color: isSelected ? c.surfaceElevated : c.surface,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          child: Container(
            padding: const EdgeInsets.fromLTRB(15, 13, 10, 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: borderColor, width: isSelected ? 1.5 : 1),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (assessment.isPinned) ...[
                      Icon(Icons.push_pin_rounded, size: 14, color: c.solarGold),
                      const SizedBox(width: 6),
                    ],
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
                    const Spacer(),
                    if (!isDone && !isDismissed && countdown.isNotEmpty) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: c.surfaceElevated,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: c.hairline),
                        ),
                        child: Text(
                          countdown,
                          style: ObservatoryType.mono(context, size: 11, weight: FontWeight.w700, color: secondaryInk),
                        ),
                      ),
                      const SizedBox(width: 6),
                    ],
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
                      decoration: BoxDecoration(
                        color: statusBg,
                        borderRadius: BorderRadius.circular(999),
                        border: statusBorder == Colors.transparent ? null : Border.all(color: statusBorder),
                      ),
                      child: Text(statusLabel, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: statusFg)),
                    ),
                    if (!isReadOnly)
                      PopupMenuButton<String>(
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                        tooltip: 'Actions for ${assessment.title}',
                        icon: Icon(Icons.more_vert_rounded, size: 18, color: c.inkMuted),
                        onSelected: (act) {
                          HapticFeedback.selectionClick();
                          switch (act) {
                            case 'done': onToggleDone();
                            case 'edit': onEdit();
                            case 'pin': onTogglePin();
                            case 'dismiss': onDismissOrRestore();
                          }
                        },
                        itemBuilder: (_) => [
                          PopupMenuItem(value: 'done', child: Text(isDone ? 'Mark active' : 'Mark done')),
                          const PopupMenuItem(value: 'edit', child: Text('Edit')),
                          PopupMenuItem(value: 'pin', child: Text(assessment.isPinned ? 'Unpin' : 'Pin')),
                          PopupMenuItem(value: 'dismiss', child: Text(isDismissed ? 'Restore' : 'Dismiss')),
                        ],
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Text(
                    assessment.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.2,
                      color: isDismissed ? c.inkMuted : c.ink,
                      decoration: isDone ? TextDecoration.lineThrough : null,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Divider(height: 1, color: c.hairline),
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.only(right: 5),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '$dateText · $roomText',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ObservatoryType.mono(context, size: 11.5, color: secondaryInk),
                        ),
                      ),
                      if (hasOverride) ...[
                        const SizedBox(width: 6),
                        _ChipTag('Edited by you', c.accent),
                      ] else if (!isConflict && assessment.effectiveConfidence == ConfidenceTier.inferred) ...[
                        const SizedBox(width: 6),
                        _ChipTag('Inferred', c.high),
                      ] else if (!isConflict && assessment.effectiveConfidence == ConfidenceTier.corroborated) ...[
                        const SizedBox(width: 6),
                        _ChipTag('Confirmed', c.calm),
                      ],
                      if (totalTopicsCount > 0) ...[
                        const SizedBox(width: 8),
                        _DesktopTopicDots(done: completedTopicsCount, total: totalTopicsCount),
                      ] else if (assessment.weightPercent != null && assessment.weightPercent! > 0) ...[
                        const SizedBox(width: 8),
                        _ChipTag('${assessment.weightPercent!.toStringAsFixed(0)}%', secondaryInk),
                      ],
                    ],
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

class _ChipTag extends StatelessWidget {
  const _ChipTag(this.label, this.color);
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.13),
      borderRadius: BorderRadius.circular(999),
    ),
    child: Text(label, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: color)),
  );
}

class _DesktopTopicDots extends StatelessWidget {
  const _DesktopTopicDots({required this.done, required this.total});
  final int done, total;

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
          Text('$done/$total', style: ObservatoryType.mono(context, size: 11, weight: FontWeight.w700, color: c.ink)),
        ],
      ),
    );
  }
}
