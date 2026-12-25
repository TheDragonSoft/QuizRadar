import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../theme/tokens.dart';

/// Schedule header bar with adaptive view mode, week navigation, Week A/B
/// parity badge, and `+ Add` actions (`UC-03.2`).
class ScheduleToolbar extends StatelessWidget {
  const ScheduleToolbar({
    super.key,
    required this.rangeTitle,
    required this.viewMode,
    required this.weekParity,
    required this.usesIsoParity,
    required this.isReadOnly,
    required this.onPrev,
    required this.onToday,
    required this.onNext,
    required this.onViewModeChanged,
    required this.onAddSlot,
    required this.onAddExtraSession,
    required this.onAddPersonalEvent,
    required this.onImportTimetable,
  });

  final String rangeTitle;
  final CalendarViewMode viewMode;
  final WeekParity weekParity;
  final bool usesIsoParity;
  final bool isReadOnly;
  final VoidCallback onPrev, onToday, onNext;
  final ValueChanged<CalendarViewMode> onViewModeChanged;
  final VoidCallback onAddSlot, onAddExtraSession, onAddPersonalEvent, onImportTimetable;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final compact = MediaQuery.sizeOf(context).width < 680;

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final barBg = isDark ? const Color(0xFF03050A) : c.rail;

    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(compact ? 14 : 22, 10, compact ? 14 : 22, 10),
      decoration: BoxDecoration(
        color: barBg,
        border: Border(bottom: BorderSide(color: c.hairline)),
      ),
      child: Wrap(
        spacing: 10,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: WrapAlignment.spaceBetween,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(rangeTitle, style: ObservatoryType.display(context, size: compact ? 19 : 22)),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: c.accentSoft,
                  borderRadius: ObservatoryRadius.chip,
                ),
                child: Text(
                  usesIsoParity ? '${weekParity.label} · ISO' : weekParity.label,
                  style: ObservatoryType.mono(context, size: 11, weight: FontWeight.w600, color: c.accent),
                ),
              ),
            ],
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Previous',
                    constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                    onPressed: onPrev,
                    icon: const Icon(Icons.chevron_left_rounded, size: 20),
                  ),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(minimumSize: const Size(0, 42)),
                    onPressed: onToday,
                    child: const Text('Today'),
                  ),
                  IconButton(
                    tooltip: 'Next',
                    constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                    onPressed: onNext,
                    icon: const Icon(Icons.chevron_right_rounded, size: 20),
                  ),
                ],
              ),
              SegmentedButton<CalendarViewMode>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: CalendarViewMode.day, label: Text('Day')),
                  ButtonSegment(value: CalendarViewMode.threeDay, label: Text('3-Day')),
                  ButtonSegment(value: CalendarViewMode.week, label: Text('Week')),
                ],
                selected: {viewMode},
                onSelectionChanged: (s) => onViewModeChanged(s.first),
              ),
              if (!isReadOnly)
                PopupMenuButton<String>(
                  tooltip: 'Add to schedule',
                  onSelected: (v) {
                    switch (v) {
                      case 'slot': onAddSlot();
                      case 'extra': onAddExtraSession();
                      case 'event': onAddPersonalEvent();
                      case 'import': onImportTimetable();
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'slot', child: Text('Add recurring class slot')),
                    PopupMenuItem(value: 'extra', child: Text('Add one-off extra session')),
                    PopupMenuItem(value: 'event', child: Text('Add personal event')),
                    PopupMenuDivider(),
                    PopupMenuItem(value: 'import', child: Text('Import timetable screenshot')),
                  ],
                  child: Container(
                    height: 38,
                    padding: const EdgeInsets.symmetric(horizontal: 15),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.primary,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.add_rounded, size: 18, color: Theme.of(context).colorScheme.onPrimary),
                        const SizedBox(width: 6),
                        Text(
                          'Add',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: Theme.of(context).colorScheme.onPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
