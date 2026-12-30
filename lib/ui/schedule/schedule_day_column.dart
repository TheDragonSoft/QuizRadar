import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../core/plan/schedule_resolver.dart';
import '../../theme/tokens.dart';
import 'schedule_assessment_tile.dart';
import 'schedule_lane_layout.dart';
import 'schedule_tile.dart';

sealed class _ColumnItem {
  const _ColumnItem();
}

final class _SessionItem extends _ColumnItem {
  const _SessionItem(this.session);
  final ResolvedClassSession session;
}

final class _AssessmentItem extends _ColumnItem {
  const _AssessmentItem(this.assessment);
  final Assessment assessment;
}

final class _EventItem extends _ColumnItem {
  const _EventItem(this.event);
  final CustomCalendarEvent event;
}

/// Single day column inside `ScheduleWeekGrid` with unified connected-component
/// lane splitting across classes, timed assessments, and custom events.
class ScheduleDayColumn extends StatelessWidget {
  const ScheduleDayColumn({
    super.key,
    required this.width,
    required this.startHour,
    required this.endHour,
    required this.hourHeight,
    required this.isToday,
    required this.nowNotifier,
    required this.sessions,
    required this.timedAssessments,
    required this.timedEvents,
    required this.courseNameLookup,
    required this.onTapSession,
    required this.onTapAssessment,
    required this.onTapCustomEvent,
  });

  final double width, hourHeight;
  final int startHour, endHour;
  final bool isToday;
  final ValueNotifier<DateTime> nowNotifier;
  final List<ResolvedClassSession> sessions;
  final List<Assessment> timedAssessments;
  final List<CustomCalendarEvent> timedEvents;
  final String Function(Assessment) courseNameLookup;
  final ValueChanged<ResolvedClassSession> onTapSession;
  final ValueChanged<Assessment> onTapAssessment;
  final ValueChanged<CustomCalendarEvent> onTapCustomEvent;

  Positioned _buildPlacedTile(PlacedGridEntry<_ColumnItem> p) {
    final tileHeight = math.max(
      p.entry.payload is _AssessmentItem ? 36.0 : 28.0,
      ((p.entry.endMinutes - p.entry.startMinutes) / 60.0) * hourHeight - 2,
    );
    return Positioned(
      top: ((p.entry.startMinutes - startHour * 60) / 60.0) * hourHeight,
      height: tileHeight,
      left: 3 + (width - 6) * (p.lane / p.laneCount),
      width: math.max(24.0, (width - 6) / p.laneCount - 2),
      child: switch (p.entry.payload) {
        _SessionItem(:final session) => ScheduleSessionTile(
            session: session,
            tileHeight: tileHeight,
            onTap: () => onTapSession(session),
          ),
        _AssessmentItem(:final assessment) => ScheduleAssessmentTile(
            assessment: assessment,
            courseName: courseNameLookup(assessment),
            tileHeight: tileHeight,
            onTap: () => onTapAssessment(assessment),
          ),
        _EventItem(:final event) => ScheduleCustomEventTile(
            event: event,
            onTap: () => onTapCustomEvent(event),
          ),
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final entries = <ScheduleGridEntry<_ColumnItem>>[
      for (final s in sessions)
        ScheduleGridEntry(
          startMinutes: s.startMinutes,
          endMinutes: s.endMinutes,
          payload: _SessionItem(s),
        ),
      for (final a in timedAssessments)
        if (parseStrictGridMinutes(a.startTime) case final start?)
          ScheduleGridEntry(
            startMinutes: start,
            endMinutes: assessmentVisualEndMinutes(a),
            payload: _AssessmentItem(a),
          ),
      for (final ev in timedEvents)
        if (parseStrictGridMinutes(ev.startTime) case final start?)
          ScheduleGridEntry(
            startMinutes: start,
            endMinutes: customEventVisualEndMinutes(ev),
            payload: _EventItem(ev),
          ),
    ];
    final placed = computeConnectedLanes(entries);

    return Container(
      width: width,
      decoration: BoxDecoration(border: Border(left: BorderSide(color: c.hairline))),
      child: Stack(
        children: [
          Positioned.fill(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _HourGridLinesPainter(
                  hourCount: endHour - startHour,
                  hourHeight: hourHeight,
                  color: c.hairline,
                ),
              ),
            ),
          ),
          for (final p in placed) _buildPlacedTile(p),
          if (isToday)
            Positioned.fill(
              child: IgnorePointer(
                child: RepaintBoundary(
                  child: ValueListenableBuilder<DateTime>(
                    valueListenable: nowNotifier,
                    builder: (_, now, __) {
                      final nowMin = now.hour * 60 + now.minute;
                      if (nowMin < startHour * 60 || nowMin > endHour * 60) {
                        return const SizedBox.shrink();
                      }
                      final top = ((nowMin - startHour * 60) / 60.0) * hourHeight;
                      return Stack(
                        children: [
                          Positioned(
                            top: top - 4,
                            left: 0,
                            right: 0,
                            child: Row(
                              children: [
                                Container(
                                  width: 8,
                                  height: 8,
                                  decoration: BoxDecoration(color: c.liveCoral, shape: BoxShape.circle),
                                ),
                                Expanded(child: Container(height: 1.5, color: c.liveCoral)),
                              ],
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _HourGridLinesPainter extends CustomPainter {
  const _HourGridLinesPainter({
    required this.hourCount,
    required this.hourHeight,
    required this.color,
  });

  final int hourCount;
  final double hourHeight;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.0;
    for (var i = 0; i < hourCount; i++) {
      final y = i * hourHeight + 0.5;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _HourGridLinesPainter old) =>
      old.hourCount != hourCount || old.hourHeight != hourHeight || old.color != color;
}
