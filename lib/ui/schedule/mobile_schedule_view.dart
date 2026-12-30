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
import 'mobile_schedule_header_bar.dart';
import 'mobile_schedule_parts.dart';
import 'mobile_schedule_timeline.dart';
import 'schedule_unscheduled_shelf.dart';

/// Mobile Schedule view topped with a collapsing celestial sky sliver header,
/// interactive 7-day strip, `Timeline | Grid` toggle, grouped `All-day & deadlines`,
/// astronomical meridian `MobileScheduleTimeline`, and `Unscheduled` shelf.
class MobileScheduleView extends StatefulWidget {
  const MobileScheduleView({
    super.key,
    required this.appState, required this.selectedDate, required this.weekDays,
    required this.weekParity, required this.isReadOnly,
    required this.onSelectDate, required this.onStepWeek, required this.onJumpToday,
    required this.onTapSession, required this.onTapAssessment, required this.onSetDate,
    required this.onTapCustomEvent, required this.onImportTimetable, required this.onAddSlot,
    required this.onSync, required this.onSwitchToGrid,
    this.scrollController, this.onRefresh,
    this.showNoClassesBanner = false, this.onDismissNoClassesBanner, this.nowOverride,
  });

  final AppState appState;
  final DateTime selectedDate;
  final List<DateTime> weekDays;
  final WeekParity weekParity;
  final bool isReadOnly, showNoClassesBanner;
  final ScrollController? scrollController;
  final Future<void> Function()? onRefresh;
  final VoidCallback? onDismissNoClassesBanner;
  final ValueChanged<DateTime> onSelectDate;
  final ValueChanged<int> onStepWeek;
  final VoidCallback onJumpToday, onImportTimetable, onAddSlot, onSync, onSwitchToGrid;
  final ValueChanged<ResolvedClassSession> onTapSession;
  final ValueChanged<Assessment> onTapAssessment, onSetDate;
  final ValueChanged<CustomCalendarEvent> onTapCustomEvent;
  final DateTime? nowOverride;

  @override
  State<MobileScheduleView> createState() => _MobileScheduleViewState();
}

class _MobileScheduleViewState extends State<MobileScheduleView> {
  static const _dayFull = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  int _slideDir = 1;

  @override
  void didUpdateWidget(covariant MobileScheduleView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (ScheduleResolver.formatDateIso(oldWidget.selectedDate) !=
        ScheduleResolver.formatDateIso(widget.selectedDate)) {
      _slideDir = widget.selectedDate.isBefore(oldWidget.selectedDate) ? -1 : 1;
    }
  }

  Future<void> _handleRefresh() async {
    ObservatoryHaptics.detent();
    if (widget.onRefresh != null) {
      await widget.onRefresh!();
    } else if (!widget.isReadOnly) {
      widget.onSync();
    }
  }

  Widget _buildAllDayCard(DayAgendaItem item, int index) {
    final card = switch (item) {
      DayAgendaSession(:final session) => MobileSessionCard(session: session, onTap: () => widget.onTapSession(session)),
      DayAgendaAssessment(:final assessment) => MobileScheduleExamCard(
        assessment: assessment,
        courseName: widget.appState.schedule.findCourse(assessment.courseId)?.displayName ??
            assessment.courseName ?? assessment.type.label,
        courseColor: parseHexColor(
          widget.appState.schedule.findCourse(assessment.courseId)?.colorHex ?? kDefaultCourseColorHex,
        ),
        onTap: () => widget.onTapAssessment(assessment),
      ),
      DayAgendaCustomEvent(:final event) => MobileCustomEventCard(event: event, onTap: () => widget.onTapCustomEvent(event)),
    };
    return index < 6 ? ObservatoryStaggeredReveal(index: index, child: card) : card;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final appState = widget.appState;
    final sem = appState.viewingSemester;
    final now = widget.nowOverride ?? DateTime.now();
    final todayIso = ScheduleResolver.formatDateIso(now);
    final selectedIso = ScheduleResolver.formatDateIso(widget.selectedDate);
    final isToday = selectedIso == todayIso;

    final sessions = ScheduleResolver.resolveForDate(
      date: widget.selectedDate, courses: appState.courses, slots: appState.slots,
      exceptions: appState.scheduleExceptions, semester: sem,
    );
    final activeAssessments = appState.assessments
        .where((a) => a.effectiveLifecycleState != AssessmentLifecycleState.dismissed)
        .toList();
    final dayAssessments = activeAssessments.where((a) => a.dateIso?.trim() == selectedIso).toList();
    final undated = activeAssessments.where((a) => classifyAssessmentTime(a) == EventTimeKind.undated).toList();
    final events = appState.customEvents.where((e) => e.dateIso.trim() == selectedIso).toList();
    final agenda = buildDayAgenda(sessions: sessions, assessments: dayAssessments, customEvents: events);

    final dayHeading = '${_dayFull[widget.selectedDate.weekday - 1]}, ${_months[widget.selectedDate.month - 1]} ${widget.selectedDate.day}';
    final parityLabel = widget.weekParity == WeekParity.weekA ? 'Week A' : 'Week B';
    final isCompletelyEmpty = appState.slots.isEmpty && appState.customEvents.isEmpty &&
        appState.scheduleExceptions.isEmpty && activeAssessments.isEmpty;
    final showColdSkeleton = isCompletelyEmpty && appState.isSyncing;
    final canSync = !widget.isReadOnly &&
        (appState.moodleConnected || appState.gmailConnected || appState.icsFeedUrls.isNotEmpty);
    final reducedMotion = ObservatoryMotion.isReduced(context);

    return RefreshIndicator(
      color: c.accent, backgroundColor: c.surfaceElevated, onRefresh: _handleRefresh,
      child: CustomScrollView(
        controller: widget.scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          MobileCelestialSliverHeader(
            themeMode: appState.themeMode,
            semesterName: sem?.name ?? kDefaultSemesterName,
            isSyncing: appState.isSyncing,
            unseenChangeCount: appState.unseenChangeCount,
            title: 'Schedule', expandedHeight: 118, showSync: canSync,
            onTapSemester: () => showMobileSemesterSwitcherSheet(context),
            onSync: widget.onSync,
            trailing: MobileScheduleViewToggle(
              isGrid: false, themeMode: appState.themeMode,
              onChanged: (grid) { if (grid) widget.onSwitchToGrid(); },
            ),
          ),
          SliverToBoxAdapter(
            child: MobileScheduleWeekStrip(
              appState: appState, weekDays: widget.weekDays,
              selectedIso: selectedIso, todayIso: todayIso, isToday: isToday,
              parityLabel: parityLabel, activeAssessments: activeAssessments,
              showSkeleton: showColdSkeleton,
              onSelectDate: widget.onSelectDate, onStepWeek: widget.onStepWeek, onJumpToday: widget.onJumpToday,
            ),
          ),
          if (widget.showNoClassesBanner && !isCompletelyEmpty && !widget.isReadOnly)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
                child: ScheduleNoClassesBanner(
                  compact: true, onImport: widget.onImportTimetable, onDismiss: widget.onDismissNoClassesBanner,
                ),
              ),
            ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
              child: Row(children: [
                Expanded(child: Text(dayHeading, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: c.ink))),
                Text('${agenda.totalCount} ${agenda.totalCount == 1 ? 'item' : 'items'}',
                  style: ObservatoryType.mono(context, size: 11.5, color: c.inkMuted)),
              ]),
            ),
          ),
          SliverToBoxAdapter(
            child: showColdSkeleton
                ? const Padding(padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8), child: ScheduleTimelineSkeleton())
                : AnimatedSwitcher(
                    duration: ObservatoryMotion.resolve(context, ObservatoryMotion.fast),
                    switchInCurve: ObservatoryMotion.springCurve,
                    switchOutCurve: ObservatoryMotion.exitCurve,
                    transitionBuilder: (child, anim) {
                      if (reducedMotion) return child;
                      final offset = Tween<Offset>(begin: Offset(0.06 * _slideDir, 0), end: Offset.zero).animate(anim);
                      return FadeTransition(opacity: anim, child: SlideTransition(position: offset, child: child));
                    },
                    child: isCompletelyEmpty
                        ? Padding(
                            key: const ValueKey('empty-timetable'),
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                            child: MobileScheduleEmptyCard(
                              title: 'No weekly classes yet',
                              body: 'Import a screenshot of your university timetable or add your first class slot.',
                              isReadOnly: widget.isReadOnly, onImport: widget.onImportTimetable, onAddSlot: widget.onAddSlot,
                            ),
                          )
                        : agenda.isEmpty
                            ? Padding(
                                key: ValueKey('empty-$selectedIso'),
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                                child: MobileScheduleEmptyCard(
                                  title: 'Clear day',
                                  body: 'No classes, exams, or personal events scheduled for $dayHeading.',
                                  isReadOnly: widget.isReadOnly, onImport: widget.onImportTimetable, onAddSlot: widget.onAddSlot,
                                ),
                              )
                            : Padding(
                                key: ValueKey(selectedIso),
                                padding: const EdgeInsets.symmetric(horizontal: 16),
                                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                                  if (agenda.allDayAndDeadlines.isNotEmpty) ...[
                                    _SectionLabel('All-day & deadlines', count: agenda.allDayAndDeadlines.length),
                                    const SizedBox(height: 8),
                                    for (var i = 0; i < agenda.allDayAndDeadlines.length; i++)
                                      Padding(padding: const EdgeInsets.only(bottom: 10), child: _buildAllDayCard(agenda.allDayAndDeadlines[i], i)),
                                  ],
                                  if (agenda.timedItems.isNotEmpty) ...[
                                    if (agenda.allDayAndDeadlines.isNotEmpty) ...[
                                      const SizedBox(height: 4),
                                      _SectionLabel('Timed schedule', count: agenda.timedItems.length),
                                      const SizedBox(height: 8),
                                    ],
                                    MobileScheduleTimeline(
                                      items: agenda.timedItems, isToday: isToday, schedule: appState.schedule,
                                      nowOverride: widget.nowOverride,
                                      onTapSession: widget.onTapSession,
                                      onTapAssessment: widget.onTapAssessment,
                                      onTapCustomEvent: widget.onTapCustomEvent,
                                    ),
                                  ],
                                ]),
                              ),
                  ),
          ),
          if (undated.isNotEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: ScheduleUnscheduledShelf(
                  assessments: undated, schedule: appState.schedule, isReadOnly: widget.isReadOnly,
                  onSelectAssessment: widget.onTapAssessment, onSetDate: widget.onSetDate,
                ),
              ),
            ),
          SliverToBoxAdapter(child: SizedBox(height: 104 + MediaQuery.paddingOf(context).bottom)),
        ],
      ),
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
