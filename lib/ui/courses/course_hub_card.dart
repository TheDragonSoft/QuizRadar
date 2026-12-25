import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../theme/tokens.dart';
import '../shared/observatory_ui.dart';

/// Desktop/tablet split-view master list card for a course (`UC-02.1`),
/// matching the tactile 16px mobile aesthetic with dot badge & pill attendance.
class CourseHubCard extends StatelessWidget {
  const CourseHubCard({
    super.key,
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

    return ObservatoryInteractiveCard(
      selected: selected,
      haptic: true,
      borderRadius: ObservatoryRadius.sheet,
      padding: const EdgeInsets.fromLTRB(13, 12, 6, 12),
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  course.displayName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: c.ink),
                ),
                if (subtitleParts.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    subtitleParts.join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ObservatoryType.mono(context, size: 11.5),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (attendancePct != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: (belowAtt ? c.critical : c.calm).withValues(alpha: 0.14),
                borderRadius: ObservatoryRadius.pill,
                border: Border.all(color: (belowAtt ? c.critical : c.calm).withValues(alpha: 0.32)),
              ),
              child: Text(
                '${attendancePct!.toStringAsFixed(0)}% att.',
                style: ObservatoryType.mono(
                  context,
                  size: 11.5,
                  weight: FontWeight.w700,
                  color: belowAtt ? c.critical : c.calm,
                ),
              ),
            )
          else
            Text(kUnknownDisplay, style: ObservatoryType.mono(context, size: 12, color: c.inkMuted)),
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
                const ObservatoryMenuAction(
                  value: 'delete',
                  label: 'Delete',
                  icon: Icons.delete_outline_rounded,
                  destructive: true,
                  dividerBefore: true,
                ),
              ],
            ),
        ],
      ),
    );
  }
}
