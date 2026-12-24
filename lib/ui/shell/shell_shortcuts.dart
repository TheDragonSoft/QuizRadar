import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/models/models.dart';
import '../../platform/android_share.dart';
import '../../state/app_controller.dart';
import '../import/timetable_import_dialog.dart';
import 'app_shell.dart';

/// Builds global keyboard shortcut bindings for `AppShell` (`UC-10.4`),
/// guarding `Ctrl+N` against focused text fields, open modals, and archived terms.
Map<ShortcutActivator, VoidCallback> buildShellShortcuts({
  required VoidCallback onOpenPalette,
  required VoidCallback onSync,
  required VoidCallback onNewAssessment,
  required ValueChanged<AppTab> onSelectTab,
  required VoidCallback onEscape,
}) {
  void guardedNew() {
    final focus = FocusManager.instance.primaryFocus;
    if (focus?.context?.widget is EditableText) return;
    onNewAssessment();
  }

  return {
    const SingleActivator(LogicalKeyboardKey.keyK, control: true): onOpenPalette,
    const SingleActivator(LogicalKeyboardKey.keyK, meta: true): onOpenPalette,
    const SingleActivator(LogicalKeyboardKey.keyR, control: true): onSync,
    const SingleActivator(LogicalKeyboardKey.keyR, meta: true): onSync,
    const SingleActivator(LogicalKeyboardKey.keyN, control: true): guardedNew,
    const SingleActivator(LogicalKeyboardKey.keyN, meta: true): guardedNew,
    const SingleActivator(LogicalKeyboardKey.digit1, control: true): () => onSelectTab(AppTab.radar),
    const SingleActivator(LogicalKeyboardKey.digit2, control: true): () => onSelectTab(AppTab.schedule),
    const SingleActivator(LogicalKeyboardKey.digit3, control: true): () => onSelectTab(AppTab.courses),
    const SingleActivator(LogicalKeyboardKey.digit4, control: true): () => onSelectTab(AppTab.settings),
    const SingleActivator(LogicalKeyboardKey.digit1, meta: true): () => onSelectTab(AppTab.radar),
    const SingleActivator(LogicalKeyboardKey.digit2, meta: true): () => onSelectTab(AppTab.schedule),
    const SingleActivator(LogicalKeyboardKey.digit3, meta: true): () => onSelectTab(AppTab.courses),
    const SingleActivator(LogicalKeyboardKey.digit4, meta: true): () => onSelectTab(AppTab.settings),
    const SingleActivator(LogicalKeyboardKey.escape): onEscape,
  };
}

/// Computes a privacy-safe, honest next-up summary string for the Win32 tray tooltip.
String buildTrayNextUpSummary(AppState s) {
  final upcoming = s.radarAssessments().where((a) {
    final st = a.effectiveLifecycleState;
    if (st == AssessmentLifecycleState.dismissed ||
        st == AssessmentLifecycleState.submitted ||
        st == AssessmentLifecycleState.archived) {
      return false;
    }
    final d = a.daysUntil(DateTime.now());
    return d == null || d >= 0;
  }).toList();
  if (upcoming.isEmpty) return 'Clear sky';
  final first = upcoming.first;
  final subject = s.schedule.findCourse(first.courseId)?.displayName ?? first.courseName;
  final prefix = subject != null && subject.isNotEmpty ? '$subject ' : '';
  return 'Next: $prefix${first.title}';
}

/// Handles Android Share Sheet image events with archived-semester guard (`UC-07.5`).
Future<void> handleSharedImageIntake(
  BuildContext context, {
  required SharedImageEvent event,
  required SemesterState? semState,
  required VoidCallback onReturnToActive,
}) async {
  if (!event.hasImage) {
    final msg = event.error?.userMessage ?? SharedImageError.readFailed.userMessage;
    ScaffoldMessenger.of(context)..hideCurrentSnackBar()..showSnackBar(SnackBar(content: Text(msg)));
    return;
  }
  if (semState?.isViewingArchived ?? false) {
    final activeName = semState?.activeSemester.name ?? kDefaultSemesterName;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: const Text('You are viewing an archived semester (read-only).'),
        action: SnackBarAction(
          label: 'Switch to $activeName & import',
          onPressed: () {
            onReturnToActive();
            showTimetableImport(
              context,
              initialBytes: event.bytes,
              initialMimeType: event.mimeType,
              initialFileName: event.filename,
            );
          },
        ),
      ));
    return;
  }
  if (isTimetableImportOpen) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Close the current timetable import before sharing another image.')));
    return;
  }
  await showTimetableImport(
    context,
    initialBytes: event.bytes,
    initialMimeType: event.mimeType,
    initialFileName: event.filename,
  );
}
