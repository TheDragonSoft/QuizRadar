import 'package:flutter/material.dart';

import '../../theme/tokens.dart';

/// Day pill, mini chip button, and empty-day card helpers for MobileScheduleView.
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
  });

  final DateTime date;
  final String label;
  final bool active, hasClass, hasExam, hasEvent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = active
        ? c.accent
        : (isDark ? const Color(0xEB0D121D) : Colors.white.withValues(alpha: 0.94));
    final fg = active
        ? (isDark ? const Color(0xFF05070C) : Colors.white)
        : (isDark ? const Color(0xFFCBD5E1) : const Color(0xFF334155));
    final border = active ? c.accent : (isDark ? const Color(0xFF222F46) : c.hairline);

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(15),
      child: InkWell(
        borderRadius: BorderRadius.circular(15),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(15),
            border: Border.all(color: border),
          ),
          child: Column(
            children: [
              Text(label, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: fg)),
              const SizedBox(height: 3),
              Text(
                '${date.day}',
                style: ObservatoryType.mono(context, size: 13.5, weight: FontWeight.w800, color: fg),
              ),
              const SizedBox(height: 4),
              SizedBox(
                height: 5,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (hasClass) _Dot(active ? fg : c.accent),
                    if (hasExam) _Dot(active ? fg : c.critical),
                    if (hasEvent) _Dot(active ? fg : c.eventAccent),
                  ],
                ),
              ),
            ],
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
    width: 4.5,
    height: 4.5,
    margin: const EdgeInsets.symmetric(horizontal: 1.5),
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}

class MobileScheduleChipBtn extends StatelessWidget {
  const MobileScheduleChipBtn({super.key, required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return Material(
      color: c.surface,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4.5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: c.hairline),
          ),
          child: Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: c.inkMuted)),
        ),
      ),
    );
  }
}

class MobileScheduleEmptyCard extends StatelessWidget {
  const MobileScheduleEmptyCard({
    super.key,
    required this.title,
    required this.body,
    required this.isReadOnly,
    required this.onImport,
    required this.onAddSlot,
  });

  final String title, body;
  final bool isReadOnly;
  final VoidCallback onImport, onAddSlot;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: c.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: c.ink)),
          const SizedBox(height: 5),
          Text(body, style: TextStyle(fontSize: 12.5, color: c.inkMuted)),
          if (!isReadOnly) ...[
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton(onPressed: onImport, child: const Text('Import timetable')),
                OutlinedButton(onPressed: onAddSlot, child: const Text('Add class slot')),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
