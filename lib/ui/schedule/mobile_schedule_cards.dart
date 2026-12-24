import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../core/plan/schedule_resolver.dart';
import '../../core/util/external_url_guard.dart';
import '../../theme/tokens.dart';

/// Crisp, pure-surface mobile Schedule timeline cards (zero muddy dark wash).
class MobileSessionCard extends StatelessWidget {
  const MobileSessionCard({super.key, required this.session, required this.onTap});
  final ResolvedClassSession session;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final secondaryInk = isDark ? const Color(0xFFCBD5E1) : c.inkMuted;
    final accent = parseHexColor(session.colorHex);
    final isMoved = session.isMoved;
    final isCancelled = session.isCancelled;
    final typeLabel = session.slotType ?? 'Class';
    final badgeLabel = isCancelled
        ? 'Cancelled'
        : isMoved
            ? 'Moved · ${formatRoomLabel(session.room)}'
            : typeLabel;
    final badgeFg = isCancelled ? c.critical : (isMoved ? c.solarGold : secondaryInk);
    final badgeBg = isCancelled
        ? c.critical.withValues(alpha: 0.14)
        : (isMoved ? c.solarGold.withValues(alpha: 0.14) : c.surfaceElevated);
    final origStart = isMoved ? session.baseSlot?.startTime : null;
    final reason = session.exception?.reason;

    return Material(
      color: c.surface,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.fromLTRB(15, 13, 15, 13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: c.hairline),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(width: 8, height: 8, decoration: BoxDecoration(color: accent, shape: BoxShape.circle)),
                  const SizedBox(width: 7),
                  Text(
                    '${session.startTime} – ${session.endTime}',
                    style: ObservatoryType.mono(context, size: 12.5, weight: FontWeight.w700, color: c.ink),
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                    decoration: BoxDecoration(color: badgeBg, borderRadius: BorderRadius.circular(999)),
                    child: Text(badgeLabel, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: badgeFg)),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                session.courseName,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: isCancelled ? c.inkMuted : c.ink,
                  decoration: isCancelled ? TextDecoration.lineThrough : null,
                ),
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '$typeLabel · ${formatRoomLabel(session.room)}',
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: secondaryInk),
                    ),
                  ),
                  if (origStart != null)
                    Text(
                      'Was $origStart',
                      style: ObservatoryType.mono(context, size: 11.5, color: c.inkMuted),
                    ),
                ],
              ),
              if (reason != null && reason.isNotEmpty) ...[
                const SizedBox(height: 8),
                Divider(height: 1, color: c.hairline),
                const SizedBox(height: 7),
                Text('Exception: $reason', style: TextStyle(fontSize: 12, color: c.inkMuted)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class MobileScheduleExamCard extends StatelessWidget {
  const MobileScheduleExamCard({
    super.key,
    required this.assessment,
    required this.courseName,
    required this.onTap,
  });

  final Assessment assessment;
  final String courseName;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final secondaryInk = isDark ? const Color(0xFFCBD5E1) : c.inkMuted;
    return Material(
      color: c.surface,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.fromLTRB(15, 13, 15, 13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: c.critical.withValues(alpha: 0.45)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(width: 8, height: 8, decoration: BoxDecoration(color: c.critical, shape: BoxShape.circle)),
                  const SizedBox(width: 7),
                  Text(
                    assessment.startTime ?? 'All day',
                    style: ObservatoryType.mono(context, size: 12.5, weight: FontWeight.w700, color: c.ink),
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                    decoration: BoxDecoration(
                      color: ObservatorySkyTokens.goldPillFill,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: const Text(
                      'Timed Exam',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: ObservatorySkyTokens.goldPillInk),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                '${assessment.title} — $courseName',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: c.ink),
              ),
              const SizedBox(height: 5),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      formatRoomLabel(assessment.room),
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: secondaryInk),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: c.surfaceElevated,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: c.hairline),
                    ),
                    child: Text(assessment.source.label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: secondaryInk)),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class MobileCustomEventCard extends StatelessWidget {
  const MobileCustomEventCard({super.key, required this.event, required this.onTap});
  final CustomCalendarEvent event;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final secondaryInk = isDark ? const Color(0xFFCBD5E1) : c.inkMuted;
    return Material(
      color: c.surface,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.fromLTRB(15, 13, 15, 13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: c.eventAccent.withValues(alpha: 0.45)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(width: 8, height: 8, decoration: BoxDecoration(color: c.eventAccent, shape: BoxShape.circle)),
                  const SizedBox(width: 7),
                  Text(
                    '${event.startTime ?? kUnknownDisplay} – ${event.endTime ?? kUnknownDisplay}',
                    style: ObservatoryType.mono(context, size: 12.5, weight: FontWeight.w700, color: c.ink),
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                    decoration: BoxDecoration(
                      color: c.eventAccent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: c.eventAccent.withValues(alpha: 0.35)),
                    ),
                    child: Text('Personal Event', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: c.eventAccent)),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(event.title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: c.ink)),
              if ((event.room ?? '').isNotEmpty || (event.notes ?? '').isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  [if ((event.room ?? '').isNotEmpty) event.room!, if ((event.notes ?? '').isNotEmpty) event.notes!].join(' · '),
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: secondaryInk),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
