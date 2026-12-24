import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../shell/mobile_chrome.dart';

/// Mobile Courses Hub (`< 600px`) with constellation sky header and tactile
/// 18px metric cards matching the approved hybrid phone UI.
class MobileCoursesView extends StatelessWidget {
  const MobileCoursesView({
    super.key,
    required this.appState,
    required this.isReadOnly,
    required this.onAddCourse,
    required this.onOpenCourse,
    required this.onEditCourse,
    required this.onMergeCourse,
    required this.onDeleteCourse,
    required this.onSync,
  });

  final AppState appState;
  final bool isReadOnly;
  final VoidCallback onAddCourse;
  final ValueChanged<Course> onOpenCourse;
  final ValueChanged<Course> onEditCourse;
  final ValueChanged<Course> onMergeCourse;
  final ValueChanged<Course> onDeleteCourse;
  final VoidCallback onSync;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final now = DateTime.now();
    final canMerge = !isReadOnly && appState.courses.length >= 2;
    final hasSources =
        appState.moodleConnected || appState.gmailConnected || appState.icsFeedUrls.isNotEmpty;

    return ListView(
      padding: const EdgeInsets.only(bottom: 104),
      children: [
        MobileStarryTopBar(
          themeMode: appState.themeMode,
          semesterName: appState.viewingSemester?.name ?? kDefaultSemesterName,
          isSyncing: appState.isSyncing,
          showSync: !isReadOnly && hasSources,
          onSync: onSync,
          bottomPadding: 34,
          child: Row(
            children: [
              const Text(
                'Courses',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.6,
                  color: Colors.white,
                ),
              ),
              const Spacer(),
              if (canMerge)
                InkWell(
                  onTap: () => onMergeCourse(appState.courses.first),
                  borderRadius: BorderRadius.circular(999),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0F172A).withValues(alpha: 0.60),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.24)),
                    ),
                    child: const Text(
                      'Merge ⇄',
                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Colors.white),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        if (appState.courses.isEmpty)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: c.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: c.hairline),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('No courses yet', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: c.ink)),
                  const SizedBox(height: 6),
                  Text(
                    'Add a course manually, import a timetable screenshot, or connect Moodle in Settings.',
                    style: TextStyle(fontSize: 13, color: c.inkMuted),
                  ),
                  if (!isReadOnly) ...[
                    const SizedBox(height: 14),
                    FilledButton(onPressed: onAddCourse, child: const Text('Add first course')),
                  ],
                ],
              ),
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              children: [
                for (final course in appState.courses)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _MobileCourseCard(
                      course: course,
                      appState: appState,
                      now: now,
                      isReadOnly: isReadOnly,
                      canMerge: canMerge,
                      onTap: () => onOpenCourse(course),
                      onEdit: () => onEditCourse(course),
                      onMerge: () => onMergeCourse(course),
                      onDelete: () => onDeleteCourse(course),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _MobileCourseCard extends StatelessWidget {
  const _MobileCourseCard({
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
  final bool isReadOnly, canMerge;
  final VoidCallback onTap, onEdit, onMerge, onDelete;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final attItems = appState.grades.where((g) => g.courseId == course.id && g.isAttendance && g.computedPercent != null).toList();
    final attPct = attItems.isEmpty ? null : attItems.first.computedPercent;
    final belowAtt = attPct != null && attPct < course.attendanceTargetPercent;

    final graded = appState.grades.where((g) => g.courseId == course.id && !g.isAttendance && g.rawScore != null && g.maxScore != null).toList();
    final latestGrade = graded.isEmpty
        ? kUnknownDisplay
        : '${graded.first.rawScore!.toStringAsFixed(0)} / ${graded.first.maxScore!.toStringAsFixed(0)}';
    final latestGradeLabel = graded.isEmpty ? 'Graded' : graded.first.name;

    final upcoming = appState.assessments
        .where((a) =>
            a.courseId == course.id &&
            a.effectiveLifecycleState != AssessmentLifecycleState.dismissed &&
            a.isUpcomingAt(now))
        .toList();
    final nextTitle = upcoming.isEmpty ? kUnknownDisplay : upcoming.first.title;
    final metaLine = [
      if (course.instructorName != null && course.instructorName!.isNotEmpty) course.instructorName!,
      if (course.studentSection != null && course.studentSection!.isNotEmpty) course.studentSection!,
      if (!course.id.startsWith('course_') && (course.instructorName == null || course.instructorName!.isEmpty)) course.id,
    ].join(' · ');

    return Material(
      color: c.surface,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.fromLTRB(15, 13, 12, 13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: c.hairline),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          course.displayName,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: c.ink),
                        ),
                        if (metaLine.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(metaLine, style: TextStyle(fontSize: 12, color: c.inkMuted)),
                        ],
                      ],
                    ),
                  ),
                  if (attPct != null) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
                      decoration: BoxDecoration(
                        color: (belowAtt ? c.critical : c.calm).withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: (belowAtt ? c.critical : c.calm).withValues(alpha: 0.35)),
                      ),
                      child: Text(
                        '${attPct.toStringAsFixed(1)}% Att.',
                        style: ObservatoryType.mono(
                          context,
                          size: 11,
                          weight: FontWeight.w800,
                          color: belowAtt ? c.critical : c.calm,
                        ),
                      ),
                    ),
                  ],
                  if (!isReadOnly)
                    PopupMenuButton<String>(
                      padding: EdgeInsets.zero,
                      tooltip: 'Options for ${course.displayName}',
                      icon: Icon(Icons.more_vert_rounded, size: 18, color: c.inkMuted),
                      onSelected: (v) {
                        if (v == 'edit') onEdit();
                        if (v == 'merge') onMerge();
                        if (v == 'delete') onDelete();
                      },
                      itemBuilder: (_) => [
                        const PopupMenuItem(value: 'edit', child: Text('Edit')),
                        if (canMerge) const PopupMenuItem(value: 'merge', child: Text('Merge duplicate…')),
                        PopupMenuItem(value: 'delete', child: Text('Delete', style: TextStyle(color: c.critical))),
                      ],
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(child: _MetricTile(label: latestGradeLabel, value: latestGrade, mono: true)),
                  const SizedBox(width: 8),
                  Expanded(child: _MetricTile(label: 'Upcoming', value: nextTitle, mono: false)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({required this.label, required this.value, required this.mono});
  final String label, value;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(color: c.surfaceElevated, borderRadius: BorderRadius.circular(12), border: Border.all(color: c.hairline)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: c.inkMuted)),
        const SizedBox(height: 2),
        Text(value, maxLines: 1, overflow: TextOverflow.ellipsis,
          style: mono ? ObservatoryType.mono(context, size: 13.5, weight: FontWeight.w800, color: c.ink)
              : TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: c.ink)),
      ]),
    );
  }
}
