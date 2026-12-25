import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../core/plan/conflict_detector.dart';
import '../../core/plan/schedule_resolver.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../shell/sidebar_widgets.dart';
import 'radar_pulse_cards.dart';

/// Concept 3 calm left Pulse Column (`268px`) for wide Desktop Radar:
/// Next Up starlit focus card, Mini Month Calendar, Source Conflict card,
/// What Changed summary, and Next Class footer.
class RadarPulseColumn extends StatelessWidget {
  const RadarPulseColumn({
    super.key,
    required this.appState,
    required this.now,
    required this.nextUp,
    required this.urgent48hCount,
    required this.todayBriefing,
    required this.conflictCount,
    required this.crunches,
    required this.collisions,
    required this.unseenChanges,
    required this.isReadOnly,
    required this.onSelectAssessment,
    required this.onSelectChange,
    required this.onInspectConflicts,
    required this.onMarkAllSeen,
    required this.onOpenScheduleDate,
    required this.onOpenSchedule,
  });

  final AppState appState;
  final DateTime now;
  final Assessment? nextUp;
  final int urgent48hCount;
  final TodayClassesBriefing todayBriefing;
  final int conflictCount;
  final List<CrunchCluster> crunches;
  final List<ClassCollision> collisions;
  final List<ChangeEvent> unseenChanges;
  final bool isReadOnly;
  final ValueChanged<Assessment> onSelectAssessment;
  final ValueChanged<ChangeEvent> onSelectChange;
  final VoidCallback onInspectConflicts;
  final VoidCallback onMarkAllSeen;
  final ValueChanged<DateTime> onOpenScheduleDate;
  final VoidCallback onOpenSchedule;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colBg = isDark ? const Color(0xFF03050A) : c.rail.withValues(alpha: 0.72);
    final nextCourse = nextUp == null ? null : appState.schedule.findCourse(nextUp!.courseId);

    return Container(
      width: 268,
      decoration: BoxDecoration(
        color: colBg,
        border: Border(right: BorderSide(color: c.hairline)),
      ),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          if (nextUp != null) ...[
            PulseNextUpCard(
              assessment: nextUp!,
              courseName: nextCourse?.displayName ?? nextUp!.courseName ?? nextUp!.courseId ?? 'Course',
              urgent48hCount: urgent48hCount,
              now: now,
              onTap: () => onSelectAssessment(nextUp!),
            ),
            const SizedBox(height: 12),
          ],
          Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: c.hairline),
            ),
            child: MiniMonthCalendar(
              assessments: appState.assessments,
              onSelectDate: (date) {
                final iso = '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
                final hit = appState.assessments.cast<Assessment?>().firstWhere(
                  (a) => a?.dateIso == iso && a?.effectiveLifecycleState != AssessmentLifecycleState.dismissed,
                  orElse: () => null,
                );
                if (hit != null) {
                  onSelectAssessment(hit);
                } else {
                  onOpenScheduleDate(date);
                }
              },
            ),
          ),
          if (conflictCount > 0 || crunches.isNotEmpty || collisions.isNotEmpty) ...[
            const SizedBox(height: 12),
            PulseConflictCard(
              conflictCount: conflictCount,
              crunchCount: crunches.length,
              collisionCount: collisions.length,
              onReview: conflictCount > 0 ? onInspectConflicts : null,
            ),
          ],
          if (unseenChanges.isNotEmpty) ...[
            const SizedBox(height: 12),
            PulseChangesCard(
              events: unseenChanges,
              isReadOnly: isReadOnly,
              onSelect: onSelectChange,
              onMarkAllSeen: onMarkAllSeen,
            ),
          ],
          const SizedBox(height: 12),
          PulseNextClassCard(briefing: todayBriefing, onTap: onOpenSchedule),
        ],
      ),
    );
  }
}
