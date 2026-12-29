import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../core/plan/schedule_resolver.dart';
import '../../core/util/date_formatters.dart';
import '../../core/util/external_url_guard.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../shared/observatory_ui.dart';
import 'sidebar_widgets.dart';

/// Quiet right-hand Desktop Observatory Companion shown on wide Radar (`>= 1180px`)
/// when no assessment or change is actively inspected — smoothly replaced by
/// `AssessmentInspector` / `ChangeInspector` with zero list reflow.
class ObservatoryCompanionPane extends StatelessWidget {
  const ObservatoryCompanionPane({
    super.key,
    required this.appState,
    required this.onSelectDate,
    required this.onSelectAssessment,
    required this.onSelectChange,
    required this.onMarkAllSeen,
  });

  final AppState appState;
  final ValueChanged<DateTime> onSelectDate;
  final ValueChanged<Assessment> onSelectAssessment;
  final ValueChanged<ChangeEvent> onSelectChange;
  final VoidCallback onMarkAllSeen;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final now = DateTime.now();
    final isReadOnly = appState.isViewingArchived;
    final todaySessions = ScheduleResolver.resolveForDate(
      date: now,
      courses: appState.courses,
      slots: appState.slots,
      exceptions: appState.scheduleExceptions,
      semester: appState.viewingSemester,
    );
    final unseenChanges = appState.changes.where((e) => !e.seen).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: c.surfaceElevated,
            borderRadius: ObservatoryRadius.card,
            border: Border.all(color: c.hairline),
          ),
          child: MiniMonthCalendar(
            assessments: appState.assessments,
            onSelectDate: (date) {
              final iso = ScheduleResolver.formatDateIso(date);
              final hit = appState.assessments.cast<Assessment?>().firstWhere(
                    (a) =>
                        a?.dateIso?.trim() == iso &&
                        a?.effectiveLifecycleState != AssessmentLifecycleState.dismissed,
                    orElse: () => null,
                  );
              if (hit != null) {
                onSelectAssessment(hit);
              } else {
                onSelectDate(date);
              }
            },
          ),
        ),
        const SizedBox(height: 16),
        Text("Today's classes", style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: c.inkMuted)),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: c.surfaceElevated,
            borderRadius: ObservatoryRadius.card,
            border: Border.all(color: c.hairline),
          ),
          child: todaySessions.isEmpty
              ? Text('No classes scheduled today.', style: TextStyle(fontSize: 12.5, color: c.inkMuted))
              : Column(
                  children: [
                    for (var i = 0; i < todaySessions.length; i++) ...[
                      if (i > 0) Divider(height: 14, color: c.hairline),
                      _TodaySessionRow(
                        session: todaySessions[i],
                        onTap: () => onSelectDate(now),
                      ),
                    ],
                  ],
                ),
        ),
        if (unseenChanges.isNotEmpty) ...[
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Recent updates (${unseenChanges.length})',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: c.inkMuted),
                ),
              ),
              if (!isReadOnly)
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 34),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: onMarkAllSeen,
                  child: const Text('Mark seen', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: c.surfaceElevated,
              borderRadius: ObservatoryRadius.card,
              border: Border.all(color: c.hairline),
            ),
            child: Column(
              children: [
                for (var i = 0; i < unseenChanges.take(4).length; i++) ...[
                  if (i > 0) Divider(height: 10, color: c.hairline),
                  _UpdateRow(
                    event: unseenChanges[i],
                    onTap: () => onSelectChange(unseenChanges[i]),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _TodaySessionRow extends StatelessWidget {
  const _TodaySessionRow({required this.session, required this.onTap});
  final ResolvedClassSession session;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final accent = parseHexColor(session.colorHex);
    final meta = formatInlineCardMeta([
      '${session.startTime}–${session.endTime}',
      formatRoomLabel(session.room),
    ]);
    return ObservatoryHoverTile(
      onTap: onTap,
      borderRadius: ObservatoryRadius.chip,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      child: Row(
        children: [
          Container(width: 7, height: 7, decoration: BoxDecoration(color: accent, shape: BoxShape.circle)),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  session.courseName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: session.isCancelled ? c.inkMuted : c.ink,
                    decoration: session.isCancelled ? TextDecoration.lineThrough : null,
                  ),
                ),
                const SizedBox(height: 2),
                Text(meta, style: ObservatoryType.mono(context, size: 11, color: c.inkMuted)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _UpdateRow extends StatelessWidget {
  const _UpdateRow({required this.event, required this.onTap});
  final ChangeEvent event;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return ObservatoryHoverTile(
      onTap: onTap,
      borderRadius: ObservatoryRadius.chip,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Container(width: 6.5, height: 6.5, decoration: BoxDecoration(color: c.calm, shape: BoxShape.circle)),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  event.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.ink),
                ),
                if (event.summary.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    event.summary,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ObservatoryType.mono(context, size: 11, color: c.calm, weight: FontWeight.w600),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
