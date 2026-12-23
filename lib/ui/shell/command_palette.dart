import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import 'app_shell.dart';

/// Fast keyboard-driven desktop command & jump palette (`Ctrl+K` / `Cmd+K`).
Future<void> showCommandPalette(
  BuildContext context, {
  required AppState appState,
  required ValueChanged<AppTab> onJumpTab,
  required ValueChanged<Assessment> onSelectAssessment,
  required ValueChanged<String> onSelectCourse,
  required VoidCallback onSync,
  required VoidCallback onImportTimetable,
  required ValueChanged<AppThemeMode> onSetTheme,
}) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.42),
    builder: (_) => _CommandPaletteDialog(
      appState: appState,
      onJumpTab: onJumpTab,
      onSelectAssessment: onSelectAssessment,
      onSelectCourse: onSelectCourse,
      onSync: onSync,
      onImportTimetable: onImportTimetable,
      onSetTheme: onSetTheme,
    ),
  );
}

class _PaletteEntry {
  const _PaletteEntry({
    required this.group,
    required this.title,
    required this.icon,
    required this.onRun,
    this.subtitle,
    this.trailingMono,
    this.accentDot,
    this.searchBlob = '',
  });

  final String group;
  final String title;
  final String? subtitle;
  final String? trailingMono;
  final IconData icon;
  final Color? accentDot;
  final String searchBlob;
  final VoidCallback onRun;
}

class _CommandPaletteDialog extends StatefulWidget {
  const _CommandPaletteDialog({
    required this.appState,
    required this.onJumpTab,
    required this.onSelectAssessment,
    required this.onSelectCourse,
    required this.onSync,
    required this.onImportTimetable,
    required this.onSetTheme,
  });

  final AppState appState;
  final ValueChanged<AppTab> onJumpTab;
  final ValueChanged<Assessment> onSelectAssessment;
  final ValueChanged<String> onSelectCourse;
  final VoidCallback onSync;
  final VoidCallback onImportTimetable;
  final ValueChanged<AppThemeMode> onSetTheme;

  @override
  State<_CommandPaletteDialog> createState() => _CommandPaletteDialogState();
}

class _CommandPaletteDialogState extends State<_CommandPaletteDialog> {
  final _ctrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  int _activeIndex = 0;

  @override
  void dispose() {
    _ctrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _scrollActiveIntoView(int itemCount) {
    if (!_scrollCtrl.hasClients || itemCount <= 0) return;
    final maxScroll = _scrollCtrl.position.maxScrollExtent;
    if (maxScroll <= 0) return;
    const approxRowHeight = 52.0;
    final targetTop = _activeIndex * approxRowHeight;
    final viewTop = _scrollCtrl.offset;
    final viewHeight = _scrollCtrl.position.viewportDimension;
    if (targetTop < viewTop) {
      _scrollCtrl.jumpTo(targetTop.clamp(0.0, maxScroll));
    } else if (targetTop + approxRowHeight > viewTop + viewHeight) {
      _scrollCtrl.jumpTo(
        (targetTop + approxRowHeight - viewHeight).clamp(0.0, maxScroll),
      );
    }
  }

  List<_PaletteEntry> _buildEntries() {
    final s = widget.appState;
    final now = DateTime.now();
    final entries = <_PaletteEntry>[
      _PaletteEntry(
        group: 'Actions',
        title: 'Sync Moodle, Gmail & calendar feeds',
        subtitle: s.isSyncing ? 'Sync currently running' : 'Refresh all connected sources',
        trailingMono: 'Ctrl+R',
        icon: Icons.sync_rounded,
        searchBlob: 'sync refresh moodle gmail ics update',
        onRun: widget.onSync,
      ),
      _PaletteEntry(
        group: 'Actions',
        title: 'Import timetable screenshot',
        subtitle: 'Scan weekly classes locally via offline OCR or Vision AI',
        icon: Icons.auto_awesome_outlined,
        searchBlob: 'import timetable schedule screenshot ocr ai scan',
        onRun: widget.onImportTimetable,
      ),
      _PaletteEntry(
        group: 'Navigation',
        title: 'Go to Radar',
        trailingMono: 'Ctrl+1',
        icon: Icons.radar_rounded,
        searchBlob: 'radar home upcoming deadlines exams',
        onRun: () => widget.onJumpTab(AppTab.radar),
      ),
      _PaletteEntry(
        group: 'Navigation',
        title: 'Go to Schedule',
        trailingMono: 'Ctrl+2',
        icon: Icons.calendar_view_week_rounded,
        searchBlob: 'schedule calendar weekly timetable classes',
        onRun: () => widget.onJumpTab(AppTab.schedule),
      ),
      _PaletteEntry(
        group: 'Navigation',
        title: 'Go to Courses',
        trailingMono: 'Ctrl+3',
        icon: Icons.school_rounded,
        searchBlob: 'courses grades attendance what-if',
        onRun: () => widget.onJumpTab(AppTab.courses),
      ),
      _PaletteEntry(
        group: 'Navigation',
        title: 'Go to Settings',
        trailingMono: 'Ctrl+4',
        icon: Icons.tune_rounded,
        searchBlob: 'settings theme moodle google alerts ai',
        onRun: () => widget.onJumpTab(AppTab.settings),
      ),
      for (final mode in AppThemeMode.values)
        if (mode != s.themeMode)
          _PaletteEntry(
            group: 'Appearance',
            title: 'Switch theme to ${mode.label}',
            icon: mode == AppThemeMode.solarDawn
                ? Icons.wb_sunny_outlined
                : mode == AppThemeMode.obsidianNight
                    ? Icons.nights_stay_outlined
                    : Icons.auto_awesome_outlined,
            searchBlob: 'theme appearance ${mode.label} dark light',
            onRun: () => widget.onSetTheme(mode),
          ),
    ];

    for (final a in s.radarAssessments(now).take(24)) {
      final course = s.schedule.findCourse(a.courseId);
      final subject = (course != null && course.name.trim().isNotEmpty)
          ? course.name.trim()
          : (a.courseName?.trim().isNotEmpty ?? false)
              ? a.courseName!.trim()
              : a.courseId;
      entries.add(
        _PaletteEntry(
          group: 'Assessments',
          title: a.title,
          subtitle: [
            if (subject != null) subject,
            a.type.label,
            if (a.room != null) 'Room ${a.room}',
          ].join(' · '),
          trailingMono: a.dateIso ?? 'TBD',
          icon: Icons.event_note_outlined,
          accentDot: parseHexColor(course?.colorHex ?? kDefaultCourseColorHex),
          searchBlob:
              '${a.title} ${a.courseId ?? ''} ${a.courseName ?? ''} ${course?.name ?? ''} ${a.room ?? ''} ${a.type.label}',
          onRun: () => widget.onSelectAssessment(a),
        ),
      );
    }

    for (final course in s.courses) {
      entries.add(
        _PaletteEntry(
          group: 'Courses',
          title: course.name.trim().isNotEmpty ? course.name.trim() : course.id,
          subtitle: [
            course.id,
            if (course.instructorName != null &&
                course.instructorName!.trim().isNotEmpty)
              course.instructorName!.trim(),
          ].join(' · '),
          icon: Icons.menu_book_outlined,
          accentDot: parseHexColor(course.colorHex),
          searchBlob:
              '${course.id} ${course.name} ${course.aliases.join(' ')} ${course.instructorName ?? ''}',
          onRun: () => widget.onSelectCourse(course.id),
        ),
      );
    }

    return entries;
  }

  List<_PaletteEntry> _filtered(List<_PaletteEntry> all) {
    final q = _ctrl.text.trim().toLowerCase();
    if (q.isEmpty) return all.take(12).toList();
    final tokens = q.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
    return all
        .where((e) {
          final hay =
              '${e.title} ${e.subtitle ?? ''} ${e.group} ${e.searchBlob}'.toLowerCase();
          return tokens.every(hay.contains);
        })
        .take(14)
        .toList();
  }

  void _runEntry(_PaletteEntry entry) {
    Navigator.of(context).pop();
    entry.onRun();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final items = _filtered(_buildEntries());
    if (_activeIndex >= items.length) {
      _activeIndex = items.isEmpty ? 0 : items.length - 1;
    }

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 48),
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 480),
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.arrowDown): () {
              if (items.isEmpty) return;
              setState(() => _activeIndex = (_activeIndex + 1) % items.length);
              _scrollActiveIntoView(items.length);
            },
            const SingleActivator(LogicalKeyboardKey.arrowUp): () {
              if (items.isEmpty) return;
              setState(
                () => _activeIndex =
                    (_activeIndex - 1 + items.length) % items.length,
              );
              _scrollActiveIntoView(items.length);
            },
            const SingleActivator(LogicalKeyboardKey.enter): () {
              if (items.isNotEmpty) _runEntry(items[_activeIndex]);
            },
            const SingleActivator(LogicalKeyboardKey.numpadEnter): () {
              if (items.isNotEmpty) _runEntry(items[_activeIndex]);
            },
            const SingleActivator(LogicalKeyboardKey.escape): () =>
                Navigator.of(context).pop(),
          },
          child: Container(
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: c.hairlineStrong),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.24),
                  blurRadius: 28,
                  offset: const Offset(0, 14),
                ),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
                  child: Row(
                    children: [
                      Icon(Icons.search_rounded, size: 20, color: c.accent),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _ctrl,
                          autofocus: true,
                          onChanged: (_) => setState(() => _activeIndex = 0),
                          onSubmitted: (_) {
                            if (items.isNotEmpty) _runEntry(items[_activeIndex]);
                          },
                          style: TextStyle(fontSize: 14.5, color: c.ink),
                          decoration: InputDecoration(
                            hintText: 'Jump to course, assessment, or action…',
                            hintStyle: TextStyle(color: c.inkMuted),
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            filled: false,
                            isDense: true,
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: c.surfaceElevated,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: c.hairline),
                        ),
                        child: Text(
                          'Esc',
                          style: ObservatoryType.mono(context, size: 10.5),
                        ),
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: c.hairline),
                Flexible(
                  child: items.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.all(28),
                          child: Text(
                            'No matching courses, assessments, or actions.',
                            style: TextStyle(fontSize: 13.5, color: c.inkMuted),
                          ),
                        )
                      : ListView.builder(
                          controller: _scrollCtrl,
                          shrinkWrap: true,
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          itemCount: items.length,
                          itemBuilder: (ctx, i) {
                            final item = items[i];
                            final selected = i == _activeIndex;
                            final showGroup =
                                i == 0 || items[i - 1].group != item.group;
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (showGroup)
                                  Padding(
                                    padding: EdgeInsets.fromLTRB(
                                      16,
                                      i == 0 ? 4 : 10,
                                      16,
                                      4,
                                    ),
                                    child: Text(
                                      item.group,
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: c.inkMuted,
                                      ),
                                    ),
                                  ),
                                InkWell(
                                  onTap: () => _runEntry(item),
                                  onHover: (hovered) {
                                    if (hovered && _activeIndex != i) {
                                      setState(() => _activeIndex = i);
                                    }
                                  },
                                  child: Container(
                                    color: selected
                                        ? c.accentSoft
                                        : Colors.transparent,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 9,
                                    ),
                                    child: Row(
                                      children: [
                                        if (item.accentDot != null)
                                          Container(
                                            width: 8,
                                            height: 8,
                                            margin: const EdgeInsets.only(
                                              right: 11,
                                              left: 4,
                                            ),
                                            decoration: BoxDecoration(
                                              color: item.accentDot,
                                              shape: BoxShape.circle,
                                            ),
                                          )
                                        else
                                          Padding(
                                            padding: const EdgeInsets.only(
                                              right: 10,
                                            ),
                                            child: Icon(
                                              item.icon,
                                              size: 17,
                                              color: selected
                                                  ? c.accent
                                                  : c.inkMuted,
                                            ),
                                          ),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                item.title,
                                                style: TextStyle(
                                                  fontSize: 13.5,
                                                  fontWeight: selected
                                                      ? FontWeight.w600
                                                      : FontWeight.w500,
                                                  color: c.ink,
                                                ),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                              if (item.subtitle != null &&
                                                  item.subtitle!.isNotEmpty)
                                                Text(
                                                  item.subtitle!,
                                                  style: TextStyle(
                                                    fontSize: 11.5,
                                                    color: c.inkMuted,
                                                  ),
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                ),
                                            ],
                                          ),
                                        ),
                                        if (item.trailingMono != null) ...[
                                          const SizedBox(width: 10),
                                          Text(
                                            item.trailingMono!,
                                            style: ObservatoryType.mono(
                                              context,
                                              size: 11,
                                              color: selected
                                                  ? c.accent
                                                  : c.inkMuted,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                ),
                Divider(height: 1, color: c.hairline),
                Container(
                  color: c.rail,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      Text(
                        'Up/Down navigate · Enter open · Esc close',
                        style: ObservatoryType.mono(context, size: 10.5),
                      ),
                    ],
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
