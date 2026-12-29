import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../core/plan/event_time_classifier.dart';
import '../../core/util/date_formatters.dart';
import '../../core/util/external_url_guard.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../shared/observatory_ui.dart';
import '../shell/sidebar_widgets.dart';
import 'schedule_unscheduled_shelf.dart';

/// Collapsible left Schedule side panel (`256px`) on Desktop:
/// Mini Month Calendar, Upcoming items (human dates), Unscheduled (N) shelf,
/// and interactive Course filter legend.
class ScheduleSidePanel extends StatelessWidget {
  const ScheduleSidePanel({
    super.key,
    required this.appState,
    required this.isReadOnly,
    required this.selectedCourseId,
    required this.onToggleCourseFilter,
    required this.onClearCourseFilter,
    required this.onSelectDate,
    required this.onSelectAssessment,
    required this.onSetDate,
  });

  final AppState appState;
  final bool isReadOnly;
  final String? selectedCourseId;
  final ValueChanged<String> onToggleCourseFilter;
  final VoidCallback onClearCourseFilter;
  final ValueChanged<DateTime> onSelectDate;
  final ValueChanged<Assessment> onSelectAssessment;
  final ValueChanged<Assessment> onSetDate;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colBg = isDark ? c.commandBar : c.rail.withValues(alpha: 0.72);
    final now = DateTime.now();

    final active = appState.assessments
        .where((a) => a.effectiveLifecycleState != AssessmentLifecycleState.dismissed)
        .toList();

    final upcomingDated = active
        .where((a) => classifyAssessmentTime(a) != EventTimeKind.undated && a.isUpcomingAt(now))
        .toList()
      ..sort((a, b) => (a.dateIso ?? '9999').compareTo(b.dateIso ?? '9999'));

    final undated = active
        .where((a) => classifyAssessmentTime(a) == EventTimeKind.undated)
        .toList()
      ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));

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
              borderRadius: ObservatoryRadius.card,
              border: Border.all(color: c.hairline),
            ),
            child: MiniMonthCalendar(
              assessments: appState.assessments,
              onSelectDate: onSelectDate,
            ),
          ),
          if (undated.isNotEmpty) ...[
            const SizedBox(height: 14),
            ScheduleUnscheduledShelf(
              assessments: undated,
              schedule: appState.schedule,
              isReadOnly: isReadOnly,
              onSelectAssessment: onSelectAssessment,
              onSetDate: onSetDate,
            ),
          ],
          const SizedBox(height: 14),
          Text(
            'Upcoming',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.inkMuted),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: ObservatoryRadius.card,
              border: Border.all(color: c.hairline),
            ),
            child: upcomingDated.isEmpty
                ? Text('No upcoming exams or deadlines.', style: TextStyle(fontSize: 12, color: c.inkMuted))
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var i = 0; i < upcomingDated.take(4).length; i++) ...[
                        if (i > 0) Divider(height: 16, color: c.hairline),
                        _UpcomingExamRow(
                          assessment: upcomingDated[i],
                          course: appState.schedule.findCourse(upcomingDated[i].courseId),
                          now: now,
                          onTap: () => onSelectAssessment(upcomingDated[i]),
                        ),
                      ],
                    ],
                  ),
          ),
          if (appState.courses.isNotEmpty) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: c.surface,
                borderRadius: ObservatoryRadius.card,
                border: Border.all(color: c.hairline),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text('Courses', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.ink)),
                      ),
                      if (selectedCourseId != null)
                        InkWell(
                          onTap: onClearCourseFilter,
                          borderRadius: ObservatoryRadius.chip,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            child: Text('Show all', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: c.accent)),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  for (final crs in appState.courses)
                    _CourseFilterRow(
                      course: crs,
                      selected: selectedCourseId == crs.id,
                      dimmed: selectedCourseId != null && selectedCourseId != crs.id,
                      onTap: () => onToggleCourseFilter(crs.id),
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

class _CourseFilterRow extends StatelessWidget {
  const _CourseFilterRow({
    required this.course,
    required this.selected,
    required this.dimmed,
    required this.onTap,
  });

  final Course course;
  final bool selected, dimmed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final accent = parseHexColor(course.colorHex);
    return Semantics(
      button: true,
      toggled: selected,
      label: 'Filter schedule by ${course.displayName}',
      child: ObservatoryHoverTile(
        selected: selected,
        onTap: onTap,
        borderRadius: ObservatoryRadius.chip,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
        child: Row(
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: dimmed ? accent.withValues(alpha: 0.35) : accent,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                course.displayName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? c.ink : (dimmed ? c.inkMuted.withValues(alpha: 0.55) : c.inkSecondary),
                ),
              ),
            ),
            if (selected) Icon(Icons.check_rounded, size: 14, color: c.accent),
          ],
        ),
      ),
    );
  }
}

class _UpcomingExamRow extends StatelessWidget {
  const _UpcomingExamRow({
    required this.assessment,
    required this.course,
    required this.now,
    required this.onTap,
  });

  final Assessment assessment;
  final Course? course;
  final DateTime now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final accent = parseHexColor(course?.colorHex ?? kDefaultCourseColorHex);
    final meta = formatInlineCardMeta([
      formatHumanDate(assessment.dateIso, now: now, useRelative: true),
      formatAssessmentTimeBadge(assessment),
      formatRoomLabel(assessment.room),
    ]);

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
          if (meta.isNotEmpty) ...[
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
        ],
      ),
    );
  }
}
