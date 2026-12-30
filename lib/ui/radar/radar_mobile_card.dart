import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../core/plan/event_time_classifier.dart';
import '../../core/util/date_formatters.dart';
import '../../core/util/external_url_guard.dart';
import '../../theme/tokens.dart';
import '../shared/observatory_ui.dart';
import 'radar_grouping_helper.dart';

/// Groups sorted assessments into calm sentence-case section labels.
String mobileRadarGroupLabel(Assessment a, DateTime now) => radarDateGroupLabel(a, now);

/// Decluttered Celestial Observatory mobile assessment card (`< 600px`).
///
/// - Top row: `7px` orbital course dot (`ExcludeSemantics`) + plain `12.5px w600`
///   full Subject Name first + right-aligned mono countdown (`2d`) or semantic
///   status pill ONLY for `Conflict` / `Not submitted` / `Done`.
/// - Middle: Bold assessment title (`15.5px w700`).
/// - Bottom: Single `JetBrainsMono` metadata line + compact inline `0/3` or `20%`
///   text + inferred `provenanceNote` indicator when present.
/// - Zero horizontal `Dismissible` (preserves Android predictive edge-back):
///   uses a serene `20px` circular quick-complete toggle centered inside a
///   `48×48dp` hit target + long-press for Dismiss/Restore.
class MobileRadarCard extends StatelessWidget {
  const MobileRadarCard({
    super.key, required this.assessment, required this.course, required this.isReadOnly,
    required this.completedTopicsCount, required this.totalTopicsCount,
    required this.onTap, required this.onToggleDone, required this.onDismissOrRestore,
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
    final isNotSubmitted = assessment.submissionStatus == SubmissionStatus.notSubmitted;

    final timeKind = classifyAssessmentTime(assessment);
    final timeBadge = formatAssessmentTimeBadge(assessment);
    final metaLine = timeKind == EventTimeKind.undated
        ? formatInlineCardMeta(['Date TBA', formatRoomLabel(assessment.room)])
        : formatInlineCardMeta([
            formatHumanDate(assessment.dateIso, now: now),
            timeBadge,
            formatRoomLabel(assessment.room),
          ]);
    final secondaryInk = isDark ? c.inkSecondary : c.inkMuted;
    final days = assessment.daysUntil(now);
    final countdownText = days == null ? 'TBA' : formatCountdownLabel(days, compact: true);
    final isInferred = (assessment.provenanceNote != null && assessment.provenanceNote!.trim().isNotEmpty) ||
        (!isConflict && assessment.effectiveConfidence == ConfidenceTier.inferred);

    final Widget trailingStatus = isConflict
        ? _SemanticStatusPill(label: 'Conflict', fg: c.critical, bg: c.critical.withValues(alpha: 0.14), border: c.critical.withValues(alpha: 0.36))
        : isDone
            ? _SemanticStatusPill(label: lifecycle == AssessmentLifecycleState.graded ? 'Graded' : 'Done', fg: c.calm, bg: c.calm.withValues(alpha: 0.14), border: c.calm.withValues(alpha: 0.32))
            : isNotSubmitted
                ? _SemanticStatusPill(label: 'Not submitted', fg: isDark ? c.solarGold : c.high, bg: c.solarGold.withValues(alpha: 0.14), border: (isDark ? c.solarGold : c.high).withValues(alpha: 0.28))
                : Text(countdownText, style: ObservatoryType.mono(context, size: 11.5, weight: FontWeight.w700, color: secondaryInk));

    final inlineRightStat = totalTopicsCount > 0
        ? '$completedTopicsCount/$totalTopicsCount'
        : (assessment.weightPercent != null && assessment.weightPercent! > 0
            ? '${assessment.weightPercent!.toStringAsFixed(0)}%'
            : null);

    final content = Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (!isReadOnly)
          _QuickCompleteToggle(
            title: assessment.title,
            isDone: isDone,
            onToggle: onToggleDone,
          ),
        Expanded(
          child: Padding(
            padding: EdgeInsets.fromLTRB(isReadOnly ? 14 : 2, 12, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    ExcludeSemantics(
                      child: Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: isDismissed ? c.inkMuted : subjectColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        subjectLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: isDismissed ? c.inkMuted : secondaryInk,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    trailingStatus,
                  ],
                ),
                const SizedBox(height: 5),
                Text(
                  assessment.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                    color: isDismissed ? c.inkMuted : c.ink,
                    decoration: isDone ? TextDecoration.lineThrough : null,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        metaLine,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ObservatoryType.mono(context, size: 11.5, color: secondaryInk),
                      ),
                    ),
                    if (isInferred) ...[
                      const SizedBox(width: 8),
                      Text(
                        'Inferred',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: secondaryInk),
                      ),
                    ],
                    if (inlineRightStat != null) ...[
                      const SizedBox(width: 8),
                      Text(
                        inlineRightStat,
                        style: ObservatoryType.mono(
                          context,
                          size: 11.5,
                          weight: FontWeight.w700,
                          color: secondaryInk,
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );

    final card = ObservatoryInteractiveCard(
      onTap: onTap,
      borderRadius: ObservatoryRadius.sheet,
      borderColor: isConflict ? c.critical.withValues(alpha: 0.48) : c.hairline,
      haptic: true,
      child: content,
    );

    if (isReadOnly) return card;

    return Semantics(
      onLongPressHint: isDismissed ? 'Restore assessment' : 'Dismiss assessment',
      child: GestureDetector(
        onLongPress: () {
          ObservatoryHaptics.destructive();
          onDismissOrRestore();
        },
        child: card,
      ),
    );
  }
}

class _QuickCompleteToggle extends StatelessWidget {
  const _QuickCompleteToggle({
    required this.title,
    required this.isDone,
    required this.onToggle,
  });

  final String title;
  final bool isDone;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final duration = ObservatoryMotion.resolve(context, ObservatoryMotion.micro);
    return Semantics(
      button: true,
      checked: isDone,
      label: isDone ? 'Mark $title active' : 'Mark $title done',
      child: InkResponse(
        onTap: () {
          ObservatoryHaptics.success();
          onToggle();
        },
        radius: 24,
        child: SizedBox(
          width: ObservatoryTouch.mobileMin,
          height: ObservatoryTouch.mobileMin,
          child: Center(
            child: AnimatedContainer(
              duration: duration,
              curve: ObservatoryMotion.enterCurve,
              width: 20,
              height: 20,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isDone ? c.calm : Colors.transparent,
                border: Border.all(
                  color: isDone ? c.calm : c.hairlineStrong,
                  width: 1.6,
                ),
              ),
              child: isDone
                  ? const Icon(Icons.check_rounded, size: 13, color: Colors.white)
                  : null,
            ),
          ),
        ),
      ),
    );
  }
}

class _SemanticStatusPill extends StatelessWidget {
  const _SemanticStatusPill({
    required this.label,
    required this.fg,
    required this.bg,
    required this.border,
  });

  final String label;
  final Color fg;
  final Color bg;
  final Color border;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: ObservatoryRadius.pill,
      border: Border.all(color: border),
    ),
    child: Text(
      label,
      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: fg),
    ),
  );
}
