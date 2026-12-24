import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../theme/tokens.dart';

/// Desktop/tablet split-view master list card for a course (`UC-02.1`).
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
                          style: ObservatoryType.mono(
                            context,
                            size: 12,
                            weight: FontWeight.w600,
                            color: belowAtt ? c.high : c.inkMuted,
                          ),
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
