import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/models/models.dart';
import '../../core/util/date_formatters.dart';
import '../../core/util/external_url_guard.dart';
import '../../theme/tokens.dart';

/// Subject-first assessment card (`UC-04.1`, `UC-04.6`–`04.8`) with human dates,
/// honest checklist/weight metadata, restrained urgency depth, and swipe actions.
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
  final bool isSelected;
  final bool hasOverride;
  final bool isCompact;
  final bool isReadOnly;
  final int completedTopicsCount;
  final int totalTopicsCount;
  final VoidCallback onTap;
  final VoidCallback onToggleDone;
  final VoidCallback onDismissOrRestore;
  final VoidCallback onTogglePin;
  final VoidCallback onEdit;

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
    final isUrgent48h = !isDone && !isDismissed && days != null && days >= 0 && days <= 2;
    final countdown = formatCountdownLabel(days, compact: true);
    final urgencyCol = isConflict
        ? c.critical
        : (isDone ? c.calm : c.urgencyColor(assessment.urgencyAt(now)));
    final dateText = formatHumanDateTime(assessment.dateIso, assessment.startTime, now: now);

    // Restrained optical Z-depth strictly on urgent (<48h) or conflicted cards
    final borderColor = isSelected
        ? c.accent
        : isConflict
            ? c.critical.withValues(alpha: 0.55)
            : isUrgent48h
                ? c.critical.withValues(alpha: 0.36)
                : c.hairline;
    final cardShadow = (isConflict || isUrgent48h)
        ? [
            BoxShadow(
              color: c.critical.withValues(alpha: isDark ? 0.13 : 0.08),
              blurRadius: 11,
              offset: const Offset(0, 2),
            ),
          ]
        : null;

    final card = Semantics(
      selected: isSelected,
      child: DecoratedBox(
        decoration: BoxDecoration(borderRadius: ObservatoryRadius.card, boxShadow: cardShadow),
        child: Material(
          color: isSelected ? c.surfaceElevated : c.surface,
          borderRadius: ObservatoryRadius.card,
          child: InkWell(
            onTap: onTap,
            borderRadius: ObservatoryRadius.card,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: ObservatoryRadius.card,
                border: Border.all(color: borderColor, width: isSelected ? 1.5 : 1),
              ),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      width: 4,
                      decoration: BoxDecoration(
                        color: isDismissed ? c.hairlineStrong : subjectColor,
                        borderRadius: const BorderRadius.horizontal(left: Radius.circular(11)),
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 11, 8, 11),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                if (assessment.isPinned) ...[
                                  Icon(Icons.push_pin_rounded, size: 14, color: c.solarGold),
                                  const SizedBox(width: 5),
                                ],
                                Expanded(
                                  child: Text(
                                    subjectLabel,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w600,
                                      color: isDismissed ? c.inkMuted : c.ink,
                                      decoration: isDone ? TextDecoration.lineThrough : null,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: urgencyCol.withValues(alpha: 0.13),
                                    borderRadius: ObservatoryRadius.chip,
                                  ),
                                  child: Text(
                                    isDone ? lifecycle.label : countdown,
                                    style: ObservatoryType.mono(
                                      context,
                                      size: 11.5,
                                      weight: FontWeight.w600,
                                      color: urgencyCol,
                                    ),
                                  ),
                                ),
                                if (!isReadOnly)
                                  PopupMenuButton<String>(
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
                            const SizedBox(height: 2),
                            Text(
                              assessment.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 13.5, color: isDismissed ? c.inkMuted : c.ink),
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 10,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(dateText, style: ObservatoryType.mono(context, size: 11.5)),
                                Text(formatRoomLabel(assessment.room), style: ObservatoryType.mono(context, size: 11.5)),
                                Text(assessment.type.label, style: TextStyle(fontSize: 11.5, color: c.inkMuted)),
                                if (totalTopicsCount > 0)
                                  Text(
                                    '$completedTopicsCount/$totalTopicsCount topics',
                                    style: ObservatoryType.mono(
                                      context,
                                      size: 11,
                                      color: completedTopicsCount == totalTopicsCount ? c.calm : c.inkMuted,
                                    ),
                                  ),
                                if (assessment.weightPercent != null && assessment.weightPercent! > 0)
                                  Text(
                                    '${assessment.weightPercent!.toStringAsFixed(0)}%',
                                    style: ObservatoryType.mono(context, size: 11, color: c.inkMuted),
                                  ),
                                if (isConflict)
                                  _Badge('Conflict', c.critical)
                                else if (assessment.effectiveConfidence == ConfidenceTier.inferred)
                                  _Badge('Inferred', c.high)
                                else if (assessment.effectiveConfidence == ConfidenceTier.corroborated)
                                  _Badge('Confirmed', c.calm),
                                if (hasOverride) _Badge('Edited by you', c.accent),
                              ],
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
        ),
      ),
    );

    if (!isCompact || isReadOnly) return card;

    return Dismissible(
      key: ValueKey('swipe_${assessment.id}'),
      background: _SwipeBg(color: c.calm, icon: Icons.check_circle_outline, label: isDone ? 'Active' : 'Done', alignLeft: true),
      secondaryBackground: _SwipeBg(color: c.high, icon: Icons.visibility_off_outlined, label: isDismissed ? 'Restore' : 'Dismiss', alignLeft: false),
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

class _Badge extends StatelessWidget {
  const _Badge(this.label, this.color);
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.12),
      borderRadius: ObservatoryRadius.chip,
    ),
    child: Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: color)),
  );
}

class _SwipeBg extends StatelessWidget {
  const _SwipeBg({required this.color, required this.icon, required this.label, required this.alignLeft});
  final Color color;
  final IconData icon;
  final String label;
  final bool alignLeft;

  @override
  Widget build(BuildContext context) => Container(
    alignment: alignLeft ? Alignment.centerLeft : Alignment.centerRight,
    padding: const EdgeInsets.symmetric(horizontal: 18),
    decoration: BoxDecoration(color: color.withValues(alpha: 0.16), borderRadius: ObservatoryRadius.card),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 6),
        Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: color)),
      ],
    ),
  );
}
