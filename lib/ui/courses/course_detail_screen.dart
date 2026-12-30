import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../shared/observatory_ui.dart';
import 'course_assessments_tab.dart';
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
    this.courseAssessments,
    this.courseGrades,
    this.onDeleted,
  });

  final Course course;
  final AppState appState;
  final VoidCallback onEdit;
  final ValueChanged<Assessment> onSelectAssessment;
  final List<Assessment>? courseAssessments;
  final List<GradeItem>? courseGrades;
  final VoidCallback? onDeleted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accent = parseHexColor(course.colorHex);
    final isReadOnly = appState.isViewingArchived;
    final assessments = courseAssessments ??
        appState.assessments
            .where((a) => a.courseId == course.id && a.effectiveLifecycleState != AssessmentLifecycleState.dismissed)
            .toList();
    final grades = courseGrades ?? appState.grades.where((g) => g.courseId == course.id).toList();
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
              Tab(text: 'Assessments (${assessments.length})'),
              Tab(text: 'Grades (${grades.length})'),
              Tab(text: 'Announcements (${coursePosts.length})'),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: [
                CourseOverviewTab(
                  course: course,
                  appState: appState,
                  isReadOnly: isReadOnly,
                  courseAssessments: assessments,
                  courseGrades: grades,
                ),
                CourseAssessmentsTab(
                  course: course,
                  assessments: assessments,
                  isReadOnly: isReadOnly,
                  onSelectAssessment: onSelectAssessment,
                ),
                CourseGradesTab(course: course, grades: grades, isReadOnly: isReadOnly),
                CourseAnnouncementsTab(posts: coursePosts),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
