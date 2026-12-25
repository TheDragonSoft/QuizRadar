import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../shared/observatory_ui.dart';
import '../shell/sidebar_widgets.dart';

/// Concept 3 calm left Schedule side panel (`256px`) on wide Desktop:
/// Mini Month Calendar, This Week's Assessments card, and Course legend.
class ScheduleSidePanel extends StatelessWidget {
  const ScheduleSidePanel({
    super.key,
    required this.appState,
    required this.onSelectDate,
    required this.onSelectAssessment,
  });

  final AppState appState;
  final ValueChanged<DateTime> onSelectDate;
  final ValueChanged<Assessment> onSelectAssessment;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colBg = isDark ? c.commandBar : c.rail.withValues(alpha: 0.72);
    final now = DateTime.now();
    final upcoming = appState.assessments
        .where((a) =>
            a.effectiveLifecycleState != AssessmentLifecycleState.dismissed &&
            a.isUpcomingAt(now))
        .toList()
      ..sort((a, b) => (a.dateIso ?? '9999').compareTo(b.dateIso ?? '9999'));

    return Container(
      width: 256,
      decoration: BoxDecoration(
        color: colBg,
        border: Border(right: BorderSide(color: c.hairline)),
      ),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: ObservatoryRadius.sheet,
              border: Border.all(color: c.hairline),
            ),
            child: MiniMonthCalendar(
              assessments: appState.assessments,
              onSelectDate: onSelectDate,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Upcoming exams',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.inkMuted),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: ObservatoryRadius.sheet,
              border: Border.all(color: c.hairline),
            ),
            child: upcoming.isEmpty
                ? Text('No upcoming exams this week.', style: TextStyle(fontSize: 12, color: c.inkMuted))
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var i = 0; i < upcoming.take(4).length; i++) ...[
                        if (i > 0) Divider(height: 16, color: c.hairline),
                        _UpcomingExamRow(
                          assessment: upcoming[i],
                          course: appState.schedule.findCourse(upcoming[i].courseId),
                          onTap: () => onSelectAssessment(upcoming[i]),
                        ),
                      ],
                    ],
                  ),
          ),
          if (appState.courses.isNotEmpty) ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: c.surface,
                borderRadius: ObservatoryRadius.sheet,
                border: Border.all(color: c.hairline),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Courses', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.ink)),
                  const SizedBox(height: 8),
                  for (final crs in appState.courses.take(8))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: parseHexColor(crs.colorHex),
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              crs.displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12, color: c.inkMuted),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _UpcomingExamRow extends StatelessWidget {
  const _UpcomingExamRow({
    required this.assessment,
    required this.course,
    required this.onTap,
  });

  final Assessment assessment;
  final Course? course;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final accent = parseHexColor(course?.colorHex ?? '#2563EB');
    final meta = [
      assessment.dateIso ?? 'Date TBA',
      if (assessment.startTime != null && assessment.startTime!.isNotEmpty) assessment.startTime!,
      if (assessment.room != null && assessment.room!.isNotEmpty) assessment.room!,
    ].join(' · ');

    return ObservatoryHoverTile(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      borderRadius: ObservatoryRadius.chip,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(width: 7, height: 7, decoration: BoxDecoration(color: accent, shape: BoxShape.circle)),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  assessment.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: c.ink),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Padding(
            padding: const EdgeInsets.only(left: 14),
            child: Text(
              meta,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: ObservatoryType.mono(context, size: 10.5, color: c.inkMuted),
            ),
          ),
        ],
      ),
    );
  }
}
