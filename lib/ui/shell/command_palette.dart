import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import 'app_shell.dart';
import 'command_palette_entries.dart';
import 'command_palette_row.dart';

export 'command_palette_entries.dart';

/// Fast keyboard-driven desktop command & jump palette (`Ctrl+K` / `Cmd+K`, `UC-10.4`).
Future<void> showCommandPalette(
  BuildContext context, {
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
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close command palette',
    barrierColor: Theme.of(context).colorScheme.shadow.withValues(alpha: 0.42),
    transitionDuration: ObservatoryMotion.resolve(context, ObservatoryMotion.fast),
    pageBuilder: (_, __, ___) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 48),
        child: Align(
          alignment: Alignment.topCenter,
          child: Material(
            type: MaterialType.transparency,
            child: _CommandPaletteDialog(
              appState: appState,
              onJumpTab: onJumpTab,
              onSelectAssessment: onSelectAssessment,
              onSelectCourse: onSelectCourse,
              onSync: onSync,
              onImportTimetable: onImportTimetable,
              onSetTheme: onSetTheme,
              onAddAssessment: onAddAssessment,
              onAddCourse: onAddCourse,
              onJumpToday: onJumpToday,
              onSwitchSemester: onSwitchSemester,
            ),
          ),
        ),
      ),
    ),
    transitionBuilder: (ctx, anim, __, child) {
      if (ObservatoryMotion.isReduced(ctx)) return child;
      final curved = CurvedAnimation(
        parent: anim,
        curve: ObservatoryMotion.enterCurve,
        reverseCurve: ObservatoryMotion.exitCurve,
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.97, end: 1.0).animate(curved),
          alignment: Alignment.topCenter,
          child: child,
        ),
      );
    },
  );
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
    this.onAddAssessment,
    this.onAddCourse,
    this.onJumpToday,
    this.onSwitchSemester,
  });

  final AppState appState;
  final ValueChanged<AppTab> onJumpTab;
  final ValueChanged<Assessment> onSelectAssessment;
  final ValueChanged<String> onSelectCourse;
  final VoidCallback onSync;
  final VoidCallback onImportTimetable;
  final ValueChanged<AppThemeMode> onSetTheme;
  final VoidCallback? onAddAssessment;
  final VoidCallback? onAddCourse;
  final VoidCallback? onJumpToday;
  final ValueChanged<String>? onSwitchSemester;

  @override
  State<_CommandPaletteDialog> createState() => _CommandPaletteDialogState();
}

class _CommandPaletteDialogState extends State<_CommandPaletteDialog> {
  final _ctrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  late List<PaletteEntry> _allEntries;
  late List<PaletteEntry> _filteredItems;
  int _activeIndex = 0;

  @override
  void initState() {
    super.initState();
    _rebuildEntries();
  }

  @override
  void didUpdateWidget(covariant _CommandPaletteDialog oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.appState, widget.appState)) {
      _rebuildEntries();
    }
  }

  void _rebuildEntries() {
    _allEntries = CommandPaletteEntries.build(
      appState: widget.appState, onJumpTab: widget.onJumpTab,
      onSelectAssessment: widget.onSelectAssessment, onSelectCourse: widget.onSelectCourse,
      onSync: widget.onSync, onImportTimetable: widget.onImportTimetable, onSetTheme: widget.onSetTheme,
      onAddAssessment: widget.onAddAssessment, onAddCourse: widget.onAddCourse,
      onJumpToday: widget.onJumpToday, onSwitchSemester: widget.onSwitchSemester,
    );
    _filteredItems = CommandPaletteEntries.filter(_allEntries, _ctrl.text);
    if (_activeIndex >= _filteredItems.length) {
      _activeIndex = _filteredItems.isEmpty ? 0 : _filteredItems.length - 1;
    }
  }

  @override
  void dispose() { _ctrl.dispose(); _scrollCtrl.dispose(); super.dispose(); }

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
      _scrollCtrl.jumpTo((targetTop + approxRowHeight - viewHeight).clamp(0.0, maxScroll));
    }
  }

  void _runEntry(PaletteEntry entry) {
    if (entry.disabled) return;
    Navigator.of(context).pop();
    entry.onRun();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final shadow = Theme.of(context).colorScheme.shadow;
    final items = _filteredItems;
    if (_activeIndex >= items.length) {
      _activeIndex = items.isEmpty ? 0 : items.length - 1;
    }

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 560, maxHeight: 516),
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.arrowDown): () {
            if (items.isEmpty) return;
            setState(() => _activeIndex = (_activeIndex + 1) % items.length);
            _scrollActiveIntoView(items.length);
          },
          const SingleActivator(LogicalKeyboardKey.arrowUp): () {
            if (items.isEmpty) return;
            setState(() => _activeIndex = (_activeIndex - 1 + items.length) % items.length);
            _scrollActiveIntoView(items.length);
          },
          const SingleActivator(LogicalKeyboardKey.enter): () {
            if (items.isNotEmpty) _runEntry(items[_activeIndex]);
          },
          const SingleActivator(LogicalKeyboardKey.numpadEnter): () {
            if (items.isNotEmpty) _runEntry(items[_activeIndex]);
          },
          const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.of(context).pop(),
        },
        child: Container(
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: ObservatoryRadius.sheet,
            border: Border.all(color: c.hairlineStrong),
            boxShadow: [
              BoxShadow(
                color: shadow.withValues(alpha: 0.24),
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
                        onChanged: (value) => setState(() {
                          _filteredItems = CommandPaletteEntries.filter(_allEntries, value);
                          _activeIndex = 0;
                        }),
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
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                      decoration: BoxDecoration(
                        color: c.surfaceElevated,
                        borderRadius: ObservatoryRadius.chip,
                        border: Border.all(color: c.hairline),
                      ),
                      child: Text('Esc', style: ObservatoryType.mono(context, size: 10.5)),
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
                        itemBuilder: (ctx, i) => PaletteRowTile(
                          item: items[i],
                          selected: i == _activeIndex,
                          showGroup: i == 0 || items[i - 1].group != items[i].group,
                          firstGroup: i == 0,
                          onHover: () {
                            if (_activeIndex != i) setState(() => _activeIndex = i);
                          },
                          onTap: () => _runEntry(items[i]),
                        ),
                      ),
              ),
              Divider(height: 1, color: c.hairline),
              Container(
                color: c.rail,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Row(
                  children: [
                    Text('Up/Down navigate · Enter open · Esc close', style: ObservatoryType.mono(context, size: 10.5)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
