import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../core/plan/schedule_resolver.dart';
import '../../theme/tokens.dart';
import 'schedule_tile.dart';

/// Single day column inside `ScheduleWeekGrid` with side-by-side collision
/// lanes and isolated `liveCoral` current-time indicator (`UC-03.1`).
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
    required this.timedEvents,
    required this.onTapSession,
    required this.onTapCustomEvent,
  });

  final double width, hourHeight;
  final int startHour, endHour;
  final bool isToday;
  final ValueNotifier<DateTime> nowNotifier;
  final List<ResolvedClassSession> sessions;
  final List<CustomCalendarEvent> timedEvents;
  final ValueChanged<ResolvedClassSession> onTapSession;
  final ValueChanged<CustomCalendarEvent> onTapCustomEvent;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final laneInfo = _assignLanes(sessions);

    return Container(
      width: width,
      decoration: BoxDecoration(border: Border(left: BorderSide(color: c.hairline))),
      child: Stack(
        children: [
          for (var h = startHour; h < endHour; h++)
            Positioned(
              top: (h - startHour) * hourHeight,
              left: 0,
              right: 0,
              child: Divider(height: 1, color: c.hairline),
            ),
          for (final item in laneInfo)
            Positioned(
              top: ((item.session.startMinutes - startHour * 60) / 60.0) * hourHeight,
              height: math.max(
                28.0,
                ((item.session.endMinutes - item.session.startMinutes) / 60.0) * hourHeight - 2,
              ),
              left: 3 + (width - 6) * (item.lane / item.laneCount),
              width: (width - 6) / item.laneCount - 2,
              child: ScheduleSessionTile(
                session: item.session,
                onTap: () => onTapSession(item.session),
              ),
            ),
          for (final ev in timedEvents)
            if (ev.startTime != null)
              Positioned(
                top: ((ScheduleResolver.toMinutes(ev.startTime!) - startHour * 60) / 60.0) * hourHeight,
                height: math.max(
                  30.0,
                  (((ev.endTime != null
                                  ? ScheduleResolver.toMinutes(ev.endTime!)
                                  : ScheduleResolver.toMinutes(ev.startTime!) + 60) -
                              ScheduleResolver.toMinutes(ev.startTime!)) /
                          60.0) *
                      hourHeight,
                ),
                left: 4,
                right: 4,
                child: ScheduleCustomEventTile(event: ev, onTap: () => onTapCustomEvent(ev)),
              ),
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

  static List<({ResolvedClassSession session, int lane, int laneCount})> _assignLanes(
    List<ResolvedClassSession> list,
  ) {
    final placed = <({ResolvedClassSession session, int lane, int laneCount})>[];
    for (var i = 0; i < list.length; i++) {
      final a = list[i];
      final overlapping = list
          .where((b) => a.startMinutes < b.endMinutes && b.startMinutes < a.endMinutes)
          .toList();
      final lane = overlapping.indexOf(a).clamp(0, 3);
      placed.add((session: a, lane: lane, laneCount: math.max(1, overlapping.length)));
    }
    return placed;
  }
}
