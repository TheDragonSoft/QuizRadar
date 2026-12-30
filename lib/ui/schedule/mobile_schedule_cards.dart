import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../core/plan/event_time_classifier.dart';
import '../../core/plan/schedule_resolver.dart';
import '../../core/util/date_formatters.dart';
import '../../core/util/external_url_guard.dart';
import '../../theme/tokens.dart';
import '../shared/observatory_ui.dart';

/// Crisp, pure-surface mobile Schedule timeline cards with honest temporal badges.
class MobileSessionCard extends StatelessWidget {
  const MobileSessionCard({
    super.key, required this.session, required this.onTap,
    this.compactTimeline = false, this.isLive = false,
  });

  final ResolvedClassSession session;
  final VoidCallback onTap;
  final bool compactTimeline, isLive;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final secondaryInk = isDark ? c.inkSecondary : c.inkMuted;
    final accent = parseHexColor(session.colorHex);
    final isMoved = session.isMoved;
    final isCancelled = session.isCancelled;
    final typeLabel = session.slotType ?? 'Class';
    final room = formatRoomLabel(session.room);
    final badgeLabel = isCancelled ? 'Cancelled' : (isMoved ? 'Moved' : typeLabel);
    final badgeFg = isCancelled ? c.critical : (isMoved ? c.solarGold : secondaryInk);
    final badgeBg = isCancelled
        ? c.critical.withValues(alpha: 0.14)
        : (isMoved ? c.solarGold.withValues(alpha: 0.14) : c.surfaceElevated);
    final origStart = isMoved ? session.baseSlot?.startTime : null;
    final reason = session.exception?.reason;
    final subtitle = formatInlineCardMeta([typeLabel, room.isNotEmpty ? room : '—']);

    return ObservatoryInteractiveCard(
      onTap: onTap, haptic: true, borderRadius: ObservatoryRadius.card,
      borderColor: isLive ? c.liveCoral.withValues(alpha: 0.55) : c.hairline,
      backgroundColor: isLive ? c.liveCoral.withValues(alpha: isDark ? 0.08 : 0.04) : null,
      padding: EdgeInsets.fromLTRB(14, compactTimeline ? 11 : 13, 14, compactTimeline ? 11 : 13),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _CardHeader(
          compact: compactTimeline, dotColor: accent, timeText: '${session.startTime}–${session.endTime}',
          title: session.courseName, titleColor: isCancelled ? c.inkMuted : c.ink,
          strikeThrough: isCancelled, isLive: isLive,
          badge: _StatusBadge(label: badgeLabel, fg: badgeFg, bg: badgeBg),
        ),
        if (subtitle.isNotEmpty || origStart != null) ...[
          const SizedBox(height: 4),
          Row(children: [
            if (subtitle.isNotEmpty)
              Expanded(child: Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: secondaryInk))),
            if (origStart != null)
              Text('Was $origStart', style: ObservatoryType.mono(context, size: 11.5, color: c.inkMuted)),
          ]),
        ],
        if (reason != null && reason.isNotEmpty) ...[
          const SizedBox(height: 7),
          Divider(height: 1, color: c.hairline),
          const SizedBox(height: 6),
          Text('Exception: $reason', style: TextStyle(fontSize: 12, color: c.inkMuted)),
        ],
      ]),
    );
  }
}

class MobileScheduleExamCard extends StatelessWidget {
  const MobileScheduleExamCard({
    super.key, required this.assessment, required this.courseName, required this.onTap,
    this.courseColor, this.compactTimeline = false, this.isLive = false,
  });

  final Assessment assessment;
  final String courseName;
  final Color? courseColor;
  final VoidCallback onTap;
  final bool compactTimeline, isLive;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final secondaryInk = isDark ? c.inkSecondary : c.inkMuted;
    final kind = classifyAssessmentTime(assessment);
    final accent = courseColor ?? c.critical;
    final roomMeta = formatInlineCardMeta([courseName, formatRoomLabel(assessment.room)]);
    final isTimed = kind == EventTimeKind.timedBlock;
    final borderCol = isLive
        ? c.liveCoral.withValues(alpha: 0.60)
        : isTimed ? c.critical.withValues(alpha: 0.45)
        : (kind == EventTimeKind.timeTba ? c.solarGold.withValues(alpha: 0.45) : accent.withValues(alpha: 0.42));

    return ObservatoryInteractiveCard(
      onTap: onTap, haptic: true, borderRadius: ObservatoryRadius.card,
      borderColor: borderCol,
      backgroundColor: isLive ? c.liveCoral.withValues(alpha: isDark ? 0.08 : 0.04) : null,
      padding: EdgeInsets.fromLTRB(14, compactTimeline ? 11 : 13, 14, compactTimeline ? 11 : 13),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _CardHeader(
          compact: compactTimeline, dotColor: isTimed ? c.critical : accent,
          timeText: formatAssessmentTimeBadge(assessment),
          timeColor: kind == EventTimeKind.timeTba ? c.solarGold : c.ink,
          title: assessment.title, titleColor: c.ink, isLive: isLive,
          badge: _ExamTypeBadge(label: assessment.type.label, isTimed: isTimed, secondaryInk: secondaryInk),
        ),
        const SizedBox(height: 5),
        Row(children: [
          Expanded(child: Text(roomMeta, maxLines: 1, overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: secondaryInk))),
          const SizedBox(width: 8),
          Text(assessment.source.label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: c.inkMuted)),
        ]),
      ]),
    );
  }
}

class MobileCustomEventCard extends StatelessWidget {
  const MobileCustomEventCard({
    super.key, required this.event, required this.onTap,
    this.compactTimeline = false, this.isLive = false,
  });

  final CustomCalendarEvent event;
  final VoidCallback onTap;
  final bool compactTimeline, isLive;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final secondaryInk = isDark ? c.inkSecondary : c.inkMuted;
    final details = formatInlineCardMeta([formatRoomLabel(event.room), event.notes]);

    return ObservatoryInteractiveCard(
      onTap: onTap, haptic: true, borderRadius: ObservatoryRadius.card,
      borderColor: isLive ? c.liveCoral.withValues(alpha: 0.60) : c.eventAccent.withValues(alpha: 0.45),
      backgroundColor: isLive ? c.liveCoral.withValues(alpha: isDark ? 0.08 : 0.04) : null,
      padding: EdgeInsets.fromLTRB(14, compactTimeline ? 11 : 13, 14, compactTimeline ? 11 : 13),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _CardHeader(
          compact: compactTimeline, dotColor: c.eventAccent,
          timeText: formatCustomEventTimeBadge(event),
          title: event.title, titleColor: c.ink, isLive: isLive,
          badge: _StatusBadge(label: 'Personal', fg: c.eventAccent, bg: c.eventAccent.withValues(alpha: 0.14)),
        ),
        if (details.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(details, maxLines: 2, overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: secondaryInk)),
        ],
      ]),
    );
  }
}

class _CardHeader extends StatelessWidget {
  const _CardHeader({
    required this.compact, required this.dotColor, required this.timeText,
    required this.title, required this.titleColor, required this.isLive, required this.badge,
    this.timeColor, this.strikeThrough = false,
  });

  final bool compact, isLive, strikeThrough;
  final Color dotColor, titleColor;
  final Color? timeColor;
  final String timeText, title;
  final Widget badge;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final titleWidget = Text(
      title, maxLines: compact ? 2 : null, overflow: compact ? TextOverflow.ellipsis : null,
      style: TextStyle(
        fontSize: compact ? 15 : 15.5, fontWeight: FontWeight.w800, color: titleColor,
        decoration: strikeThrough ? TextDecoration.lineThrough : null,
      ),
    );
    if (compact) {
      return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: titleWidget),
        const SizedBox(width: 8),
        if (isLive) ...[const _LiveNowPill(), const SizedBox(width: 6)],
        badge,
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Container(width: 8, height: 8, decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle)),
        const SizedBox(width: 7),
        Text(timeText, style: ObservatoryType.mono(context, size: 12.5, weight: FontWeight.w700, color: timeColor ?? c.ink)),
        const Spacer(),
        if (isLive) ...[const _LiveNowPill(), const SizedBox(width: 6)],
        badge,
      ]),
      const SizedBox(height: 8),
      titleWidget,
    ]);
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.label, required this.fg, required this.bg});
  final String label;
  final Color fg, bg;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(color: bg, borderRadius: ObservatoryRadius.pill),
    child: Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: fg)),
  );
}

class _ExamTypeBadge extends StatelessWidget {
  const _ExamTypeBadge({required this.label, required this.isTimed, required this.secondaryInk});
  final String label;
  final bool isTimed;
  final Color secondaryInk;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: isTimed ? ObservatorySkyTokens.goldPillFill : context.obs.surfaceElevated,
      borderRadius: ObservatoryRadius.pill,
      border: isTimed ? null : Border.all(color: context.obs.hairline),
    ),
    child: Text(label, style: TextStyle(
      fontSize: 11, fontWeight: FontWeight.w800,
      color: isTimed ? ObservatorySkyTokens.goldPillInk : secondaryInk,
    )),
  );
}

class _LiveNowPill extends StatelessWidget {
  const _LiveNowPill();

  @override
  Widget build(BuildContext context) {
    final onCoral = Theme.of(context).brightness == Brightness.dark ? ObservatorySkyTokens.goldPillInk : Colors.white;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(color: context.obs.liveCoral, borderRadius: ObservatoryRadius.pill),
      child: Text('Now', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: onCoral)),
    );
  }
}
