import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../shared/observatory_ui.dart';
import 'course_attendance_bar.dart';
import 'course_merge_dialog.dart';

/// Shared overflow menu for course detail actions (`Edit`, `Merge…`, `Delete`).
class CourseDetailOptionsMenu extends ConsumerWidget {
  const CourseDetailOptionsMenu({
    super.key,
    required this.course,
    required this.appState,
    required this.onEdit,
    this.onDeleted,
    this.compactLabels = false,
  });

  final Course course;
  final AppState appState;
  final VoidCallback onEdit;
  final VoidCallback? onDeleted;
  final bool compactLabels;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ObservatoryPopupMenuButton<String>(
      tooltip: 'Course options',
      onSelected: (val) async {
        if (val == 'edit') {
          onEdit();
        } else if (val == 'merge') {
          await showMergeCoursesDialog(
            context,
            ref,
            primary: course,
            candidates: appState.courses,
          );
        } else if (val == 'delete') {
          final deleted = await showDeleteCourseDialog(context, ref, course);
          if (deleted && context.mounted && onDeleted != null) onDeleted!();
        }
      },
      actions: [
        ObservatoryMenuAction(
          value: 'edit',
          label: compactLabels ? 'Edit' : 'Edit course',
          icon: Icons.edit_rounded,
        ),
        if (appState.courses.length >= 2)
          ObservatoryMenuAction(
            value: 'merge',
            label: compactLabels ? 'Merge…' : 'Merge with duplicate…',
            icon: Icons.merge_rounded,
          ),
        ObservatoryMenuAction(
          value: 'delete',
          label: compactLabels ? 'Delete' : 'Delete course',
          icon: Icons.delete_outline_rounded,
          destructive: true,
          dividerBefore: true,
        ),
      ],
    );
  }
}

/// Mobile pushed top bar for [CourseDetailScreen] with orbital course dot,
/// Subject Name First title, code/section subtitle, and overflow menu.
class CourseDetailMobileTopBar extends StatelessWidget {
  const CourseDetailMobileTopBar({
    super.key,
    required this.course,
    required this.appState,
    required this.onEdit,
    required this.onDeleted,
  });

  final Course course;
  final AppState appState;
  final VoidCallback onEdit;
  final VoidCallback onDeleted;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final tt = Theme.of(context).textTheme;
    final accent = parseHexColor(course.colorHex);
    final isReadOnly = appState.isViewingArchived;
    final subtitleParts = <String>[
      if (!course.id.startsWith('course_')) course.id,
      if (course.studentSection != null &&
          course.studentSection!.trim().isNotEmpty)
        course.studentSection!.trim(),
    ];
    final subtitle = subtitleParts.join(' · ');

    return Container(
      decoration: BoxDecoration(
        color: c.commandBar,
        border: Border(bottom: BorderSide(color: c.hairline)),
      ),
      child: SafeArea(
        bottom: false,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.all(ObservatorySpace.xs),
            child: Row(
              children: [
                SizedBox(
                  width: ObservatoryTouch.mobileMin,
                  height: ObservatoryTouch.mobileMin,
                  child: IconButton(
                    tooltip: 'Back',
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: Icon(
                      Icons.arrow_back_rounded,
                      size: 20,
                      color: c.ink,
                    ),
                  ),
                ),
                CourseOrbitalBadge(color: accent, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        course.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: tt.titleMedium?.copyWith(color: c.ink),
                      ),
                      if (subtitle.isNotEmpty)
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ObservatoryType.mono(
                            context,
                            size: 11.5,
                            color: c.inkMuted,
                          ),
                        ),
                    ],
                  ),
                ),
                if (!isReadOnly)
                  CourseDetailOptionsMenu(
                    course: course,
                    appState: appState,
                    onEdit: onEdit,
                    onDeleted: onDeleted,
                    compactLabels: true,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Desktop/Tablet split-view header row for [CourseDetailBody].
class CourseDetailSplitHeader extends StatelessWidget {
  const CourseDetailSplitHeader({
    super.key,
    required this.course,
    required this.appState,
    required this.onEdit,
    this.onDeleted,
  });

  final Course course;
  final AppState appState;
  final VoidCallback onEdit;
  final VoidCallback? onDeleted;

  @override
  Widget build(BuildContext context) {
    final accent = parseHexColor(course.colorHex);
    final isReadOnly = appState.isViewingArchived;

    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 14, 14, 8),
      child: Row(
        children: [
          Container(
            width: 11,
            height: 11,
            decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  course.displayName,
                  style: ObservatoryType.display(context, size: 20),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (!course.id.startsWith('course_') ||
                    course.studentSection != null)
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
            CourseDetailOptionsMenu(
              course: course,
              appState: appState,
              onEdit: onEdit,
              onDeleted: onDeleted,
            ),
        ],
      ),
    );
  }
}
