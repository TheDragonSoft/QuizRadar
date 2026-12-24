import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';

/// Safe Course Delete dialog showing exact cascade counts & Moodle resync
/// suppression toggle (`UC-02.3`).
Future<bool> showDeleteCourseDialog(
  BuildContext context,
  WidgetRef ref,
  Course course,
) async {
  final preview = await ref
      .read(coursesNotifierProvider.notifier)
      .previewDeleteCourse(course.id);
  if (!context.mounted) return false;

  var suppressMoodle = course.moodleId != null;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final c = ctx.obs;
        return AlertDialog(
          title: Text('Delete ${course.displayName}?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                preview.summary(),
                style: TextStyle(fontSize: 13.5, color: c.ink),
              ),
              if (course.moodleId != null) ...[
                const SizedBox(height: 12),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: suppressMoodle,
                  onChanged: (v) => setState(() => suppressMoodle = v ?? true),
                  title: const Text(
                    'Ignore this Moodle course during future syncs',
                    style: TextStyle(fontSize: 13),
                  ),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: c.critical),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Delete course'),
            ),
          ],
        );
      },
    ),
  );

  if (confirmed != true) return false;
  await ref
      .read(coursesNotifierProvider.notifier)
      .deleteCourse(course.id, suppressMoodleResync: suppressMoodle);
  return true;
}

/// Dry-run Merge Duplicate Courses dialog (`UC-02.4`).
Future<bool> showMergeCoursesDialog(
  BuildContext context,
  WidgetRef ref, {
  required Course primary,
  required List<Course> candidates,
}) async {
  final others = candidates.where((c) => c.id != primary.id).toList();
  if (others.isEmpty) return false;

  String selectedDupId = others.first.id;
  CourseMergePreview? preview = await ref
      .read(coursesNotifierProvider.notifier)
      .previewMergeCourses(
        primaryCourseId: primary.id,
        duplicateCourseId: selectedDupId,
      );
  if (!context.mounted) return false;

  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final c = ctx.obs;
        return AlertDialog(
          title: const Text('Merge duplicate course'),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Keep "${primary.displayName}" and merge another course into it:',
                  style: TextStyle(fontSize: 13, color: c.inkMuted),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: selectedDupId,
                  decoration: const InputDecoration(labelText: 'Course to merge & remove'),
                  items: [
                    for (final o in others)
                      DropdownMenuItem(
                        value: o.id,
                        child: Text(o.displayName, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (v) async {
                    if (v == null) return;
                    final nextPreview = await ref
                        .read(coursesNotifierProvider.notifier)
                        .previewMergeCourses(
                          primaryCourseId: primary.id,
                          duplicateCourseId: v,
                        );
                    if (!ctx.mounted) return;
                    setState(() {
                      selectedDupId = v;
                      preview = nextPreview;
                    });
                  },
                ),
                if (preview != null) ...[
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: c.surfaceElevated,
                      borderRadius: ObservatoryRadius.chip,
                      border: Border.all(color: c.hairline),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Combined preview',
                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: c.ink),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          preview!.summary(),
                          style: TextStyle(fontSize: 12.5, color: c.inkMuted),
                        ),
                        if (preview!.mergedAliases.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            'Aliases: ${preview!.mergedAliases.join(', ')}',
                            style: ObservatoryType.mono(context, size: 11.5),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Merge courses'),
            ),
          ],
        );
      },
    ),
  );

  if (confirmed != true) return false;
  await ref.read(coursesNotifierProvider.notifier).mergeCourses(
        primaryCourseId: primary.id,
        duplicateCourseId: selectedDupId,
      );
  return true;
}
