import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../shared/observatory_ui.dart';
import 'course_assessments_tab.dart';
import 'course_detail_header.dart';
import 'course_grades_tab.dart';
import 'course_overview_tab.dart';

/// Full-screen Course Detail pushed on mobile/compact widths (`UC-02.7`).
///
/// Renders the course orbital dot, title, subtitle, and overflow actions once
/// in [CourseDetailMobileTopBar] while passing `showHeader: false` to
/// [CourseDetailBody] so the course title is never duplicated.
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

    void popIfMounted() {
      if (context.mounted && Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    }

    return Scaffold(
      backgroundColor: context.obs.canvas,
      body: Column(
        children: [
          CourseDetailMobileTopBar(
            course: course,
            appState: appState,
            onEdit: () => onEdit(course),
            onDeleted: popIfMounted,
          ),
          if (appState.isSyncing) const ObservatorySyncHairline(),
          Expanded(
            child: CourseDetailBody(
              course: course,
              appState: appState,
              showHeader: false,
              onEdit: () => onEdit(course),
              onSelectAssessment: onSelectAssessment,
              onDeleted: popIfMounted,
            ),
          ),
        ],
      ),
    );
  }
}

/// 4-tab Course Detail pane shared by Desktop split view and Mobile push.
class CourseDetailBody extends StatelessWidget {
  const CourseDetailBody({
    super.key,
    required this.course,
    required this.appState,
    required this.onEdit,
    required this.onSelectAssessment,
    this.onDeleted,
    this.showHeader = true,
  });

  final Course course;
  final AppState appState;
  final VoidCallback onEdit;
  final ValueChanged<Assessment> onSelectAssessment;
  final VoidCallback? onDeleted;
  final bool showHeader;

  @override
  Widget build(BuildContext context) {
    final isReadOnly = appState.isViewingArchived;
    final isCompact = MediaQuery.sizeOf(context).width < 600;
    final tabHeight = isCompact ? ObservatoryTouch.mobileMin : null;
    final courseAssessments = appState.assessments
        .where(
          (a) =>
              a.courseId == course.id &&
              a.effectiveLifecycleState != AssessmentLifecycleState.dismissed,
        )
        .toList();
    final courseGrades =
        appState.grades.where((g) => g.courseId == course.id).toList();
    final coursePosts =
        appState.forumPosts.where((p) => p.courseId == course.id).toList();

    return DefaultTabController(
      length: 4,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showHeader)
            CourseDetailSplitHeader(
              course: course,
              appState: appState,
              onEdit: onEdit,
              onDeleted: onDeleted,
            ),
          TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            indicatorSize: TabBarIndicatorSize.label,
            tabs: [
              Tab(height: tabHeight, text: 'Overview'),
              Tab(
                height: tabHeight,
                text: 'Assessments (${courseAssessments.length})',
              ),
              Tab(height: tabHeight, text: 'Grades (${courseGrades.length})'),
              Tab(
                height: tabHeight,
                text: 'Announcements (${coursePosts.length})',
              ),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: [
                CourseOverviewTab(
                  course: course,
                  appState: appState,
                  isReadOnly: isReadOnly,
                ),
                CourseAssessmentsTab(
                  course: course,
                  assessments: courseAssessments,
                  isReadOnly: isReadOnly,
                  onSelectAssessment: onSelectAssessment,
                ),
                CourseGradesTab(
                  course: course,
                  grades: courseGrades,
                  isReadOnly: isReadOnly,
                ),
                CourseAnnouncementsTab(posts: coursePosts),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
