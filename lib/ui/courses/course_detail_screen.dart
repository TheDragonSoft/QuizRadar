import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../radar/assessment_form_sheet.dart';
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
          (c) => c?.id == courseId,
          orElse: () => null,
        );
    final c = context.obs;

    if (course == null) {
      return Scaffold(
        backgroundColor: c.canvas,
        appBar: AppBar(title: const Text('Course')),
        body: const Center(child: Text('Course not found.')),
      );
    }

    return Scaffold(
      backgroundColor: c.canvas,
      appBar: AppBar(
        backgroundColor: c.rail,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: Text(
          course.displayName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          if (!appState.isViewingArchived)
            IconButton(
              tooltip: 'Edit course',
              onPressed: () => onEdit(course),
              icon: const Icon(Icons.edit_outlined, size: 20),
            ),
        ],
      ),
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
    final c = context.obs;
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
                Container(width: 4, height: 34, decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(2))),
                const SizedBox(width: 12),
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
                  PopupMenuButton<String>(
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
                    itemBuilder: (_) => [
                      const PopupMenuItem(value: 'edit', child: Text('Edit course')),
                      if (appState.courses.length >= 2)
                        const PopupMenuItem(value: 'merge', child: Text('Merge with duplicate…')),
                      PopupMenuItem(
                        value: 'delete',
                        child: Text('Delete course', style: TextStyle(color: c.critical)),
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
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                onTap: () => onSelectAssessment(a),
                title: Text(a.title, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.ink)),
                subtitle: Text(
                  '${a.type.label} · ${a.dateIso ?? kUnknownDisplay}${a.startTime != null ? ' · ${a.startTime}' : ''}',
                  style: ObservatoryType.mono(context, size: 11.5),
                ),
                trailing: Icon(Icons.chevron_right_rounded, size: 18, color: c.inkMuted),
              ),
            ),
      ],
    );
  }
}
