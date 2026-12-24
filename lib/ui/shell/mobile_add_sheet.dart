import 'package:flutter/material.dart';

import '../../theme/tokens.dart';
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
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) {
      final c = ctx.obs;
      Widget tile(IconData icon, String title, String sub, VoidCallback action) => ListTile(
        leading: Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: c.surfaceElevated,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: c.hairline),
          ),
          child: Icon(icon, size: 19, color: c.accent),
        ),
        title: Text(title, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: c.ink)),
        subtitle: Text(sub, style: TextStyle(fontSize: 12, color: c.inkMuted)),
        onTap: () { Navigator.pop(ctx); action(); },
      );

      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                child: Text('Add to QuizRadar', style: Theme.of(ctx).textTheme.titleMedium),
              ),
              tile(Icons.assignment_outlined, 'Assessment or Exam', 'Quiz, midterm, lab, or deadline', onAddAssessment),
              tile(Icons.event_note_outlined, 'Personal Event', 'Study session or reminder on Schedule', onAddPersonalEvent),
              tile(Icons.document_scanner_outlined, 'Scan Timetable (Offline OCR)', 'Import weekly classes from photo or PDF', onImportTimetable),
              tile(Icons.bookmark_add_outlined, 'New Course', 'Add a subject with syllabus weights', onAddCourse),
            ],
          ),
        ),
      );
    },
  );
}
