import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../core/plan/schedule_resolver.dart';
import '../../theme/tokens.dart';
import 'schedule_day_column.dart';
import 'schedule_lane_layout.dart';
import 'schedule_tile.dart';

/// Proportional hourly timetable grid with side-by-side lane splitting for
/// collisions, pinned day headers, All-Day strip, and isolated `liveCoral`
/// current-time indicator (`UC-03.1`).
class ScheduleWeekGrid extends StatefulWidget {
  const ScheduleWeekGrid({
    super.key,
    required this.days,
    required this.sessionsByDate,
    required this.assessmentsByDate,
    required this.eventsByDate,
    required this.onTapDayHeader,
    required this.onTapSession,
    required this.onTapAssessment,
    required this.onTapCustomEvent,
    this.courseNameLookup,
  });

  final List<DateTime> days;
  final Map<String, List<ResolvedClassSession>> sessionsByDate;
  final Map<String, List<Assessment>> assessmentsByDate;
  final Map<String, List<CustomCalendarEvent>> eventsByDate;
  final String Function(Assessment)? courseNameLookup;
  final ValueChanged<DateTime> onTapDayHeader;
  final ValueChanged<ResolvedClassSession> onTapSession;
  final ValueChanged<Assessment> onTapAssessment;
  final ValueChanged<CustomCalendarEvent> onTapCustomEvent;

  @override
  State<ScheduleWeekGrid> createState() => _ScheduleWeekGridState();
}

class _ScheduleWeekGridState extends State<ScheduleWeekGrid>
    with WidgetsBindingObserver {
  static const _dayNames = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
  static const double _hourHeight = 56.0;
  static const double _rulerWidth = 52.0;

  late final ValueNotifier<DateTime> _nowNotifier = ValueNotifier(DateTime.now());
  Timer? _minuteTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _minuteTimer = Timer.periodic(const Duration(seconds: 60), (_) {
      if (mounted) _nowNotifier.value = DateTime.now();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      _nowNotifier.value = DateTime.now();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _minuteTimer?.cancel();
    _nowNotifier.dispose();
    super.dispose();
  }

  (int startHour, int endHour) _computeHourBounds() {
    var minH = 8;
    var maxH = 19;
    void include(int startMin, int endMin) {
      minH = math.min(minH, startMin ~/ 60);
      maxH = math.max(maxH, ((endMin + 59) ~/ 60).clamp(1, 24));
    }

    for (final list in widget.sessionsByDate.values) {
      for (final s in list) {
        include(s.startMinutes, s.endMinutes);
      }
    }
    for (final list in widget.assessmentsByDate.values) {
      for (final a in list) {
        final start = parseStrictGridMinutes(a.startTime);
        if (start != null) include(start, assessmentVisualEndMinutes(a));
      }
    }
    for (final list in widget.eventsByDate.values) {
      for (final e in list) {
        final start = parseStrictGridMinutes(e.startTime);
        if (start != null) include(start, customEventVisualEndMinutes(e));
      }
    }
    return (minH.clamp(0, 22), maxH.clamp(minH + 2, 24));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final (startHour, endHour) = _computeHourBounds();
    final totalHours = endHour - startHour;
    final gridHeight = totalHours * _hourHeight;
    final todayIso = ScheduleResolver.formatDateIso(DateTime.now());

    return LayoutBuilder(
      builder: (ctx, box) {
        final colWidth = math.max(
          110.0,
          (box.maxWidth - _rulerWidth) / widget.days.length,
        );
        final totalWidth = _rulerWidth + colWidth * widget.days.length;

        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: totalWidth,
            child: Column(
              children: [
                // Pinned day headers
                Container(
                  decoration: BoxDecoration(
                    color: c.surface,
                    border: Border(
                      top: BorderSide(color: c.hairline),
                      bottom: BorderSide(color: c.hairline),
                    ),
                  ),
                  child: Row(
                    children: [
                      const SizedBox(width: _rulerWidth),
                      for (final d in widget.days)
                        SizedBox(
                          width: colWidth,
                          child: MouseRegion(
                            cursor: SystemMouseCursors.click,
                            child: InkWell(
                              onTap: () => widget.onTapDayHeader(d),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(vertical: 8),
                                child: Column(
                                  children: [
                                    Text(
                                      _dayNames[d.weekday % 7],
                                      style: TextStyle(fontSize: 11.5, color: c.inkMuted),
                                    ),
                                    const SizedBox(height: 2),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: ScheduleResolver.formatDateIso(d) == todayIso
                                            ? c.accent
                                            : Colors.transparent,
                                        borderRadius: ObservatoryRadius.pill,
                                      ),
                                      child: Text(
                                        '${d.day}',
                                        style: ObservatoryType.mono(
                                          context,
                                          size: 13,
                                          weight: FontWeight.w700,
                                          color: ScheduleResolver.formatDateIso(d) == todayIso
                                              ? Theme.of(context).colorScheme.onPrimary
                                              : c.ink,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                // All-Day / Deadlines strip
                Container(
                  decoration: BoxDecoration(
                    color: c.surfaceElevated,
                    border: Border(bottom: BorderSide(color: c.hairline)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: _rulerWidth,
                        child: Padding(
                          padding: const EdgeInsets.all(6),
                          child: Text('Due', style: TextStyle(fontSize: 10.5, color: c.inkMuted)),
                        ),
                      ),
                      for (final d in widget.days)
                        SizedBox(
                          width: colWidth,
                          child: ScheduleAllDayStripCell(
                            assessments: (widget.assessmentsByDate[ScheduleResolver.formatDateIso(d)] ?? const [])
                                .where((a) => parseStrictGridMinutes(a.startTime) == null)
                                .toList(),
                            allDayEvents: (widget.eventsByDate[ScheduleResolver.formatDateIso(d)] ?? const [])
                                .where((e) => parseStrictGridMinutes(e.startTime) == null)
                                .toList(),
                            onSelectAssessment: widget.onTapAssessment,
                            onTapOverflow: () => widget.onTapDayHeader(d),
                          ),
                        ),
                    ],
                  ),
                ),
                // Scrollable hourly body
                Expanded(
                  child: SingleChildScrollView(
                    child: SizedBox(
                      height: gridHeight + 18,
                      child: Row(
                        children: [
                          SizedBox(
                            width: _rulerWidth,
                            child: Stack(
                              clipBehavior: Clip.none,
                              children: [
                                for (var h = startHour; h <= endHour; h++)
                                  Positioned(
                                    top: math.max(0.0, (h - startHour) * _hourHeight - 6),
                                    left: 6,
                                    child: Text(
                                      '${h.toString().padLeft(2, '0')}:00',
                                      style: ObservatoryType.mono(context, size: 10.5),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          for (final d in widget.days)
                            ScheduleDayColumn(
                              width: colWidth,
                              startHour: startHour,
                              endHour: endHour,
                              hourHeight: _hourHeight,
                              isToday: ScheduleResolver.formatDateIso(d) == todayIso,
                              nowNotifier: _nowNotifier,
                              sessions: widget.sessionsByDate[ScheduleResolver.formatDateIso(d)] ?? const [],
                              timedAssessments: (widget.assessmentsByDate[ScheduleResolver.formatDateIso(d)] ?? const [])
                                  .where((a) => parseStrictGridMinutes(a.startTime) != null)
                                  .toList(),
                              timedEvents: (widget.eventsByDate[ScheduleResolver.formatDateIso(d)] ?? const [])
                                  .where((e) => parseStrictGridMinutes(e.startTime) != null)
                                  .toList(),
                              courseNameLookup: widget.courseNameLookup ?? (a) => a.courseName ?? a.type.label,
                              onTapSession: widget.onTapSession,
                              onTapAssessment: widget.onTapAssessment,
                              onTapCustomEvent: widget.onTapCustomEvent,
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
