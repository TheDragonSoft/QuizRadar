import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../theme/tokens.dart';

/// Calm What-Changed triage strip on Radar (`UC-09.1`–`09.2`).
class RadarChangesStrip extends StatelessWidget {
  const RadarChangesStrip({
    super.key,
    required this.events,
    required this.schedule,
    required this.isReadOnly,
    required this.onSelect,
    required this.onMarkAllSeen,
  });

  final List<ChangeEvent> events;
  final ScheduleData schedule;
  final bool isReadOnly;
  final ValueChanged<ChangeEvent> onSelect;
  final VoidCallback onMarkAllSeen;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final visible = events.take(4).toList();
    final remaining = events.length - visible.length;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.notifications_active_outlined, size: 17, color: c.accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'What changed (${events.length})',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: c.ink,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
                  onPressed: isReadOnly ? null : onMarkAllSeen,
                  child: const Text('Mark all seen'),
                ),
              ],
            ),
            const SizedBox(height: 6),
            for (final ev in visible) _ChangeRow(ev: ev, schedule: schedule, onTap: () => onSelect(ev)),
            if (remaining > 0)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '+$remaining more updates',
                  style: TextStyle(fontSize: 12, color: c.inkMuted),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ChangeRow extends StatelessWidget {
  const _ChangeRow({
    required this.ev,
    required this.schedule,
    required this.onTap,
  });

  final ChangeEvent ev;
  final ScheduleData schedule;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final courseName = schedule.findCourse(ev.courseId)?.displayName;
    final accent = switch (ev.kind) {
      ChangeKind.sourceConflict || ChangeKind.authExpired => c.critical,
      ChangeKind.deadlineExtended => c.high,
      ChangeKind.gradeAdded || ChangeKind.gradeChanged => c.calm,
      _ => c.accent,
    };

    return InkWell(
      onTap: onTap,
      borderRadius: ObservatoryRadius.chip,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
        child: Row(
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    courseName != null ? '$courseName — ${ev.title}' : ev.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.ink),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    ev.summary,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: c.inkMuted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Icon(Icons.chevron_right_rounded, size: 17, color: c.inkMuted),
          ],
        ),
      ),
    );
  }
}
