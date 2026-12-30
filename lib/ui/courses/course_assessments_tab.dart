import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../core/plan/event_time_classifier.dart';
import '../../core/util/date_formatters.dart';
import '../../core/util/external_url_guard.dart';
import '../../theme/tokens.dart';
import '../radar/assessment_form_sheet.dart';
import '../shared/observatory_ui.dart';

/// Grouped Course Assessments tab (`Upcoming`, `Date TBA`, `Completed`)
/// with human-readable dates, honest temporal badges, and inline `Set date`.
class CourseAssessmentsTab extends StatelessWidget {
  const CourseAssessmentsTab({
    super.key,
    required this.course,
    required this.assessments,
    required this.isReadOnly,
    required this.onSelectAssessment,
  });

  final Course course;
  final List<Assessment> assessments;
  final bool isReadOnly;
  final ValueChanged<Assessment> onSelectAssessment;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final now = DateTime.now();

    final upcoming = <Assessment>[];
    final undated = <Assessment>[];
    final completed = <Assessment>[];

    for (final a in assessments) {
      final st = a.effectiveLifecycleState;
      final isDone = st == AssessmentLifecycleState.submitted ||
          st == AssessmentLifecycleState.graded;
      final kind = classifyAssessmentTime(a);
      if (isDone) {
        completed.add(a);
      } else if (kind == EventTimeKind.undated) {
        undated.add(a);
      } else if (a.isUpcomingAt(now)) {
        upcoming.add(a);
      } else {
        completed.add(a);
      }
    }

    upcoming.sort((a, b) => (a.dateIso ?? '9999').compareTo(b.dateIso ?? '9999'));
    undated.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    completed.sort((a, b) => (b.dateIso ?? '').compareTo(a.dateIso ?? ''));

    final bottomPad = 28.0 + MediaQuery.paddingOf(context).bottom;

    return ListView(
      padding: EdgeInsets.fromLTRB(18, 14, 18, bottomPad),
      children: [
        if (!isReadOnly) ...[
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                minimumSize: Size(0, MediaQuery.sizeOf(context).width < 600 ? ObservatoryTouch.mobileMin : 42),
              ),
              onPressed: () => showAssessmentFormSheet(context, preselectedCourseId: course.id),
              icon: const Icon(Icons.add_rounded, size: 17),
              label: const Text('Add assessment'),
            ),
          ),
          const SizedBox(height: 14),
        ],
        if (assessments.isEmpty)
          Text('No assessments for this course yet.', style: TextStyle(fontSize: 13, color: c.inkMuted))
        else ...[
          if (upcoming.isNotEmpty) ...[
            _GroupHeader('Upcoming', upcoming.length),
            const SizedBox(height: 8),
            for (final a in upcoming)
              _CourseAssessmentRow(
                assessment: a, now: now, isReadOnly: isReadOnly,
                onTap: () => onSelectAssessment(a),
              ),
          ],
          if (undated.isNotEmpty) ...[
            if (upcoming.isNotEmpty) const SizedBox(height: 14),
            _GroupHeader('Date TBA', undated.length),
            const SizedBox(height: 8),
            for (final a in undated)
              _CourseAssessmentRow(
                assessment: a, now: now, isReadOnly: isReadOnly, showSetDate: true,
                onTap: () => onSelectAssessment(a),
                onSetDate: () => showAssessmentFormSheet(context, existing: a),
              ),
          ],
          if (completed.isNotEmpty) ...[
            if (upcoming.isNotEmpty || undated.isNotEmpty) const SizedBox(height: 14),
            _GroupHeader('Completed', completed.length),
            const SizedBox(height: 8),
            for (final a in completed)
              _CourseAssessmentRow(
                assessment: a, now: now, isReadOnly: isReadOnly,
                onTap: () => onSelectAssessment(a),
              ),
          ],
        ],
      ],
    );
  }
}

class _GroupHeader extends StatelessWidget {
  const _GroupHeader(this.title, this.count);
  final String title;
  final int count;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return Row(
      children: [
        Text(title, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: c.inkMuted)),
        const SizedBox(width: 8),
        Expanded(child: Divider(height: 1, color: c.hairline)),
        const SizedBox(width: 8),
        Text('$count', style: ObservatoryType.mono(context, size: 11, color: c.inkMuted)),
      ],
    );
  }
}

class _CourseAssessmentRow extends StatelessWidget {
  const _CourseAssessmentRow({
    required this.assessment,
    required this.now,
    required this.isReadOnly,
    required this.onTap,
    this.showSetDate = false,
    this.onSetDate,
  });

  final Assessment assessment;
  final DateTime now;
  final bool isReadOnly, showSetDate;
  final VoidCallback onTap;
  final VoidCallback? onSetDate;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final kind = classifyAssessmentTime(assessment);
    final st = assessment.effectiveLifecycleState;
    final isDone = st == AssessmentLifecycleState.submitted ||
        st == AssessmentLifecycleState.graded;
    final meta = kind == EventTimeKind.undated
        ? formatInlineCardMeta([assessment.type.label, 'Date TBA', formatRoomLabel(assessment.room)])
        : formatInlineCardMeta([
            assessment.type.label,
            formatHumanDate(assessment.dateIso, now: now, useRelative: true),
            formatAssessmentTimeBadge(assessment),
            formatRoomLabel(assessment.room),
          ]);

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: ObservatoryInteractiveCard(
        borderRadius: ObservatoryRadius.card,
        haptic: true,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        onTap: onTap,
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    assessment.title,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: isDone ? c.inkMuted : c.ink,
                      decoration: isDone ? TextDecoration.lineThrough : null,
                    ),
                  ),
                  if (meta.isNotEmpty) ...[
                    const SizedBox(height: 2.5),
                    Text(meta, style: ObservatoryType.mono(context, size: 11.5, color: c.inkMuted)),
                  ],
                ],
              ),
            ),
            if (showSetDate && !isReadOnly && onSetDate != null) ...[
              const SizedBox(width: 8),
              TextButton(
                style: TextButton.styleFrom(
                  minimumSize: Size(0, MediaQuery.sizeOf(context).width < 600 ? ObservatoryTouch.mobileMin : 36),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  tapTargetSize: MediaQuery.sizeOf(context).width < 600
                      ? MaterialTapTargetSize.padded
                      : MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: onSetDate,
                child: const Text('Set date', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
              ),
            ] else ...[
              const SizedBox(width: 8),
              Icon(Icons.chevron_right_rounded, size: 18, color: c.inkMuted),
            ],
          ],
        ),
      ),
    );
  }
}
