import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../core/plan/schedule_resolver.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../shared/observatory_ui.dart';
import '../shell/mobile_chrome.dart';
import 'mobile_schedule_cards.dart';
import 'mobile_schedule_parts.dart';

/// Concept 3 mobile Schedule screen topped with Concept 1's constellation sky canopy.
/// Features a 7-day pill strip with activity dots and crisp pure-surface timeline
/// cards (zero muddy dark background wash) for classes, timed exams, and personal events.
class MobileScheduleView extends StatelessWidget {
  const MobileScheduleView({
    super.key,
    required this.appState,
    required this.selectedDate,
    required this.weekDays,
    required this.weekParity,
    required this.isReadOnly,
    required this.onSelectDate,
    required this.onStepWeek,
    required this.onJumpToday,
    required this.onTapSession,
    required this.onTapAssessment,
    required this.onTapCustomEvent,
    required this.onImportTimetable,
    required this.onAddSlot,
    required this.onSync,
    required this.onSwitchToGrid,
  });

  final AppState appState;
  final DateTime selectedDate;
  final List<DateTime> weekDays;
  final WeekParity weekParity;
  final bool isReadOnly;
  final ValueChanged<DateTime> onSelectDate;
  final ValueChanged<int> onStepWeek;
  final VoidCallback onJumpToday;
  final ValueChanged<ResolvedClassSession> onTapSession;
  final ValueChanged<Assessment> onTapAssessment;
  final ValueChanged<CustomCalendarEvent> onTapCustomEvent;
  final VoidCallback onImportTimetable;
  final VoidCallback onAddSlot;
  final VoidCallback onSync;
  final VoidCallback onSwitchToGrid;

  static const _dayShort = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  static const _dayFull = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sem = appState.viewingSemester;
    final selectedIso = ScheduleResolver.formatDateIso(selectedDate);
    final sessions = ScheduleResolver.resolveForDate(
      date: selectedDate,
      courses: appState.courses,
      slots: appState.slots,
      exceptions: appState.scheduleExceptions,
      semester: sem,
    );
    final assessments = appState.assessments
        .where((a) => a.dateIso == selectedIso && a.effectiveLifecycleState != AssessmentLifecycleState.dismissed)
        .toList();
    final events = appState.customEvents.where((e) => e.dateIso == selectedIso).toList();
    final totalItems = sessions.length + assessments.length + events.length;

    final dayHeading =
        '${_dayFull[selectedDate.weekday - 1]}, ${_months[selectedDate.month - 1]} ${selectedDate.day}';
    final parityLabel = weekParity == WeekParity.weekA ? 'Week A' : 'Week B';
    final isEmptyTimetable =
        appState.slots.isEmpty && appState.customEvents.isEmpty && appState.assessments.isEmpty;

    return ListView(
      padding: const EdgeInsets.only(bottom: 104),
      children: [
        MobileStarryTopBar(
          themeMode: appState.themeMode,
          semesterName: sem?.name ?? kDefaultSemesterName,
          isSyncing: appState.isSyncing,
          showSync: !isReadOnly && (appState.moodleConnected || appState.gmailConnected || appState.icsFeedUrls.isNotEmpty),
          onSync: onSync,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Schedule',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.5,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Previous week',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                    onPressed: () => onStepWeek(-1),
                    icon: const Icon(Icons.chevron_left_rounded, color: Colors.white, size: 20),
                  ),
                  InkWell(
                    onTap: onJumpToday,
                    borderRadius: ObservatoryRadius.pill,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: isDark
                            ? ObservatorySkyTokens.glassPillDark
                            : ObservatorySkyTokens.glassFillDawn.withValues(alpha: 0.45),
                        borderRadius: ObservatoryRadius.pill,
                        border: Border.all(color: Colors.white.withValues(alpha: 0.24)),
                      ),
                      child: Text(
                        parityLabel,
                        style: ObservatoryType.mono(context, size: 11.5, weight: FontWeight.w700, color: Colors.white),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Next week',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                    onPressed: () => onStepWeek(1),
                    icon: const Icon(Icons.chevron_right_rounded, color: Colors.white, size: 20),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  for (var i = 0; i < weekDays.length; i++) ...[
                    Expanded(
                      child: MobileScheduleDayPill(
                        date: weekDays[i],
                        label: _dayShort[weekDays[i].weekday - 1],
                        active: ScheduleResolver.formatDateIso(weekDays[i]) == selectedIso,
                        hasClass: ScheduleResolver.resolveForDate(
                          date: weekDays[i],
                          courses: appState.courses,
                          slots: appState.slots,
                          exceptions: appState.scheduleExceptions,
                          semester: sem,
                        ).isNotEmpty,
                        hasExam: appState.assessments.any((a) =>
                            a.dateIso == ScheduleResolver.formatDateIso(weekDays[i]) &&
                            a.effectiveLifecycleState != AssessmentLifecycleState.dismissed),
                        hasEvent: appState.customEvents.any(
                          (e) => e.dateIso == ScheduleResolver.formatDateIso(weekDays[i]),
                        ),
                        onTap: () { observatoryHaptic(); onSelectDate(weekDays[i]); },
                      ),
                    ),
                    if (i < weekDays.length - 1) const SizedBox(width: 5),
                  ],
                ],
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  dayHeading,
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: c.ink),
                ),
              ),
              Text(
                '$totalItems ${totalItems == 1 ? 'item' : 'items'}',
                style: ObservatoryType.mono(context, size: 11.5, color: c.inkMuted),
              ),
            ],
          ),
        ),
        if (isEmptyTimetable && appState.isSyncing)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: ScheduleTimelineSkeleton(),
          )
        else
          AnimatedSwitcher(
            duration: ObservatoryMotion.resolve(context, ObservatoryMotion.fast),
            switchInCurve: ObservatoryMotion.enterCurve,
            switchOutCurve: ObservatoryMotion.exitCurve,
            child: isEmptyTimetable
                ? Padding(
                    key: const ValueKey('empty-timetable'),
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    child: MobileScheduleEmptyCard(
                      title: 'No weekly classes yet',
                      body: 'Import a screenshot of your university timetable or add your first class slot.',
                      isReadOnly: isReadOnly,
                      onImport: onImportTimetable,
                      onAddSlot: onAddSlot,
                    ),
                  )
                : totalItems == 0
                    ? Padding(
                        key: ValueKey('empty-$selectedIso'),
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        child: MobileScheduleEmptyCard(
                          title: 'Clear day',
                          body: 'No classes, exams, or personal events scheduled for $dayHeading.',
                          isReadOnly: isReadOnly,
                          onImport: onImportTimetable,
                          onAddSlot: onAddSlot,
                        ),
                      )
                    : Padding(
                        key: ValueKey(selectedIso),
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Column(
                          children: [
                            for (final s in sessions)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: MobileSessionCard(session: s, onTap: () => onTapSession(s)),
                              ),
                            for (final a in assessments)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: MobileScheduleExamCard(
                                  assessment: a,
                                  courseName: appState.schedule.findCourse(a.courseId)?.displayName ?? a.courseName ?? a.type.label,
                                  onTap: () => onTapAssessment(a),
                                ),
                              ),
                            for (final e in events)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: MobileCustomEventCard(event: e, onTap: () => onTapCustomEvent(e)),
                              ),
                          ],
                        ),
                      ),
          ),
      ],
    );
  }
}
