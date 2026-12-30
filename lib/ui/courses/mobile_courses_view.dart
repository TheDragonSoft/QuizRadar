import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../shared/observatory_ui.dart';
import '../shell/mobile_chrome.dart';

/// Mobile Courses Hub (`< 600px`) with constellation sky header and tactile
/// metric cards matching the approved hybrid phone UI.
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

    final attendanceByCourse = <String, double>{};
    final latestGradeByCourse = <String, GradeItem>{};
    for (final g in appState.grades) {
      if (g.isAttendance) {
        if (g.computedPercent != null && !attendanceByCourse.containsKey(g.courseId)) {
          attendanceByCourse[g.courseId] = g.computedPercent!;
        }
      } else if (g.rawScore != null && g.maxScore != null && !latestGradeByCourse.containsKey(g.courseId)) {
        latestGradeByCourse[g.courseId] = g;
      }
    }
    final nextUpcomingByCourse = <String, String>{};
    for (final a in appState.assessments) {
      final cid = a.courseId;
      if (cid != null &&
          !nextUpcomingByCourse.containsKey(cid) &&
          a.effectiveLifecycleState != AssessmentLifecycleState.dismissed &&
          a.isUpcomingAt(now)) {
        nextUpcomingByCourse[cid] = a.title;
      }
    }

    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              MobileStarryTopBar(
                themeMode: appState.themeMode,
                semesterName: appState.viewingSemester?.name ?? kDefaultSemesterName,
                isSyncing: appState.isSyncing, showSync: !isReadOnly && hasSources,
                onSync: onSync, bottomPadding: 34,
                child: Row(children: [
                  const Text('Courses', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: -0.6, color: Colors.white)),
                  const Spacer(),
                  if (canMerge)
                    InkWell(
                      onTap: () => onMergeCourse(appState.courses.first),
                      borderRadius: ObservatoryRadius.pill,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                        decoration: BoxDecoration(
                          color: ObservatorySkyTokens.glassPillDark,
                          borderRadius: ObservatoryRadius.pill,
                          border: Border.all(color: Colors.white.withValues(alpha: 0.24)),
                        ),
                        child: const Text('Merge ⇄', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Colors.white)),
                      ),
                    ),
                ]),
              ),
              const SizedBox(height: 6),
            ],
          ),
        ),
        if (appState.courses.isEmpty && appState.isSyncing)
          const SliverPadding(
            padding: EdgeInsets.all(ObservatorySpace.lg),
            sliver: SliverToBoxAdapter(child: CoursesListSkeleton()),
          )
        else if (appState.courses.isEmpty)
          SliverPadding(
            padding: const EdgeInsets.all(16),
            sliver: SliverToBoxAdapter(
              child: Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: c.surface,
                  borderRadius: ObservatoryRadius.sheet,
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
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverList.builder(
              itemCount: appState.courses.length,
              itemBuilder: (_, idx) {
                final course = appState.courses[idx];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _MobileCourseCard(
                    course: course,
                    attPct: attendanceByCourse[course.id],
                    latestGrade: latestGradeByCourse[course.id],
                    nextUpcomingTitle: nextUpcomingByCourse[course.id],
                    isReadOnly: isReadOnly,
                    canMerge: canMerge,
                    onTap: () => onOpenCourse(course),
                    onEdit: () => onEditCourse(course),
                    onMerge: () => onMergeCourse(course),
                    onDelete: () => onDeleteCourse(course),
                  ),
                );
              },
            ),
          ),
        const SliverToBoxAdapter(child: SizedBox(height: 104)),
      ],
    );
  }
}

class _MobileCourseCard extends StatelessWidget {
  const _MobileCourseCard({
    required this.course,
    required this.attPct,
    required this.latestGrade,
    required this.nextUpcomingTitle,
    required this.isReadOnly,
    required this.canMerge,
    required this.onTap,
    required this.onEdit,
    required this.onMerge,
    required this.onDelete,
  });

  final Course course;
  final double? attPct;
  final GradeItem? latestGrade;
  final String? nextUpcomingTitle;
  final bool isReadOnly, canMerge;
  final VoidCallback onTap, onEdit, onMerge, onDelete;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final belowAtt = attPct != null && attPct! < course.attendanceTargetPercent;
    final latestGradeText = latestGrade == null
        ? kUnknownDisplay
        : '${latestGrade!.rawScore!.toStringAsFixed(0)} / ${latestGrade!.maxScore!.toStringAsFixed(0)}';
    final latestGradeLabel = latestGrade?.name ?? 'Graded';
    final nextTitle = nextUpcomingTitle ?? kUnknownDisplay;
    final metaLine = [
      if (course.instructorName != null && course.instructorName!.isNotEmpty) course.instructorName!,
      if (course.studentSection != null && course.studentSection!.isNotEmpty) course.studentSection!,
      if (!course.id.startsWith('course_') && (course.instructorName == null || course.instructorName!.isEmpty)) course.id,
    ].join(' · ');

    return ObservatoryInteractiveCard(
      onTap: onTap,
      haptic: true,
      borderRadius: ObservatoryRadius.sheet,
      padding: const EdgeInsets.fromLTRB(15, 13, 12, 13),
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
                    borderRadius: ObservatoryRadius.pill,
                    border: Border.all(color: (belowAtt ? c.critical : c.calm).withValues(alpha: 0.35)),
                  ),
                  child: Text(
                    '${attPct!.toStringAsFixed(1)}% Att.',
                    style: ObservatoryType.mono(context, size: 11, weight: FontWeight.w800, color: belowAtt ? c.critical : c.calm),
                  ),
                ),
              ],
              if (!isReadOnly)
                ObservatoryPopupMenuButton<String>(
                  tooltip: 'Options for ${course.displayName}',
                  onSelected: (v) {
                    if (v == 'edit') onEdit();
                    if (v == 'merge') onMerge();
                    if (v == 'delete') onDelete();
                  },
                  actions: [
                    const ObservatoryMenuAction(value: 'edit', label: 'Edit', icon: Icons.edit_rounded),
                    if (canMerge)
                      const ObservatoryMenuAction(value: 'merge', label: 'Merge duplicate…', icon: Icons.merge_rounded),
                    const ObservatoryMenuAction(value: 'delete', label: 'Delete', icon: Icons.delete_outline_rounded, destructive: true, dividerBefore: true),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(child: _MetricTile(label: latestGradeLabel, value: latestGradeText, mono: true)),
              const SizedBox(width: 8),
              Expanded(child: _MetricTile(label: 'Upcoming', value: nextTitle, mono: false)),
            ],
          ),
        ],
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
      decoration: BoxDecoration(color: c.surfaceElevated, borderRadius: ObservatoryRadius.card, border: Border.all(color: c.hairline)),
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
