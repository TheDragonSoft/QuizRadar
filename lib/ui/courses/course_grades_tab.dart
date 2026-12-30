import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../theme/tokens.dart';
import 'course_attendance_bar.dart';
import 'course_grade_cards.dart';
import 'course_weights_sheet.dart';
import 'course_what_if_card.dart';

/// Honest Gradebook, Attendance threshold alert, TA feedback, Syllabus
/// weights editor, and What-If calculator (`UC-02.8`, `02.9`, `02.10`).
class CourseGradesTab extends StatelessWidget {
  const CourseGradesTab({
    super.key,
    required this.course,
    required this.grades,
    required this.isReadOnly,
  });

  final Course course;
  final List<GradeItem> grades;
  final bool isReadOnly;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final attendance = grades.where((g) => g.isAttendance).toList();
    final coursework = grades.where((g) => !g.isAttendance).toList();
    final bundledCoursework = coursework.where(isBundledCourseworkItem).toList();
    final majorCoursework = coursework.where((g) => !isBundledCourseworkItem(g)).toList();
    final gradedCoursework =
        coursework.where((g) => g.computedPercent != null).toList();
    final hasWeights = course.syllabusWeights.isNotEmpty;
    final unweightedAvg = gradedCoursework.isEmpty
        ? null
        : gradedCoursework.fold<double>(0, (s, g) => s + g.computedPercent!) /
              gradedCoursework.length;

    final bottomPad = 28.0 + MediaQuery.paddingOf(context).bottom;

    return ListView(
      padding: EdgeInsets.fromLTRB(18, 14, 18, bottomPad),
      children: [
        // Attendance section (strictly separated from coursework!)
        Row(
          children: [
            Expanded(
              child: Text(
                'Attendance',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            Text(
              'Target ${course.attendanceTargetPercent.toStringAsFixed(0)}%',
              style: ObservatoryType.mono(context, size: 12),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (attendance.isEmpty)
          Text(
            'No attendance records synced yet.',
            style: TextStyle(fontSize: 13, color: c.inkMuted),
          )
        else
          for (final a in attendance)
            _AttendanceCard(
              item: a,
              targetPercent: course.attendanceTargetPercent,
            ),

        const SizedBox(height: 18),
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Text(
                'Coursework',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            if (!isReadOnly)
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: Size(0, MediaQuery.sizeOf(context).width < 600 ? ObservatoryTouch.mobileMin : 38),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  tapTargetSize: MediaQuery.sizeOf(context).width < 600
                      ? MaterialTapTargetSize.padded
                      : MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: () => showCourseWeightsSheet(context, course),
                icon: const Icon(Icons.tune_rounded, size: 15),
                label: const Text('Syllabus weights', style: TextStyle(fontSize: 12.5)),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (unweightedAvg != null && !hasWeights)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              'Unweighted average (weights not set): ${unweightedAvg.toStringAsFixed(1)}%',
              style: ObservatoryType.mono(context, size: 12.5, color: c.ink),
            ),
          ),
        if (coursework.isEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              'No grades posted yet.',
              style: TextStyle(fontSize: 13, color: c.inkMuted),
            ),
          )
        else ...[
          Container(
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: ObservatoryRadius.card,
              border: Border.all(color: c.hairline),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < majorCoursework.length; i++) ...[
                  if (i > 0) Divider(height: 1, color: c.hairline),
                  _CourseworkTile(item: majorCoursework[i]),
                ],
                if (bundledCoursework.isNotEmpty) ...[
                  if (majorCoursework.isNotEmpty) Divider(height: 1, color: c.hairline),
                  Padding(
                    padding: const EdgeInsets.all(10),
                    child: BundledCourseworkCard(items: bundledCoursework),
                  ),
                ],
                if (majorCoursework.isNotEmpty || bundledCoursework.isNotEmpty)
                  Divider(height: 1, color: c.hairline),
                Padding(
                  padding: const EdgeInsets.all(10),
                  child: TotalCourseworkCard(coursework: coursework),
                ),
              ],
            ),
          ),
        ],

        const SizedBox(height: 14),
        CourseWhatIfCard(course: course, courseworkGrades: coursework),
      ],
    );
  }
}

class _AttendanceCard extends StatelessWidget {
  const _AttendanceCard({required this.item, required this.targetPercent});
  final GradeItem item;
  final double targetPercent;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final pct = item.computedPercent;
    final below = pct != null && pct < targetPercent;
    final statusText = pct == null
        ? 'No percentage recorded'
        : below
            ? 'Below ${targetPercent.toStringAsFixed(0)}% target'
            : 'Meeting ${targetPercent.toStringAsFixed(0)}% target';
    final statusColor = pct == null
        ? c.inkMuted
        : (below ? c.critical : c.calm);

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    item.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: c.ink,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  pct != null ? '${pct.toStringAsFixed(1)}%' : kUnknownDisplay,
                  style: ObservatoryType.mono(
                    context,
                    size: 14,
                    weight: FontWeight.w700,
                    color: statusColor,
                  ),
                ),
              ],
            ),
            if (pct != null) ...[
              const SizedBox(height: 8),
              CourseAttendanceProgressBar(
                percent: pct,
                targetPercent: targetPercent,
              ),
            ],
            const SizedBox(height: 6),
            Text(
              statusText,
              style: TextStyle(
                fontSize: 12,
                fontWeight: below ? FontWeight.w600 : FontWeight.w500,
                color: statusColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CourseworkTile extends StatelessWidget {
  const _CourseworkTile({required this.item});
  final GradeItem item;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final scoreText = formatGradeItemScore(item);
    final pctText = item.computedPercent != null
        ? '${item.computedPercent!.toStringAsFixed(1)}%'
        : kUnknownDisplay;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    item.name,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: c.ink,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 120),
                  child: Text(
                    scoreText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: ObservatoryType.mono(
                      context,
                      size: 13,
                      weight: FontWeight.w600,
                      color: c.ink,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(pctText, style: ObservatoryType.mono(context, size: 12)),
              ],
            ),
            if (item.feedback != null && item.feedback!.trim().isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                item.feedback!.trim(),
                style: TextStyle(fontSize: 12.5, color: c.inkMuted),
              ),
            ],
          ],
        ),
      );
  }
}
