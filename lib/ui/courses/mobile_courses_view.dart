import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../shared/observatory_ui.dart';
import '../shell/mobile_chrome.dart';
import 'mobile_course_card.dart';

/// Mobile Courses Hub (`< 600px`) with collapsing celestial sky header,
/// pull-to-refresh, scroll-to-top, and orbital subject-first course cards.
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
    this.scrollController,
    this.onTapSemester,
    this.onRefresh,
  });

  final AppState appState;
  final bool isReadOnly;
  final VoidCallback onAddCourse;
  final ValueChanged<Course> onOpenCourse;
  final ValueChanged<Course> onEditCourse;
  final ValueChanged<Course> onMergeCourse;
  final ValueChanged<Course> onDeleteCourse;
  final VoidCallback onSync;
  final ScrollController? scrollController;
  final VoidCallback? onTapSemester;
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final now = DateTime.now();
    final canMerge = !isReadOnly && appState.courses.length >= 2;
    final hasSources =
        appState.moodleConnected ||
        appState.gmailConnected ||
        appState.icsFeedUrls.isNotEmpty;
    final topPad = MediaQuery.paddingOf(context).top;
    final bottomPad = 104.0 + MediaQuery.paddingOf(context).bottom;

    Future<void> handleRefresh() async {
      if (onRefresh != null) {
        await onRefresh!();
      } else {
        ObservatoryHaptics.detent();
        onSync();
      }
    }

    return RefreshIndicator(
      onRefresh: handleRefresh,
      color: c.accent,
      backgroundColor: c.surface,
      edgeOffset: topPad + 64,
      child: CustomScrollView(
        controller: scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          MobileCelestialSliverHeader(
            themeMode: appState.themeMode,
            semesterName:
                appState.viewingSemester?.name ?? kDefaultSemesterName,
            isSyncing: appState.isSyncing,
            title: 'Courses',
            expandedHeight: 132,
            showSync: !isReadOnly && hasSources,
            onTapSemester: onTapSemester,
            onSync: onSync,
            trailing: isReadOnly
                ? null
                : ObservatoryPopupMenuButton<String>(
                    tooltip: 'Course actions',
                    onSelected: (v) {
                      if (v == 'add') {
                        onAddCourse();
                      } else if (v == 'merge' && appState.courses.isNotEmpty) {
                        onMergeCourse(appState.courses.first);
                      }
                    },
                    actions: [
                      const ObservatoryMenuAction(
                        value: 'add',
                        label: 'Add course',
                        icon: Icons.add_rounded,
                      ),
                      if (canMerge)
                        const ObservatoryMenuAction(
                          value: 'merge',
                          label: 'Merge duplicate courses…',
                          icon: Icons.merge_rounded,
                        ),
                    ],
                    child: SizedBox(
                      width: ObservatoryTouch.mobileMin,
                      height: ObservatoryTouch.mobileMin,
                      child: Center(
                        child: Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: ObservatorySkyTokens.headerPillFill(
                              appState.themeMode,
                            ),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: ObservatorySkyTokens.headerPillBorder(
                                appState.themeMode,
                              ),
                            ),
                          ),
                          child: Icon(
                            Icons.more_horiz_rounded,
                            size: 19,
                            color: ObservatorySkyTokens.headerForeground(
                              appState.themeMode,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
          ),
          if (appState.courses.isEmpty && appState.isSyncing)
            SliverPadding(
              padding: EdgeInsets.fromLTRB(16, 12, 16, bottomPad),
              sliver: const SliverToBoxAdapter(
                child: CoursesListSkeleton(),
              ),
            )
          else if (appState.courses.isEmpty)
            SliverPadding(
              padding: EdgeInsets.fromLTRB(16, 16, 16, bottomPad),
              sliver: SliverToBoxAdapter(
                child: ObservatoryEmptyState(
                  emblem: ObservatoryEmptyEmblemKind.coursesUncharted,
                  title: 'No courses yet',
                  body:
                      'Add a course manually, import a timetable screenshot, or connect Moodle in Settings.',
                  primaryAction: isReadOnly
                      ? null
                      : FilledButton(
                          onPressed: onAddCourse,
                          child: const Text('Add first course'),
                        ),
                ),
              ),
            )
          else
            SliverPadding(
              padding: EdgeInsets.fromLTRB(16, 10, 16, bottomPad),
              sliver: SliverList.separated(
                itemCount: appState.courses.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (_, idx) {
                  final course = appState.courses[idx];
                  final card = MobileCourseCard(
                    course: course,
                    appState: appState,
                    now: now,
                    isReadOnly: isReadOnly,
                    canMerge: canMerge,
                    onTap: () => onOpenCourse(course),
                    onEdit: () => onEditCourse(course),
                    onMerge: () => onMergeCourse(course),
                    onDelete: () => onDeleteCourse(course),
                  );
                  if (idx < 6) {
                    return ObservatoryStaggeredReveal(
                      index: idx,
                      child: card,
                    );
                  }
                  return card;
                },
              ),
            ),
        ],
      ),
    );
  }
}
