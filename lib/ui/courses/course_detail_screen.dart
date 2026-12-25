import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../radar/assessment_form_sheet.dart';
import '../shared/observatory_ui.dart';
import 'course_grades_tab.dart';
import 'course_merge_dialog.dart';
import 'course_overview_tab.dart';

/// Full-screen Course Detail pushed on mobile/compact widths (`UC-02.7`).
class CourseDetailScreen extends ConsumerWidget {
  const CourseDetailScreen({
    super.key,
    required this.courseId,
    required this.onEdit,
    required this.onSelectAssessment,
  });

  final String courseId;
  final ValueChanged<Course> onEdit;
  final ValueChanged<Assessment> onSelectAssessment;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appState = ref.watch(appControllerProvider).value ?? const AppState();
    final course = appState.courses.cast<Course?>().firstWhere(
          (crs) => crs?.id == courseId,
          orElse: () => null,
        );

    if (course == null) {
      return const ObservatorySubpageScaffold(
        title: 'Course',
        body: Center(child: Text('Course not found.')),
      );
    }

    return ObservatorySubpageScaffold(
      title: course.displayName,
      actions: [
        if (!appState.isViewingArchived)
          SizedBox(
            width: ObservatoryTouch.mobileMin,
            height: ObservatoryTouch.mobileMin,
            child: IconButton(
              tooltip: 'Edit course',
              onPressed: () => onEdit(course),
              icon: const Icon(Icons.edit_rounded, size: 20),
            ),
          ),
      ],
      body: CourseDetailBody(
        course: course,
        appState: appState,
        onEdit: () => onEdit(course),
        onSelectAssessment: onSelectAssessment,
        onDeleted: () {
          if (Navigator.of(context).canPop()) Navigator.of(context).pop();
        },
      ),
    );
  }
}

/// 4-tab Course Detail pane shared by Desktop split view and Mobile push.
class CourseDetailBody extends ConsumerWidget {
  const CourseDetailBody({
    super.key,
    required this.course,
    required this.appState,
    required this.onEdit,
    required this.onSelectAssessment,
    this.onDeleted,
  });

  final Course course;
  final AppState appState;
  final VoidCallback onEdit;
  final ValueChanged<Assessment> onSelectAssessment;
  final VoidCallback? onDeleted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accent = parseHexColor(course.colorHex);
    final isReadOnly = appState.isViewingArchived;
    final courseAssessments = appState.assessments
        .where((a) => a.courseId == course.id && a.effectiveLifecycleState != AssessmentLifecycleState.dismissed)
        .toList();
    final courseGrades = appState.grades.where((g) => g.courseId == course.id).toList();
    final coursePosts = appState.forumPosts.where((p) => p.courseId == course.id).toList();

    return DefaultTabController(
      length: 4,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 14, 8),
            child: Row(
              children: [
                Container(width: 11, height: 11, decoration: BoxDecoration(color: accent, shape: BoxShape.circle)),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(course.displayName, style: ObservatoryType.display(context, size: 20), maxLines: 1, overflow: TextOverflow.ellipsis),
                      if (!course.id.startsWith('course_') || course.studentSection != null)
                        Text(
                          [
                            if (!course.id.startsWith('course_')) course.id,
                            if (course.studentSection != null) course.studentSection!,
                          ].join(' · '),
                          style: ObservatoryType.mono(context, size: 12),
                        ),
                    ],
                  ),
                ),
                if (!isReadOnly)
                  ObservatoryPopupMenuButton<String>(
                    tooltip: 'Course options',
                    onSelected: (val) async {
                      if (val == 'edit') {
                        onEdit();
                      } else if (val == 'merge') {
                        await showMergeCoursesDialog(context, ref, primary: course, candidates: appState.courses);
                      } else if (val == 'delete') {
                        final deleted = await showDeleteCourseDialog(context, ref, course);
                        if (deleted && onDeleted != null) onDeleted!();
                      }
                    },
                    actions: [
                      const ObservatoryMenuAction(value: 'edit', label: 'Edit course', icon: Icons.edit_rounded),
                      if (appState.courses.length >= 2)
                        const ObservatoryMenuAction(value: 'merge', label: 'Merge with duplicate…', icon: Icons.merge_rounded),
                      const ObservatoryMenuAction(
                        value: 'delete',
                        label: 'Delete course',
                        icon: Icons.delete_outline_rounded,
                        destructive: true,
                        dividerBefore: true,
                      ),
                    ],
                  ),
              ],
            ),
          ),
          TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              const Tab(text: 'Overview'),
              Tab(text: 'Assessments (${courseAssessments.length})'),
              Tab(text: 'Grades (${courseGrades.length})'),
              Tab(text: 'Announcements (${coursePosts.length})'),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: [
                CourseOverviewTab(course: course, appState: appState, isReadOnly: isReadOnly),
                _CourseAssessmentsTab(
                  course: course,
                  assessments: courseAssessments,
                  isReadOnly: isReadOnly,
                  onSelectAssessment: onSelectAssessment,
                ),
                CourseGradesTab(course: course, grades: courseGrades, isReadOnly: isReadOnly),
                CourseAnnouncementsTab(posts: coursePosts),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CourseAssessmentsTab extends StatelessWidget {
  const _CourseAssessmentsTab({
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
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 28),
      children: [
        if (!isReadOnly) ...[
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
              onPressed: () => showAssessmentFormSheet(context, preselectedCourseId: course.id),
              icon: const Icon(Icons.add_rounded, size: 17),
              label: const Text('Add assessment'),
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (assessments.isEmpty)
          Text('No assessments for this course yet.', style: TextStyle(fontSize: 13, color: c.inkMuted))
        else
          for (final a in assessments)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: ObservatoryInteractiveCard(
                borderRadius: ObservatoryRadius.card,
                haptic: true,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                onTap: () => onSelectAssessment(a),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(a.title, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.ink)),
                          const SizedBox(height: 2),
                          Text(
                            '${a.type.label} · ${a.dateIso ?? kUnknownDisplay}${a.startTime != null ? ' · ${a.startTime}' : ''}',
                            style: ObservatoryType.mono(context, size: 11.5),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(Icons.chevron_right_rounded, size: 18, color: c.inkMuted),
                  ],
                ),
              ),
            ),
      ],
    );
  }
}
