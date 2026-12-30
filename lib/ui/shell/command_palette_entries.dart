import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../core/util/external_url_guard.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import 'app_shell.dart';

class PaletteEntry {
  PaletteEntry({
    required this.group,
    required this.title,
    required this.icon,
    required this.onRun,
    this.subtitle,
    this.trailingMono,
    this.accentDot,
    this.searchBlob = '',
    this.disabled = false,
  }) : searchTextLower = '$title ${subtitle ?? ''} $group $searchBlob'.toLowerCase();

  final String group;
  final String title;
  final String? subtitle;
  final String? trailingMono;
  final IconData icon;
  final Color? accentDot;
  final String searchBlob;
  final String searchTextLower;
  final VoidCallback onRun;
  final bool disabled;
}

/// Builds and filters Command Palette entries (`UC-10.4`), strictly respecting
/// archived-semester read-only guards and Subject Names First.
class CommandPaletteEntries {
  static const _dayShort = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
  static final RegExp _wsRe = RegExp(r'\s+');

  static List<PaletteEntry> build({
    required AppState appState,
    required ValueChanged<AppTab> onJumpTab,
    required ValueChanged<Assessment> onSelectAssessment,
    required ValueChanged<String> onSelectCourse,
    required VoidCallback onSync,
    required VoidCallback onImportTimetable,
    required ValueChanged<AppThemeMode> onSetTheme,
    VoidCallback? onAddAssessment,
    VoidCallback? onAddCourse,
    VoidCallback? onJumpToday,
    ValueChanged<String>? onSwitchSemester,
  }) {
    final s = appState;
    final archived = s.isViewingArchived;
    const archivedHint = 'Switch to an active semester to add items';
    final now = DateTime.now();

    final entries = <PaletteEntry>[
      PaletteEntry(
        group: 'Actions',
        title: 'Sync all sources',
        subtitle: archived
            ? 'Viewing archived term — read-only'
            : (s.isSyncing ? 'Sync currently running' : 'Refresh Moodle, Gmail, and calendar feeds'),
        trailingMono: 'Ctrl+R',
        icon: Icons.sync_rounded,
        searchBlob: 'sync refresh moodle gmail ics update all sources',
        disabled: archived,
        onRun: onSync,
      ),
      if (onAddAssessment != null)
        PaletteEntry(
          group: 'Actions',
          title: 'Add assessment',
          subtitle: archived ? archivedHint : 'Create a quiz, exam, lab, or assignment manually',
          trailingMono: 'Ctrl+N',
          icon: Icons.add_task_rounded,
          searchBlob: 'add new manual assessment quiz exam deadline assignment',
          disabled: archived,
          onRun: onAddAssessment,
        ),
      if (onAddCourse != null)
        PaletteEntry(
          group: 'Actions',
          title: 'Add course',
          subtitle: archived ? archivedHint : 'Add a subject to the current semester',
          icon: Icons.library_add_outlined,
          searchBlob: 'add new course subject class',
          disabled: archived,
          onRun: onAddCourse,
        ),
      PaletteEntry(
        group: 'Actions',
        title: 'Import timetable',
        subtitle: archived ? archivedHint : 'Read weekly classes from a screenshot locally',
        icon: Icons.auto_awesome_outlined,
        searchBlob: 'import timetable schedule screenshot ocr ai scan',
        disabled: archived,
        onRun: onImportTimetable,
      ),
      if (onJumpToday != null)
        PaletteEntry(
          group: 'Navigation',
          title: 'Jump to Today',
          subtitle: 'Center Schedule on today',
          icon: Icons.today_rounded,
          searchBlob: 'today jump schedule now calendar',
          onRun: onJumpToday,
        ),
      PaletteEntry(
        group: 'Navigation',
        title: 'Go to Radar',
        trailingMono: 'Ctrl+1',
        icon: Icons.radar_rounded,
        searchBlob: 'radar home upcoming deadlines exams',
        onRun: () => onJumpTab(AppTab.radar),
      ),
      PaletteEntry(
        group: 'Navigation',
        title: 'Go to Schedule',
        trailingMono: 'Ctrl+2',
        icon: Icons.calendar_view_week_rounded,
        searchBlob: 'schedule calendar weekly timetable classes',
        onRun: () => onJumpTab(AppTab.schedule),
      ),
      PaletteEntry(
        group: 'Navigation',
        title: 'Go to Courses',
        trailingMono: 'Ctrl+3',
        icon: Icons.school_rounded,
        searchBlob: 'courses grades attendance what-if',
        onRun: () => onJumpTab(AppTab.courses),
      ),
      PaletteEntry(
        group: 'Navigation',
        title: 'Go to Settings',
        trailingMono: 'Ctrl+4',
        icon: Icons.tune_rounded,
        searchBlob: 'settings theme moodle google alerts ai backup diagnostics',
        onRun: () => onJumpTab(AppTab.settings),
      ),
      if (onSwitchSemester != null)
        for (final sem in s.semesters)
          if (sem.id != s.viewingSemesterId)
            PaletteEntry(
              group: 'Semesters',
              title: 'Switch semester: ${sem.name}',
              subtitle: sem.isArchived ? 'Archived (read-only)' : (sem.isActive ? 'Active term' : 'Switch active term'),
              icon: sem.isArchived ? Icons.archive_outlined : Icons.calendar_month_outlined,
              searchBlob: 'switch semester term ${sem.name}',
              onRun: () => onSwitchSemester(sem.id),
            ),
      for (final mode in AppThemeMode.values)
        if (mode != s.themeMode)
          PaletteEntry(
            group: 'Appearance',
            title: 'Switch theme: ${mode.label}',
            icon: mode == AppThemeMode.solarDawn
                ? Icons.wb_sunny_outlined
                : Icons.nights_stay_outlined,
            searchBlob: 'theme appearance ${mode.label} dark light',
            onRun: () => onSetTheme(mode),
          ),
    ];

    final coursesById = <String, Course>{
      for (final crs in s.courses) crs.id: crs,
    };
    Course? lookupCourse(String? id) =>
        id == null ? null : (coursesById[id] ?? s.schedule.findCourse(id));

    for (final a in s.radarAssessments(now).take(24)) {
      final course = lookupCourse(a.courseId);
      final safeCode = (a.courseId != null && !a.courseId!.startsWith('course_')) ? a.courseId : null;
      final subject = course?.displayName ??
          (a.courseName?.trim().isNotEmpty == true ? a.courseName!.trim() : safeCode);
      entries.add(
        PaletteEntry(
          group: 'Assessments',
          title: a.title,
          subtitle: [
            if (subject != null) subject,
            a.type.label,
            if (a.room != null && a.room!.trim().isNotEmpty) formatRoomLabel(a.room),
          ].join(' · '),
          trailingMono: a.dateIso ?? kUnknownDisplay,
          icon: Icons.event_note_outlined,
          accentDot: parseHexColor(course?.colorHex ?? kDefaultCourseColorHex),
          searchBlob:
              '${a.title} ${a.courseId ?? ''} ${a.courseName ?? ''} ${course?.name ?? ''} ${a.room ?? ''} ${a.type.label}',
          onRun: () => onSelectAssessment(a),
        ),
      );
    }

    for (final course in s.courses) {
      entries.add(
        PaletteEntry(
          group: 'Courses',
          title: course.displayName,
          subtitle: [
            if (course.hasDisplayableCode) course.id,
            if (course.instructorName?.trim().isNotEmpty ?? false) course.instructorName!.trim(),
          ].join(' · '),
          icon: Icons.menu_book_outlined,
          accentDot: parseHexColor(course.colorHex),
          searchBlob:
              '${course.id} ${course.name} ${course.aliases.join(' ')} ${course.instructorName ?? ''}',
          onRun: () => onSelectCourse(course.id),
        ),
      );
    }

    for (final slot in s.slots.take(20)) {
      final course = lookupCourse(slot.courseId);
      final day = _dayShort[slot.dayIndex.clamp(0, 6)];
      final slotLabel = course?.displayName ?? (slot.courseId.startsWith('course_') ? 'Class' : slot.courseId);
      entries.add(
        PaletteEntry(
          group: 'Schedule Slots',
          title: '$slotLabel ($day ${slot.startTime})',
          subtitle: [slot.slotType ?? 'Class', formatRoomLabel(slot.room)].join(' · '),
          trailingMono: '${slot.startTime}–${slot.endTime}',
          icon: Icons.schedule_rounded,
          accentDot: parseHexColor(course?.colorHex ?? kDefaultCourseColorHex),
          searchBlob: '$day ${slot.startTime} ${slot.room ?? ''} ${course?.name ?? ''} ${slot.courseId}',
          onRun: () => onJumpTab(AppTab.schedule),
        ),
      );
    }

    return entries;
  }

  static List<PaletteEntry> filter(List<PaletteEntry> all, String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return all.take(12).toList();
    final tokens = q.split(_wsRe).where((t) => t.isNotEmpty).toList();
    return all
        .where((e) => tokens.every(e.searchTextLower.contains))
        .take(14)
        .toList();
  }
}
