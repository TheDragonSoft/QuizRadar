import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import 'course_detail_screen.dart';
import 'course_editor_sheet.dart';
import 'course_merge_dialog.dart';

/// Subject-first Courses Hub (`UC-02.1`–`02.7`) with master-detail split on
/// tablet/desktop (`>= 600px`) and clean push navigation on mobile.
class CoursesScreen extends ConsumerStatefulWidget {
  const CoursesScreen({
    super.key,
    required this.onSelectAssessment,
    this.focusedCourseId,
    this.focusNonce = 0,
  });

  final ValueChanged<Assessment> onSelectAssessment;
  final String? focusedCourseId;
  final int focusNonce;

  @override
  ConsumerState<CoursesScreen> createState() => _CoursesScreenState();
}

class _CoursesScreenState extends ConsumerState<CoursesScreen> {
  String? _selectedCourseId;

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
  }

  @override
  Widget build(BuildContext context) {
    final appState = ref.watch(appControllerProvider).value ?? const AppState();
    final c = context.obs;
    final isReadOnly = appState.isViewingArchived;

    return LayoutBuilder(
      builder: (context, constraints) {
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
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 16, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text('Courses', style: ObservatoryType.display(context, size: 22)),
                  ),
                  if (!isReadOnly)
                    FilledButton.icon(
                      style: FilledButton.styleFrom(minimumSize: const Size(0, 42)),
                      onPressed: () => showCourseEditorSheet(context),
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('Add'),
                    ),
                ],
              ),
            ),
            if (appState.courses.isEmpty)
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
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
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

                    return _CourseHubCard(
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
                            MaterialPageRoute<void>(
                              builder: (_) => CourseDetailScreen(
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

        if (!isSplit || activeCourse == null) return listPane;

        return Row(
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
      },
    );
  }
}

class _CourseHubCard extends StatelessWidget {
  const _CourseHubCard({
    required this.course,
    required this.selected,
    required this.upcomingCount,
    required this.attendancePct,
    required this.isReadOnly,
    required this.canMerge,
    required this.onTap,
    required this.onEdit,
    required this.onMerge,
    required this.onDelete,
  });

  final Course course;
  final bool selected, isReadOnly, canMerge;
  final int upcomingCount;
  final double? attendancePct;
  final VoidCallback onTap, onEdit, onMerge, onDelete;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final accent = parseHexColor(course.colorHex);
    final belowAtt = attendancePct != null && attendancePct! < course.attendanceTargetPercent;
    final subtitleParts = [
      if (!course.id.startsWith('course_')) course.id,
      if (course.studentSection != null) course.studentSection!,
      if (upcomingCount > 0) '$upcomingCount due',
    ];

    return Material(
      color: selected ? c.surfaceElevated : c.surface,
      borderRadius: ObservatoryRadius.card,
      child: InkWell(
        onTap: onTap,
        borderRadius: ObservatoryRadius.card,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: ObservatoryRadius.card,
            border: Border.all(color: selected ? c.accent : c.hairline, width: selected ? 1.5 : 1),
          ),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  width: 4,
                  decoration: BoxDecoration(
                    color: accent,
                    borderRadius: const BorderRadius.horizontal(left: Radius.circular(11)),
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 11, 6, 11),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                course.displayName,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: c.ink),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                subtitleParts.join(' · '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: ObservatoryType.mono(context, size: 11.5),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          attendancePct != null ? '${attendancePct!.toStringAsFixed(0)}%' : kUnknownDisplay,
                          style: ObservatoryType.mono(context, size: 12, weight: FontWeight.w600, color: belowAtt ? c.high : c.inkMuted),
                        ),
                        if (!isReadOnly)
                          PopupMenuButton<String>(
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
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
