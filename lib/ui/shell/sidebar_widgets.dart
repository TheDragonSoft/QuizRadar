import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../theme/tokens.dart';

/// Compact interactive month calendar for the desktop sidebar,
/// showing urgent/scheduled indicator dots on dates with assessments.
class MiniMonthCalendar extends StatefulWidget {
  const MiniMonthCalendar({
    super.key,
    required this.assessments,
    required this.onSelectDate,
  });

  final List<Assessment> assessments;
  final ValueChanged<DateTime> onSelectDate;

  @override
  State<MiniMonthCalendar> createState() => _MiniMonthCalendarState();
}

class _MiniMonthCalendarState extends State<MiniMonthCalendar> {
  static const _months = [
    'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December',
  ];
  static const _dow = ['S', 'M', 'T', 'W', 'T', 'F', 'S'];

  late DateTime _month;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _month = DateTime.utc(now.year, now.month, 1);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final now = DateTime.now();
    final todayIso = _iso(now);

    final datesWithUrgent = <String>{};
    final datesWithAny = <String>{};
    for (final a in widget.assessments) {
      if (a.dateIso == null || a.effectiveLifecycleState == AssessmentLifecycleState.dismissed) {
        continue;
      }
      datesWithAny.add(a.dateIso!);
      final u = a.urgencyAt(now);
      if (u == UrgencyLevel.critical || u == UrgencyLevel.high) {
        datesWithUrgent.add(a.dateIso!);
      }
    }

    final firstDow = _month.weekday == DateTime.sunday ? 0 : _month.weekday;
    final daysInMonth = DateTime.utc(_month.year, _month.month + 1, 0).day;
    final totalCells = ((firstDow + daysInMonth + 6) ~/ 7) * 7;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '${_months[_month.month - 1]} ${_month.year}',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.ink),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            _MiniNavBtn(
              icon: Icons.chevron_left_rounded,
              tooltip: 'Previous month',
              onTap: () => setState(() => _month = DateTime.utc(_month.year, _month.month - 1, 1)),
            ),
            _MiniNavBtn(
              icon: Icons.chevron_right_rounded,
              tooltip: 'Next month',
              onTap: () => setState(() => _month = DateTime.utc(_month.year, _month.month + 1, 1)),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            for (final d in _dow)
              Expanded(
                child: Center(
                  child: Text(d, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: c.inkMuted)),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        for (var row = 0; row < totalCells ~/ 7; row++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 1),
            child: Row(
              children: [
                for (var col = 0; col < 7; col++)
                  _buildCell(context, row * 7 + col - firstDow + 1, daysInMonth, todayIso, datesWithUrgent, datesWithAny),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildCell(
    BuildContext context,
    int dayNum,
    int daysInMonth,
    String todayIso,
    Set<String> urgentDates,
    Set<String> anyDates,
  ) {
    final c = context.obs;
    final date = DateTime.utc(_month.year, _month.month, dayNum);
    final inMonth = dayNum >= 1 && dayNum <= daysInMonth;
    final iso = _iso(date);
    final isToday = iso == todayIso;
    final hasUrgent = urgentDates.contains(iso);
    final hasAny = anyDates.contains(iso);
    final scaledDay = MediaQuery.textScalerOf(context).scale(11).clamp(11.0, 19.0);
    final circleSize = scaledDay + 11.0;

    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(99),
        onTap: () => widget.onSelectDate(DateTime(date.year, date.month, date.day)),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 1),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: circleSize,
                height: circleSize,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: isToday ? c.accent : Colors.transparent,
                  shape: BoxShape.circle,
                ),
                padding: const EdgeInsets.all(2),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '${date.day}',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: isToday ? FontWeight.w700 : FontWeight.w500,
                      color: isToday
                          ? Theme.of(context).colorScheme.onPrimary
                          : inMonth
                              ? c.ink
                              : c.inkMuted.withValues(alpha: 0.72),
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                    maxLines: 1,
                  ),
                ),
              ),
              SizedBox(
                height: 4,
                child: hasAny
                    ? Center(
                        child: Container(
                          width: 4,
                          height: 4,
                          decoration: BoxDecoration(
                            color: hasUrgent ? c.critical : c.accent,
                            shape: BoxShape.circle,
                          ),
                        ),
                      )
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _iso(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

class _MiniNavBtn extends StatelessWidget {
  const _MiniNavBtn({required this.icon, required this.tooltip, required this.onTap});

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: ObservatoryRadius.chip,
    child: Tooltip(
      message: tooltip,
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Icon(icon, size: 16, color: context.obs.inkMuted),
      ),
    ),
  );
}
