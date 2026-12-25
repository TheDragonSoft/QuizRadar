import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../theme/tokens.dart';
import '../shared/observatory_ui.dart';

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
    final navHit = compact ? ObservatoryTouch.mobileMin : 38.0;
    final btnHeight = compact ? 42.0 : 38.0;

    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: 60),
      alignment: Alignment.centerLeft,
      padding: EdgeInsets.symmetric(horizontal: compact ? 14 : 22, vertical: 10),
      decoration: BoxDecoration(
        color: c.commandBar,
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
                    constraints: BoxConstraints(minWidth: navHit, minHeight: navHit),
                    padding: EdgeInsets.zero,
                    onPressed: onPrev,
                    icon: const Icon(Icons.chevron_left_rounded, size: 20),
                  ),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      minimumSize: Size(0, btnHeight),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: onToday,
                    child: const Text('Today'),
                  ),
                  IconButton(
                    tooltip: 'Next',
                    constraints: BoxConstraints(minWidth: navHit, minHeight: navHit),
                    padding: EdgeInsets.zero,
                    onPressed: onNext,
                    icon: const Icon(Icons.chevron_right_rounded, size: 20),
                  ),
                ],
              ),
              SegmentedButton<CalendarViewMode>(
                showSelectedIcon: false,
                style: ButtonStyle(
                  minimumSize: WidgetStatePropertyAll(Size(0, btnHeight)),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                segments: const [
                  ButtonSegment(value: CalendarViewMode.day, label: Text('Day')),
                  ButtonSegment(value: CalendarViewMode.threeDay, label: Text('3-Day')),
                  ButtonSegment(value: CalendarViewMode.week, label: Text('Week')),
                ],
                selected: {viewMode},
                onSelectionChanged: (s) => onViewModeChanged(s.first),
              ),
              if (!isReadOnly)
                ObservatoryPopupMenuButton<String>(
                  tooltip: 'Add to schedule',
                  onSelected: (v) {
                    switch (v) {
                      case 'slot': onAddSlot();
                      case 'extra': onAddExtraSession();
                      case 'event': onAddPersonalEvent();
                      case 'import': onImportTimetable();
                    }
                  },
                  actions: const [
                    ObservatoryMenuAction(
                      value: 'slot',
                      label: 'Add recurring class slot',
                      icon: Icons.repeat_rounded,
                    ),
                    ObservatoryMenuAction(
                      value: 'extra',
                      label: 'Add one-off extra session',
                      icon: Icons.event_available_rounded,
                    ),
                    ObservatoryMenuAction(
                      value: 'event',
                      label: 'Add personal event',
                      icon: Icons.event_note_rounded,
                    ),
                    ObservatoryMenuAction(
                      value: 'import',
                      label: 'Import timetable screenshot',
                      icon: Icons.document_scanner_rounded,
                      dividerBefore: true,
                    ),
                  ],
                  child: ObservatoryPressScale(
                    child: Container(
                      height: 38,
                      padding: const EdgeInsets.symmetric(horizontal: 15),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.primary,
                        borderRadius: ObservatoryRadius.pill,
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
                ),
            ],
          ),
        ],
      ),
    );
  }
}
