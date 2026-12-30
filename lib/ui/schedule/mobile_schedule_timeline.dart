import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../core/plan/day_agenda_builder.dart';
import '../../core/plan/schedule_resolver.dart';
import '../../theme/tokens.dart';
import '../shared/observatory_ui.dart';
import 'mobile_schedule_cards.dart';

/// Temporal state of a timed schedule item relative to the current clock.
enum TimelineItemState { past, live, upcoming }

/// Precision astronomical meridian timeline for mobile Schedule (`< 600px`).
class MobileScheduleTimeline extends StatefulWidget {
  const MobileScheduleTimeline({
    super.key,
    required this.items,
    required this.isToday,
    required this.schedule,
    required this.onTapSession,
    required this.onTapAssessment,
    required this.onTapCustomEvent,
    this.nowOverride,
  });

  final List<DayAgendaItem> items;
  final bool isToday;
  final ScheduleData schedule;
  final ValueChanged<ResolvedClassSession> onTapSession;
  final ValueChanged<Assessment> onTapAssessment;
  final ValueChanged<CustomCalendarEvent> onTapCustomEvent;
  final DateTime? nowOverride;

  @override
  State<MobileScheduleTimeline> createState() => _MobileScheduleTimelineState();
}

class _MobileScheduleTimelineState extends State<MobileScheduleTimeline> {
  Timer? _clockTimer;
  late DateTime _now = widget.nowOverride ?? DateTime.now();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncTimer();
  }

  @override
  void didUpdateWidget(covariant MobileScheduleTimeline oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.nowOverride != oldWidget.nowOverride) _now = widget.nowOverride ?? DateTime.now();
    if (widget.isToday != oldWidget.isToday || widget.nowOverride != oldWidget.nowOverride) _syncTimer();
  }

  void _syncTimer() {
    final activeToday = widget.isToday && widget.nowOverride == null && TickerMode.of(context);
    if (activeToday) _now = DateTime.now();
    if (activeToday && !ObservatoryMotion.isReduced(context)) {
      _clockTimer ??= Timer.periodic(const Duration(seconds: 60), (_) {
        if (mounted) setState(() => _now = DateTime.now());
      });
    } else {
      _clockTimer?.cancel();
      _clockTimer = null;
    }
  }

  @override
  void dispose() { _clockTimer?.cancel(); super.dispose(); }

  TimelineItemState _stateFor(DayAgendaItem item, int nowMinutes) {
    if (!widget.isToday || item.startMinutes == null) return TimelineItemState.upcoming;
    final start = item.startMinutes!;
    final end = item.endMinutes ?? (start + 60);
    if (nowMinutes >= end) return TimelineItemState.past;
    return nowMinutes >= start ? TimelineItemState.live : TimelineItemState.upcoming;
  }

  Color _nodeColor(BuildContext context, DayAgendaItem item) => switch (item) {
    DayAgendaSession(:final session) => parseHexColor(session.colorHex),
    DayAgendaAssessment(:final assessment) => parseHexColor(
      widget.schedule.findCourse(assessment.courseId)?.colorHex ?? kDefaultCourseColorHex,
      fallback: context.obs.critical,
    ),
    DayAgendaCustomEvent() => context.obs.eventAccent,
  };

  (String, String?) _times(DayAgendaItem item) => switch (item) {
    DayAgendaSession(:final session) => (session.startTime, session.endTime),
    DayAgendaAssessment(:final assessment) => (
      assessment.startTime?.trim().isNotEmpty == true ? assessment.startTime!.trim() : '—',
      assessment.endTime?.trim().isNotEmpty == true ? assessment.endTime!.trim() : null,
    ),
    DayAgendaCustomEvent(:final event) => (
      event.startTime?.trim().isNotEmpty == true ? event.startTime!.trim() : '—',
      event.endTime?.trim().isNotEmpty == true ? event.endTime!.trim() : null,
    ),
  };

  Widget _card(DayAgendaItem item, bool isLive) => switch (item) {
    DayAgendaSession(:final session) => MobileSessionCard(
      session: session, compactTimeline: true, isLive: isLive,
      onTap: () => widget.onTapSession(session),
    ),
    DayAgendaAssessment(:final assessment) => MobileScheduleExamCard(
      assessment: assessment, compactTimeline: true, isLive: isLive,
      courseName: widget.schedule.findCourse(assessment.courseId)?.displayName ??
          assessment.courseName ?? assessment.type.label,
      courseColor: parseHexColor(
        widget.schedule.findCourse(assessment.courseId)?.colorHex ?? kDefaultCourseColorHex,
      ),
      onTap: () => widget.onTapAssessment(assessment),
    ),
    DayAgendaCustomEvent(:final event) => MobileCustomEventCard(
      event: event, compactTimeline: true, isLive: isLive,
      onTap: () => widget.onTapCustomEvent(event),
    ),
  };

  @override
  Widget build(BuildContext context) {
    final now = widget.nowOverride ?? _now;
    final nowMin = now.hour * 60 + now.minute;
    final nowLabel = '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    final showNow = widget.isToday && (TickerMode.of(context) || widget.nowOverride != null);

    int? nowIdx;
    if (showNow) {
      nowIdx = widget.items.length;
      for (var i = 0; i < widget.items.length; i++) {
        if (nowMin < (widget.items[i].startMinutes ?? 0)) { nowIdx = i; break; }
      }
    }

    final rows = <Widget>[];
    for (var i = 0; i < widget.items.length; i++) {
      if (nowIdx == i) rows.add(_NowRule(timeLabel: nowLabel));
      final item = widget.items[i];
      final state = _stateFor(item, nowMin);
      final (start, end) = _times(item);
      Widget row = _MeridianRow(
        startLabel: start, endLabel: end, nodeColor: _nodeColor(context, item), state: state,
        hasAbove: i > 0 || (nowIdx != null && nowIdx <= i),
        hasBelow: i < widget.items.length - 1 || (nowIdx != null && nowIdx > i),
        card: _card(item, state == TimelineItemState.live),
      );
      if (i < 6) row = ObservatoryStaggeredReveal(index: i, child: row);
      rows.add(row);
    }
    if (nowIdx == widget.items.length) rows.add(_NowRule(timeLabel: nowLabel));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows);
  }
}

class _MeridianRow extends StatelessWidget {
  const _MeridianRow({
    required this.startLabel, required this.endLabel, required this.nodeColor,
    required this.state, required this.hasAbove, required this.hasBelow, required this.card,
  });

  final String startLabel;
  final String? endLabel;
  final Color nodeColor;
  final TimelineItemState state;
  final bool hasAbove, hasBelow;
  final Widget card;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final isLive = state == TimelineItemState.live;
    return Opacity(
      opacity: state == TimelineItemState.past ? 0.65 : 1.0,
      child: IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(
            width: 48,
            child: Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text(startLabel, style: ObservatoryType.mono(context, size: 12, weight: FontWeight.w700, color: isLive ? c.liveCoral : c.ink)),
                if (endLabel != null) ...[
                  const SizedBox(height: 2),
                  Text(endLabel!, style: ObservatoryType.mono(context, size: 10.5, color: c.inkMuted)),
                ],
              ]),
            ),
          ),
          SizedBox(
            width: 22,
            child: Column(children: [
              SizedBox(height: 14, child: hasAbove ? VerticalDivider(width: 1, thickness: 1, color: c.hairline) : null),
              Container(
                width: isLive ? 13 : 9, height: isLive ? 13 : 9,
                decoration: BoxDecoration(
                  color: isLive ? c.liveCoral.withValues(alpha: 0.22) : nodeColor,
                  shape: BoxShape.circle,
                  border: isLive ? Border.all(color: c.liveCoral, width: 1.5) : null,
                ),
                child: isLive ? Center(child: Container(width: 5, height: 5, decoration: BoxDecoration(color: c.liveCoral, shape: BoxShape.circle))) : null,
              ),
              Expanded(child: hasBelow ? VerticalDivider(width: 1, thickness: 1, color: c.hairline) : const SizedBox.shrink()),
            ]),
          ),
          Expanded(child: Padding(padding: const EdgeInsets.only(bottom: 10), child: card)),
        ]),
      ),
    );
  }
}

class _NowRule extends StatelessWidget {
  const _NowRule({required this.timeLabel});
  final String timeLabel;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final onCoral = Theme.of(context).brightness == Brightness.dark ? ObservatorySkyTokens.goldPillInk : Colors.white;
    return Semantics(
      label: 'Current time $timeLabel',
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          SizedBox(
            width: 48,
            child: Align(
              alignment: Alignment.centerRight,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                decoration: BoxDecoration(color: c.liveCoral, borderRadius: ObservatoryRadius.pill),
                child: Text(timeLabel, style: ObservatoryType.mono(context, size: 10, weight: FontWeight.w800, color: onCoral)),
              ),
            ),
          ),
          SizedBox(
            width: 22,
            child: Center(child: Container(width: 7, height: 7, decoration: BoxDecoration(color: c.liveCoral, shape: BoxShape.circle))),
          ),
          Expanded(child: Container(height: 1.5, decoration: BoxDecoration(color: c.liveCoral, borderRadius: BorderRadius.circular(1)))),
        ]),
      ),
    );
  }
}
