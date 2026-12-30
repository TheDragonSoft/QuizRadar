import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../core/plan/schedule_resolver.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../shared/observatory_ui.dart';
import 'mobile_schedule_parts.dart';

/// Crisp `Timeline | Grid` pill toggle (`>= 48dp` touch height) shared across
/// Mobile Schedule Timeline mode and Mobile Week Grid mode.
class MobileScheduleViewToggle extends StatelessWidget {
  const MobileScheduleViewToggle({
    super.key, required this.isGrid, required this.themeMode, required this.onChanged,
  });

  final bool isGrid;
  final AppThemeMode themeMode;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final fg = ObservatorySkyTokens.headerForeground(themeMode);
    final pillBg = ObservatorySkyTokens.headerPillFill(themeMode);
    final pillBorder = ObservatorySkyTokens.headerPillBorder(themeMode);
    final onAccent = Theme.of(context).colorScheme.onPrimary;

    Widget segment(String label, bool selected, String tooltip, VoidCallback onTap) => Semantics(
      selected: selected, button: true, label: tooltip,
      child: Tooltip(
        message: tooltip,
        child: InkWell(
          borderRadius: ObservatoryRadius.pill,
          onTap: () { if (!selected) { ObservatoryHaptics.selection(); onTap(); } },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: ObservatoryTouch.mobileMin),
            child: Center(
              child: AnimatedContainer(
                duration: ObservatoryMotion.resolve(context, ObservatoryMotion.fast),
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                decoration: BoxDecoration(
                  color: selected ? c.accent : Colors.transparent,
                  borderRadius: ObservatoryRadius.pill,
                ),
                child: Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: selected ? onAccent : fg)),
              ),
            ),
          ),
        ),
      ),
    );

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      decoration: BoxDecoration(color: pillBg, borderRadius: ObservatoryRadius.pill, border: Border.all(color: pillBorder)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        segment('Timeline', !isGrid, 'Day timeline', () => onChanged(false)),
        segment('Grid', isGrid, 'Week grid', () => onChanged(true)),
      ]),
    );
  }
}

/// Interactive week navigation bar + 7-day strip for Mobile Schedule.
class MobileScheduleWeekStrip extends StatelessWidget {
  const MobileScheduleWeekStrip({
    super.key, required this.appState, required this.weekDays,
    required this.selectedIso, required this.todayIso, required this.isToday,
    required this.parityLabel, required this.activeAssessments, required this.showSkeleton,
    required this.onSelectDate, required this.onStepWeek, required this.onJumpToday,
  });

  static const _dayShort = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  final AppState appState;
  final List<DateTime> weekDays;
  final String selectedIso, todayIso, parityLabel;
  final bool isToday, showSkeleton;
  final List<Assessment> activeAssessments;
  final ValueChanged<DateTime> onSelectDate;
  final ValueChanged<int> onStepWeek;
  final VoidCallback onJumpToday;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final sem = appState.viewingSemester;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          IconButton(
            tooltip: 'Previous week',
            constraints: const BoxConstraints(minWidth: ObservatoryTouch.mobileMin, minHeight: ObservatoryTouch.mobileMin),
            onPressed: () { ObservatoryHaptics.selection(); onStepWeek(-1); },
            icon: Icon(Icons.chevron_left_rounded, color: c.ink, size: 22),
          ),
          Expanded(
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(color: c.surfaceElevated, borderRadius: ObservatoryRadius.pill, border: Border.all(color: c.hairline)),
                child: Text(parityLabel, style: ObservatoryType.mono(context, size: 11.5, weight: FontWeight.w700, color: c.ink)),
              ),
              if (!isToday) ...[
                const SizedBox(width: 8),
                Semantics(
                  button: true, label: 'Jump to today',
                  child: InkWell(
                    borderRadius: ObservatoryRadius.pill,
                    onTap: () { ObservatoryHaptics.selection(); onJumpToday(); },
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: ObservatoryTouch.mobileMin),
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                          decoration: BoxDecoration(color: c.accentSoft, borderRadius: ObservatoryRadius.pill, border: Border.all(color: c.accent.withValues(alpha: 0.45))),
                          child: Text('Today', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.accent)),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ]),
          ),
          IconButton(
            tooltip: 'Next week',
            constraints: const BoxConstraints(minWidth: ObservatoryTouch.mobileMin, minHeight: ObservatoryTouch.mobileMin),
            onPressed: () { ObservatoryHaptics.selection(); onStepWeek(1); },
            icon: Icon(Icons.chevron_right_rounded, color: c.ink, size: 22),
          ),
        ]),
        const SizedBox(height: 4),
        if (showSkeleton)
          const Padding(padding: EdgeInsets.symmetric(horizontal: 4), child: MobileScheduleStripSkeleton())
        else
          GestureDetector(
            behavior: HitTestBehavior.translucent,
            onHorizontalDragEnd: (details) {
              final vx = details.primaryVelocity ?? 0;
              if (vx.abs() < 260) return;
              ObservatoryHaptics.selection();
              onStepWeek(vx < 0 ? 1 : -1);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(children: [
                for (var i = 0; i < weekDays.length; i++) ...[
                  Expanded(
                    child: MobileScheduleDayPill(
                      date: weekDays[i], label: _dayShort[weekDays[i].weekday - 1],
                      active: ScheduleResolver.formatDateIso(weekDays[i]) == selectedIso,
                      isToday: ScheduleResolver.formatDateIso(weekDays[i]) == todayIso,
                      hasClass: ScheduleResolver.resolveForDate(
                        date: weekDays[i], courses: appState.courses, slots: appState.slots,
                        exceptions: appState.scheduleExceptions, semester: sem,
                      ).isNotEmpty,
                      hasExam: activeAssessments.any((a) => a.dateIso == ScheduleResolver.formatDateIso(weekDays[i])),
                      hasEvent: appState.customEvents.any((e) => e.dateIso == ScheduleResolver.formatDateIso(weekDays[i])),
                      onTap: () { ObservatoryHaptics.selection(); onSelectDate(weekDays[i]); },
                    ),
                  ),
                  if (i < weekDays.length - 1) const SizedBox(width: 5),
                ],
              ]),
            ),
          ),
      ]),
    );
  }
}

/// Cohesive compact mobile header bar when viewing Week Grid (`< 600px`).
class MobileGridHeaderBar extends StatelessWidget {
  const MobileGridHeaderBar({
    super.key, required this.themeMode, required this.rangeTitle, required this.weekParity,
    required this.onReturnToTimeline, required this.onPrev, required this.onToday, required this.onNext,
  });

  final AppThemeMode themeMode;
  final String rangeTitle;
  final WeekParity weekParity;
  final VoidCallback onReturnToTimeline, onPrev, onToday, onNext;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final topPad = MediaQuery.paddingOf(context).top;
    return Container(
      padding: EdgeInsets.fromLTRB(14, topPad + 8, 12, 8),
      decoration: BoxDecoration(color: c.commandBar, border: Border(bottom: BorderSide(color: c.hairline))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(rangeTitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: ObservatoryType.display(context, size: 17)),
              Text(weekParity == WeekParity.weekA ? 'Week A' : 'Week B',
                style: ObservatoryType.mono(context, size: 11, color: c.accent, weight: FontWeight.w700)),
            ]),
          ),
          MobileScheduleViewToggle(isGrid: true, themeMode: themeMode, onChanged: (g) { if (!g) onReturnToTimeline(); }),
        ]),
        const SizedBox(height: 4),
        Row(children: [
          IconButton(
            tooltip: 'Previous',
            constraints: const BoxConstraints(minWidth: ObservatoryTouch.mobileMin, minHeight: ObservatoryTouch.mobileMin),
            onPressed: onPrev, icon: const Icon(Icons.chevron_left_rounded, size: 22),
          ),
          Expanded(
            child: Center(
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(minimumSize: const Size(84, ObservatoryTouch.mobileMin)),
                onPressed: onToday, child: const Text('Today'),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Next',
            constraints: const BoxConstraints(minWidth: ObservatoryTouch.mobileMin, minHeight: ObservatoryTouch.mobileMin),
            onPressed: onNext, icon: const Icon(Icons.chevron_right_rounded, size: 22),
          ),
        ]),
      ]),
    );
  }
}
