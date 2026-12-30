import 'package:flutter/material.dart';

import '../../theme/tokens.dart';
import '../shared/observatory_ui.dart';

/// Day pill, astronomical empty-day card, and no-classes banner helpers.
class MobileScheduleDayPill extends StatelessWidget {
  const MobileScheduleDayPill({
    super.key,
    required this.date,
    required this.label,
    required this.active,
    required this.hasClass,
    required this.hasExam,
    required this.hasEvent,
    required this.onTap,
    this.isToday = false,
  });

  final DateTime date;
  final String label;
  final bool active, hasClass, hasExam, hasEvent, isToday;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = active
        ? c.accent
        : (isDark ? c.surfaceElevated.withValues(alpha: 0.92) : c.surface.withValues(alpha: 0.94));
    final fg = active ? Theme.of(context).colorScheme.onPrimary : c.inkSecondary;
    final borderColor = active ? c.accent : (isToday ? c.accent : (isDark ? c.hairlineStrong : c.hairline));
    final hasAnyDot = hasClass || hasExam || hasEvent;
    final semLabel = [
      '$label ${date.day}',
      if (isToday) 'Today',
      if (hasClass) 'has classes',
      if (hasExam) 'has exams',
      if (hasEvent) 'has events',
    ].join(', ');

    return Semantics(
      selected: active,
      button: true,
      label: semLabel,
      child: AnimatedContainer(
        duration: ObservatoryMotion.resolve(context, ObservatoryMotion.fast),
        curve: ObservatoryMotion.morphCurve,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: ObservatoryRadius.sheet,
          border: Border.all(color: borderColor, width: !active && isToday ? 1.5 : 1.0),
        ),
        child: Material(
          type: MaterialType.transparency,
          borderRadius: ObservatoryRadius.sheet,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            borderRadius: ObservatoryRadius.sheet,
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: ObservatoryTouch.mobileMin),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(label, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: !active && isToday ? c.accent : fg)),
                    const SizedBox(height: 2),
                    Text('${date.day}', style: ObservatoryType.mono(context, size: 13.5, weight: FontWeight.w800, color: !active && isToday ? c.accent : fg)),
                    const SizedBox(height: 4),
                    SizedBox(
                      height: 8,
                      child: hasAnyDot
                          ? Container(
                              padding: active ? const EdgeInsets.symmetric(horizontal: 4, vertical: 1.5) : EdgeInsets.zero,
                              decoration: active ? BoxDecoration(color: c.surface.withValues(alpha: 0.92), borderRadius: ObservatoryRadius.pill) : null,
                              child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
                                if (hasClass) _Dot(c.accent),
                                if (hasExam) _Dot(c.critical),
                                if (hasEvent) _Dot(c.eventAccent),
                              ]),
                            )
                          : const SizedBox.shrink(),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot(this.color);
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
    width: 4.5, height: 4.5,
    margin: const EdgeInsets.symmetric(horizontal: 1.25),
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}

/// Astronomical empty-day / empty-timetable card backed by [ObservatoryEmptyState].
class MobileScheduleEmptyCard extends StatelessWidget {
  const MobileScheduleEmptyCard({
    super.key, required this.title, required this.body,
    required this.isReadOnly, required this.onImport, required this.onAddSlot,
  });

  final String title, body;
  final bool isReadOnly;
  final VoidCallback onImport, onAddSlot;

  @override
  Widget build(BuildContext context) => ObservatoryEmptyState(
    emblem: ObservatoryEmptyEmblemKind.scheduleClearDay,
    title: title, body: body, compact: true,
    primaryAction: isReadOnly ? null : FilledButton(
      style: FilledButton.styleFrom(minimumSize: const Size(0, ObservatoryTouch.mobileMin)),
      onPressed: onImport, child: const Text('Import timetable'),
    ),
    secondaryAction: isReadOnly ? null : OutlinedButton(
      style: OutlinedButton.styleFrom(minimumSize: const Size(0, ObservatoryTouch.mobileMin)),
      onPressed: onAddSlot, child: const Text('Add class slot'),
    ),
  );
}

/// Slim dismissible banner shown when exams/events exist without weekly class slots.
class ScheduleNoClassesBanner extends StatelessWidget {
  const ScheduleNoClassesBanner({
    super.key, required this.onImport, this.onDismiss, this.compact = false,
  });

  final VoidCallback onImport;
  final VoidCallback? onDismiss;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return Container(
      width: double.infinity,
      padding: compact ? const EdgeInsets.fromLTRB(12, 6, 6, 6) : const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
      decoration: compact
          ? BoxDecoration(color: c.surface, borderRadius: ObservatoryRadius.card, border: Border.all(color: c.hairline))
          : BoxDecoration(color: c.surfaceElevated, border: Border(bottom: BorderSide(color: c.hairline))),
      child: Row(children: [
        Expanded(child: Text('No weekly classes added yet.', style: TextStyle(fontSize: 12.5, color: c.inkSecondary))),
        TextButton(
          style: TextButton.styleFrom(
            minimumSize: Size(0, compact ? ObservatoryTouch.mobileMin : 36),
            tapTargetSize: compact ? MaterialTapTargetSize.padded : MaterialTapTargetSize.shrinkWrap,
          ),
          onPressed: onImport, child: const Text('Import timetable'),
        ),
        if (onDismiss != null)
          IconButton(
            tooltip: 'Dismiss',
            constraints: BoxConstraints(minWidth: compact ? ObservatoryTouch.mobileMin : 36, minHeight: compact ? ObservatoryTouch.mobileMin : 36),
            padding: EdgeInsets.zero, onPressed: onDismiss,
            icon: Icon(Icons.close_rounded, size: 16, color: c.inkMuted),
          ),
      ]),
    );
  }
}
