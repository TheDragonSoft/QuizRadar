import 'package:flutter/material.dart';

import '../../theme/tokens.dart';
import '../shared/observatory_ui.dart';
import 'app_shell.dart';

/// Quick-add mobile sheet opened from the floating matte `+` FAB.
void showMobileFabAddSheet(
  BuildContext context, {
  required AppTab activeTab,
  required VoidCallback onAddAssessment,
  required VoidCallback onAddCourse,
  required VoidCallback onImportTimetable,
  required VoidCallback onAddPersonalEvent,
}) {
  if (activeTab == AppTab.courses) {
    onAddCourse();
    return;
  }
  showObservatorySheet<void>(
    context,
    builder: (ctx) {
      final c = ctx.obs;
      Widget tile(IconData icon, String title, String sub, VoidCallback action) =>
          ObservatoryHoverTile(
            borderRadius: ObservatoryRadius.card,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            haptic: true,
            onTap: () {
              Navigator.pop(ctx);
              action();
            },
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: c.surfaceElevated,
                    borderRadius: ObservatoryRadius.card,
                    border: Border.all(color: c.hairline),
                  ),
                  child: Icon(icon, size: 19, color: c.accent),
                ),
                const SizedBox(width: ObservatorySpace.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: c.ink)),
                      const SizedBox(height: 1),
                      Text(sub, style: TextStyle(fontSize: 12, color: c.inkMuted)),
                    ],
                  ),
                ),
              ],
            ),
          );

      return ObservatorySheetFrame(
        title: 'Add to QuizRadar',
        contentPadding: const EdgeInsets.fromLTRB(
          ObservatorySpace.sm,
          ObservatorySpace.sm,
          ObservatorySpace.sm,
          ObservatorySpace.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            tile(Icons.assignment_rounded, 'Assessment or Exam', 'Quiz, midterm, lab, or deadline', onAddAssessment),
            const SizedBox(height: ObservatorySpace.xs),
            tile(Icons.event_note_rounded, 'Personal Event', 'Study session or reminder on Schedule', onAddPersonalEvent),
            const SizedBox(height: ObservatorySpace.xs),
            tile(Icons.document_scanner_rounded, 'Scan Timetable (Offline OCR)', 'Import weekly classes from photo or PDF', onImportTimetable),
            const SizedBox(height: ObservatorySpace.xs),
            tile(Icons.school_rounded, 'New Course', 'Add a subject with syllabus weights', onAddCourse),
          ],
        ),
      );
    },
  );
}
