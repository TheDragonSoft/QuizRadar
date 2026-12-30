import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../shared/observatory_ui.dart';
import 'course_attendance_bar.dart';

/// Mobile Course card (`< 600px`) with orbital subject-color identity,
/// Subject Name First hierarchy, honest inline status lines (no empty `—`
/// KPI boxes), and a slim visual attendance progress bar when data exists.
class MobileCourseCard extends StatelessWidget {
  const MobileCourseCard({
    super.key,
    required this.course,
    required this.appState,
    required this.now,
    required this.isReadOnly,
    required this.canMerge,
    required this.onTap,
    required this.onEdit,
    required this.onMerge,
    required this.onDelete,
  });

  final Course course;
  final AppState appState;
  final DateTime now;
  final bool isReadOnly;
  final bool canMerge;
  final VoidCallback onTap;
  final VoidCallback onEdit;
  final VoidCallback onMerge;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final accent = parseHexColor(course.colorHex);

    final attItems = appState.grades
        .where((g) => g.courseId == course.id && g.isAttendance && g.computedPercent != null)
        .toList();
    final attPct = attItems.isEmpty ? null : attItems.first.computedPercent;
    final belowAtt = attPct != null && attPct < course.attendanceTargetPercent;

    final graded = appState.grades
        .where((g) => g.courseId == course.id && !g.isAttendance && g.computedPercent != null)
        .toList();
    final avgPct = graded.isEmpty
        ? null
        : graded.fold<double>(0, (s, g) => s + g.computedPercent!) / graded.length;

    final upcomingCount = appState.assessments
        .where((a) =>
            a.courseId == course.id &&
            a.effectiveLifecycleState != AssessmentLifecycleState.dismissed &&
            a.isUpcomingAt(now))
        .length;

    final metaParts = <String>[
      if (!course.id.startsWith('course_')) course.id,
      if (course.studentSection != null &&
          course.studentSection!.trim().isNotEmpty)
        course.studentSection!.trim(),
      if (course.instructorName != null &&
          course.instructorName!.trim().isNotEmpty)
        course.instructorName!.trim(),
    ];
    final metaLine = metaParts.join(' · ');

    final hasFactualSummary = upcomingCount > 0 || avgPct != null;

    return ObservatoryInteractiveCard(
      onTap: onTap,
      haptic: true,
      borderRadius: ObservatoryRadius.sheet,
      padding: const EdgeInsets.fromLTRB(14, 13, 8, 13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: CourseOrbitalBadge(color: accent),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      course.displayName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        height: 1.24,
                        color: c.ink,
                      ),
                    ),
                    if (metaLine.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        metaLine,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ObservatoryType.mono(
                          context,
                          size: 11.5,
                          color: c.inkMuted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (!isReadOnly)
                ObservatoryPopupMenuButton<String>(
                  tooltip: 'Options for ${course.displayName}',
                  onSelected: (v) {
                    if (v == 'edit') onEdit();
                    if (v == 'merge') onMerge();
                    if (v == 'delete') onDelete();
                  },
                  actions: [
                    const ObservatoryMenuAction(
                      value: 'edit',
                      label: 'Edit',
                      icon: Icons.edit_rounded,
                    ),
                    if (canMerge)
                      const ObservatoryMenuAction(
                        value: 'merge',
                        label: 'Merge duplicate…',
                        icon: Icons.merge_rounded,
                      ),
                    const ObservatoryMenuAction(
                      value: 'delete',
                      label: 'Delete',
                      icon: Icons.delete_outline_rounded,
                      destructive: true,
                      dividerBefore: true,
                    ),
                  ],
                )
              else
                const SizedBox(width: 6),
            ],
          ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.only(left: 33, right: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (hasFactualSummary)
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (upcomingCount > 0)
                        _StatusChip(
                          icon: Icons.event_available_rounded,
                          label: '$upcomingCount upcoming',
                          color: c.accent,
                          mono: false,
                        ),
                      if (avgPct != null)
                        _StatusChip(
                          icon: Icons.grade_outlined,
                          label: '${avgPct.toStringAsFixed(1)}% avg',
                          color: c.ink,
                          mono: true,
                        ),
                      if (upcomingCount == 0)
                        Text(
                          'No upcoming deadlines',
                          style: TextStyle(fontSize: 12, color: c.inkMuted),
                        ),
                      if (avgPct == null)
                        Text(
                          'No grades yet',
                          style: TextStyle(fontSize: 12, color: c.inkMuted),
                        ),
                    ],
                  )
                else
                  Text(
                    'No grades yet · No upcoming deadlines',
                    style: TextStyle(fontSize: 12.5, color: c.inkMuted),
                  ),
                if (attPct != null) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Text(
                        'Attendance',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: c.inkMuted,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${attPct.toStringAsFixed(1)}% · Target ${course.attendanceTargetPercent.toStringAsFixed(0)}%',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.end,
                          style: ObservatoryType.mono(
                            context,
                            size: 11.5,
                            weight: FontWeight.w700,
                            color: belowAtt ? c.critical : c.calm,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  CourseAttendanceProgressBar(
                    percent: attPct,
                    targetPercent: course.attendanceTargetPercent,
                    compact: true,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({
    required this.icon,
    required this.label,
    required this.color,
    required this.mono,
  });

  final IconData icon;
  final String label;
  final Color color;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: c.surfaceElevated,
        borderRadius: ObservatoryRadius.pill,
        border: Border.all(color: c.hairline),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 5),
          Text(
            label,
            style: mono
                ? ObservatoryType.mono(
                    context,
                    size: 11.5,
                    weight: FontWeight.w700,
                    color: color,
                  )
                : TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: color,
                  ),
          ),
        ],
      ),
    );
  }
}
