import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../shared/observatory_ui.dart';
import '../shell/desktop_command_bar.dart';
import '../shell/mobile_chrome.dart';
import 'course_detail_screen.dart';
import 'course_editor_sheet.dart';
import 'course_hub_card.dart';
import 'course_merge_dialog.dart';
import 'mobile_courses_view.dart';

/// Subject-first Courses Hub (`UC-02.1`–`02.7`) with master-detail split on
/// tablet/desktop (`>= 600px`) and clean push navigation on mobile.
class CoursesScreen extends ConsumerStatefulWidget {
  const CoursesScreen({
    super.key,
    required this.onSelectAssessment,
    this.focusedCourseId,
    this.focusNonce = 0,
    this.scrollToTopNonce = 0,
    this.onOpenPalette,
  });

  final ValueChanged<Assessment> onSelectAssessment;
  final String? focusedCourseId;
  final int focusNonce;
  final int scrollToTopNonce;
  final VoidCallback? onOpenPalette;

  @override
  ConsumerState<CoursesScreen> createState() => _CoursesScreenState();
}

class _CoursesScreenState extends ConsumerState<CoursesScreen> {
  String? _selectedCourseId;
  final ScrollController _mobileScrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _selectedCourseId = widget.focusedCourseId;
  }

  @override
  void didUpdateWidget(covariant CoursesScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.focusedCourseId != null && widget.focusNonce != oldWidget.focusNonce) {
      _selectedCourseId = widget.focusedCourseId;
    }
    if (widget.scrollToTopNonce != oldWidget.scrollToTopNonce &&
        _mobileScrollController.hasClients) {
      if (ObservatoryMotion.isReduced(context)) {
        _mobileScrollController.jumpTo(0);
      } else {
        _mobileScrollController.animateTo(
          0,
          duration: ObservatoryMotion.standard,
          curve: ObservatoryMotion.enterCurve,
        );
      }
    }
  }

  @override
  void dispose() {
    _mobileScrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final appState = ref.watch(appControllerProvider).value ?? const AppState();
    final c = context.obs;
    final isReadOnly = appState.isViewingArchived;

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 600) {
          return MobileCoursesView(
            appState: appState,
            isReadOnly: isReadOnly,
            scrollController: _mobileScrollController,
            onTapSemester: () => showMobileSemesterSwitcherSheet(context),
            onAddCourse: () => showCourseEditorSheet(context),
            onOpenCourse: (course) => Navigator.of(context).push(
              observatoryPageRoute<void>(
                (_) => CourseDetailScreen(
                  courseId: course.id,
                  onEdit: (crs) => showCourseEditorSheet(context, existing: crs),
                  onSelectAssessment: widget.onSelectAssessment,
                ),
              ),
            ),
            onEditCourse: (course) => showCourseEditorSheet(context, existing: course),
            onMergeCourse: (course) => showMergeCoursesDialog(context, ref, primary: course, candidates: appState.courses),
            onDeleteCourse: (course) => showDeleteCourseDialog(context, ref, course),
            onSync: () => ref.read(syncNotifierProvider.notifier).syncAllSources(),
            onRefresh: () async {
              ObservatoryHaptics.detent();
              await ref.read(syncNotifierProvider.notifier).syncAllSources();
            },
          );
        }
        final isSplit = constraints.maxWidth >= 600 && appState.courses.isNotEmpty;
        final masterWidth = constraints.maxWidth >= 1100 ? 350.0 : (constraints.maxWidth >= 900 ? 310.0 : 252.0);

        Course? activeCourse;
        if (isSplit) {
          activeCourse = appState.courses.cast<Course?>().firstWhere(
                (x) => x?.id == _selectedCourseId,
                orElse: () => appState.courses.first,
              );
        }

        final listPane = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (appState.courses.isEmpty && appState.isSyncing)
              const Expanded(
                child: Padding(
                  padding: EdgeInsets.all(ObservatorySpace.lg),
                  child: SingleChildScrollView(child: CoursesListSkeleton()),
                ),
              )
            else if (appState.courses.isEmpty)
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 400),
                    child: Card(
                      margin: const EdgeInsets.all(20),
                      child: Padding(
                        padding: const EdgeInsets.all(22),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('No courses yet', style: Theme.of(context).textTheme.titleMedium),
                            const SizedBox(height: 6),
                            Text(
                              'Add a course manually, import a timetable screenshot, or connect Moodle in Settings.',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            if (!isReadOnly) ...[
                              const SizedBox(height: 14),
                              FilledButton(
                                onPressed: () => showCourseEditorSheet(context),
                                child: const Text('Add first course'),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              )
            else
              Expanded(
                child: ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                  itemCount: appState.courses.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, idx) {
                    final course = appState.courses[idx];
                    final selected = isSplit && activeCourse?.id == course.id;
                    final upcomingCount = appState.assessments.where((a) =>
                        a.courseId == course.id &&
                        a.effectiveLifecycleState != AssessmentLifecycleState.dismissed &&
                        a.isUpcomingAt(DateTime.now())).length;
                    final attItems = appState.grades.where((g) => g.courseId == course.id && g.isAttendance && g.computedPercent != null).toList();
                    final attPct = attItems.isEmpty ? null : attItems.first.computedPercent;

                    return CourseHubCard(
                      course: course,
                      selected: selected,
                      upcomingCount: upcomingCount,
                      attendancePct: attPct,
                      isReadOnly: isReadOnly,
                      canMerge: appState.courses.length >= 2,
                      onTap: () {
                        if (isSplit) {
                          setState(() => _selectedCourseId = course.id);
                        } else {
                          Navigator.of(context).push(
                            observatoryPageRoute<void>(
                              (_) => CourseDetailScreen(
                                courseId: course.id,
                                onEdit: (crs) => showCourseEditorSheet(context, existing: crs),
                                onSelectAssessment: widget.onSelectAssessment,
                              ),
                            ),
                          );
                        }
                      },
                      onEdit: () => showCourseEditorSheet(context, existing: course),
                      onMerge: () => showMergeCoursesDialog(context, ref, primary: course, candidates: appState.courses),
                      onDelete: () => showDeleteCourseDialog(context, ref, course),
                    );
                  },
                ),
              ),
          ],
        );

        final semName = appState.viewingSemester?.name ?? kDefaultSemesterName;
        final content = (!isSplit || activeCourse == null)
            ? listPane
            : Row(
                children: [
                  SizedBox(width: masterWidth, child: listPane),
                  VerticalDivider(width: 1, thickness: 1, color: c.hairline),
                  Expanded(
                    child: CourseDetailBody(
                      course: activeCourse,
                      appState: appState,
                      onEdit: () => showCourseEditorSheet(context, existing: activeCourse),
                      onSelectAssessment: widget.onSelectAssessment,
                      onDeleted: () => setState(() => _selectedCourseId = null),
                    ),
                  ),
                ],
              );

        return Column(
          children: [
            DesktopCommandBar(
              title: 'Courses',
              badgeText: '$semName · ${appState.courses.length} active',
              onOpenPalette: widget.onOpenPalette,
              primaryLabel: isReadOnly ? null : 'Add Course',
              onPrimaryAction: isReadOnly ? null : () => showCourseEditorSheet(context),
            ),
            Expanded(child: content),
          ],
        );
      },
    );
  }
}
