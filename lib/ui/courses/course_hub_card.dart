import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../theme/tokens.dart';

/// Desktop/tablet split-view master list card for a course (`UC-02.1`),
/// matching the tactile 18px mobile aesthetic with dot badge & pill attendance.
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

    return Material(
      color: selected ? c.surfaceElevated : c.surface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.fromLTRB(13, 12, 6, 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: selected ? c.accent : c.hairline, width: selected ? 1.5 : 1),
          ),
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
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: (belowAtt ? c.critical : c.calm).withValues(alpha: 0.32)),
                  ),
                  child: Text(
                    '${attendancePct!.toStringAsFixed(0)}%',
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
                PopupMenuButton<String>(
                  padding: EdgeInsets.zero,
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
    );
  }
}
