import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../core/plan/day_agenda_builder.dart';
import '../../core/plan/event_time_classifier.dart';
import '../../core/plan/schedule_resolver.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../shared/observatory_ui.dart';
import '../shell/mobile_chrome.dart';
import 'mobile_schedule_cards.dart';
import 'mobile_schedule_parts.dart';
import 'schedule_unscheduled_shelf.dart';

/// Mobile Schedule view topped with the Observatory sky canopy, 7-day strip,
/// Grid toggle, grouped `All-day & deadlines`, chronological `Timeline`, and
/// collapsible `Unscheduled (N)` shelf.
class MobileScheduleView extends StatelessWidget {
  const MobileScheduleView({
    super.key,
    required this.appState, required this.selectedDate, required this.weekDays,
    required this.weekParity, required this.isReadOnly,
    required this.onSelectDate, required this.onStepWeek, required this.onJumpToday,
    required this.onTapSession, required this.onTapAssessment, required this.onSetDate,
    required this.onTapCustomEvent, required this.onImportTimetable, required this.onAddSlot,
    required this.onSync, required this.onSwitchToGrid,
    this.showNoClassesBanner = false, this.onDismissNoClassesBanner,
  });

  final AppState appState;
  final DateTime selectedDate;
  final List<DateTime> weekDays;
  final WeekParity weekParity;
  final bool isReadOnly, showNoClassesBanner;
  final VoidCallback? onDismissNoClassesBanner;
  final ValueChanged<DateTime> onSelectDate;
  final ValueChanged<int> onStepWeek;
  final VoidCallback onJumpToday, onImportTimetable, onAddSlot, onSync, onSwitchToGrid;
  final ValueChanged<ResolvedClassSession> onTapSession;
  final ValueChanged<Assessment> onTapAssessment, onSetDate;
  final ValueChanged<CustomCalendarEvent> onTapCustomEvent;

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
      date: selectedDate, courses: appState.courses, slots: appState.slots,
      exceptions: appState.scheduleExceptions, semester: sem,
    );
    final coursesById = <String, Course>{
      for (final crs in appState.courses) crs.id: crs,
    };
    var activeCount = 0;
    final assessByDate = <String, List<Assessment>>{};
    final undated = <Assessment>[];
    for (final a in appState.assessments) {
      if (a.effectiveLifecycleState == AssessmentLifecycleState.dismissed) continue;
      activeCount++;
      if (classifyAssessmentTime(a) == EventTimeKind.undated) {
        undated.add(a);
      } else {
        final iso = a.dateIso?.trim();
        if (iso != null && iso.isNotEmpty) {
          (assessByDate[iso] ??= <Assessment>[]).add(a);
        }
      }
    }
    final eventsByDate = <String, List<CustomCalendarEvent>>{};
    for (final e in appState.customEvents) {
      final iso = e.dateIso.trim();
      if (iso.isNotEmpty) {
        (eventsByDate[iso] ??= <CustomCalendarEvent>[]).add(e);
      }
    }
    final dayAssessments = assessByDate[selectedIso] ?? const <Assessment>[];
    final events = eventsByDate[selectedIso] ?? const <CustomCalendarEvent>[];
    final agenda = buildDayAgenda(sessions: sessions, assessments: dayAssessments, customEvents: events);
    final totalItems = agenda.totalCount;
    final dayHeading = '${_dayFull[selectedDate.weekday - 1]}, ${_months[selectedDate.month - 1]} ${selectedDate.day}';
    final parityLabel = weekParity == WeekParity.weekA ? 'Week A' : 'Week B';
    final isCompletelyEmpty = appState.slots.isEmpty &&
        appState.customEvents.isEmpty &&
        appState.scheduleExceptions.isEmpty &&
        activeCount == 0;

    Course? lookupCourse(String? id) =>
        id == null ? null : (coursesById[id] ?? appState.schedule.findCourse(id));

    Widget buildAgendaCard(DayAgendaItem item) => switch (item) {
      DayAgendaSession(:final session) => MobileSessionCard(session: session, onTap: () => onTapSession(session)),
      DayAgendaAssessment(:final assessment) => () {
        final course = lookupCourse(assessment.courseId);
        return MobileScheduleExamCard(
          assessment: assessment,
          courseName: course?.displayName ?? assessment.courseName ?? assessment.type.label,
          courseColor: parseHexColor(course?.colorHex ?? kDefaultCourseColorHex),
          onTap: () => onTapAssessment(assessment),
        );
      }(),
      DayAgendaCustomEvent(:final event) => MobileCustomEventCard(event: event, onTap: () => onTapCustomEvent(event)),
    };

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
              Row(children: [
                const Expanded(
                  child: Text('Schedule', maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: -0.5, color: Colors.white)),
                ),
                IconButton(
                  tooltip: 'Week grid', padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                  onPressed: onSwitchToGrid,
                  icon: const Icon(Icons.calendar_view_week_rounded, color: Colors.white, size: 20),
                ),
                IconButton(
                  tooltip: 'Previous week', padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                  onPressed: () => onStepWeek(-1),
                  icon: const Icon(Icons.chevron_left_rounded, color: Colors.white, size: 20),
                ),
                Semantics(
                  button: true,
                  label: '$parityLabel, jump to today',
                  child: Tooltip(
                    message: 'Jump to today',
                    child: InkWell(
                      onTap: onJumpToday,
                      borderRadius: ObservatoryRadius.pill,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: ObservatoryTouch.mobileMin),
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              color: isDark ? ObservatorySkyTokens.glassPillDark : ObservatorySkyTokens.glassFillDawn.withValues(alpha: 0.45),
                              borderRadius: ObservatoryRadius.pill,
                              border: Border.all(color: Colors.white.withValues(alpha: 0.24)),
                            ),
                            child: Text(parityLabel, style: ObservatoryType.mono(context, size: 11.5, weight: FontWeight.w700, color: Colors.white)),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Next week', padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                  onPressed: () => onStepWeek(1),
                  icon: const Icon(Icons.chevron_right_rounded, color: Colors.white, size: 20),
                ),
              ]),
              const SizedBox(height: 10),
              Row(children: [
                for (var i = 0; i < weekDays.length; i++) ...[
                  Expanded(
                    child: Builder(
                      builder: (_) {
                        final dayIso = ScheduleResolver.formatDateIso(weekDays[i]);
                        return MobileScheduleDayPill(
                          date: weekDays[i], label: _dayShort[weekDays[i].weekday - 1],
                          active: dayIso == selectedIso,
                          hasClass: ScheduleResolver.resolveForDate(
                            date: weekDays[i], courses: appState.courses, slots: appState.slots,
                            exceptions: appState.scheduleExceptions, semester: sem,
                          ).isNotEmpty,
                          hasExam: assessByDate[dayIso]?.isNotEmpty ?? false,
                          hasEvent: eventsByDate[dayIso]?.isNotEmpty ?? false,
                          onTap: () { observatoryHaptic(); onSelectDate(weekDays[i]); },
                        );
                      },
                    ),
                  ),
                  if (i < weekDays.length - 1) const SizedBox(width: 5),
                ],
              ]),
            ],
          ),
        ),
        if (showNoClassesBanner && !isCompletelyEmpty && !isReadOnly)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
            child: ScheduleNoClassesBanner(compact: true, onImport: onImportTimetable, onDismiss: onDismissNoClassesBanner),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
          child: Row(children: [
            Expanded(child: Text(dayHeading, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: c.ink))),
            Text('$totalItems ${totalItems == 1 ? 'item' : 'items'}', style: ObservatoryType.mono(context, size: 11.5, color: c.inkMuted)),
          ]),
        ),
        if (isCompletelyEmpty && appState.isSyncing)
          const Padding(padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8), child: ScheduleTimelineSkeleton())
        else
          AnimatedSwitcher(
            duration: ObservatoryMotion.resolve(context, ObservatoryMotion.fast),
            switchInCurve: ObservatoryMotion.enterCurve,
            switchOutCurve: ObservatoryMotion.exitCurve,
            child: isCompletelyEmpty
                ? Padding(
                    key: const ValueKey('empty-timetable'),
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    child: MobileScheduleEmptyCard(
                      title: 'No weekly classes yet',
                      body: 'Import a screenshot of your university timetable or add your first class slot.',
                      isReadOnly: isReadOnly, onImport: onImportTimetable, onAddSlot: onAddSlot,
                    ),
                  )
                : agenda.isEmpty
                    ? Padding(
                        key: ValueKey('empty-$selectedIso'),
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        child: MobileScheduleEmptyCard(
                          title: 'Clear day',
                          body: 'No classes, exams, or personal events scheduled for $dayHeading.',
                          isReadOnly: isReadOnly, onImport: onImportTimetable, onAddSlot: onAddSlot,
                        ),
                      )
                    : Padding(
                        key: ValueKey(selectedIso),
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (agenda.allDayAndDeadlines.isNotEmpty) ...[
                              _SectionLabel('All-day & deadlines', count: agenda.allDayAndDeadlines.length),
                              const SizedBox(height: 8),
                              for (final item in agenda.allDayAndDeadlines)
                                Padding(padding: const EdgeInsets.only(bottom: 10), child: buildAgendaCard(item)),
                            ],
                            if (agenda.timedItems.isNotEmpty) ...[
                              if (agenda.allDayAndDeadlines.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                _SectionLabel('Timeline', count: agenda.timedItems.length),
                                const SizedBox(height: 8),
                              ],
                              for (final item in agenda.timedItems)
                                Padding(padding: const EdgeInsets.only(bottom: 10), child: buildAgendaCard(item)),
                            ],
                          ],
                        ),
                      ),
          ),
        if (undated.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: ScheduleUnscheduledShelf(
              assessments: undated, schedule: appState.schedule, isReadOnly: isReadOnly,
              onSelectAssessment: onTapAssessment, onSetDate: onSetDate,
            ),
          ),
      ],
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.title, {required this.count});
  final String title;
  final int count;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return Row(children: [
      Text(title, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: c.inkMuted)),
      const SizedBox(width: 6),
      Text('$count', style: ObservatoryType.mono(context, size: 11.5, color: c.inkMuted)),
    ]);
  }
}
