import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';

/// Compact interactive month calendar for the desktop sidebar (inspired by v5),
/// showing red/amber indicator dots on dates with scheduled assessments.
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
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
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
      if (a.dateIso == null) continue;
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
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: c.ink,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            _MiniNavBtn(
              icon: Icons.chevron_left_rounded,
              tooltip: 'Previous month',
              onTap: () => setState(
                () => _month = DateTime.utc(_month.year, _month.month - 1, 1),
              ),
            ),
            _MiniNavBtn(
              icon: Icons.chevron_right_rounded,
              tooltip: 'Next month',
              onTap: () => setState(
                () => _month = DateTime.utc(_month.year, _month.month + 1, 1),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            for (final d in _dow)
              Expanded(
                child: Center(
                  child: Text(
                    d,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: c.inkMuted,
                    ),
                  ),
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
                  _buildCell(
                    context,
                    row * 7 + col - firstDow + 1,
                    daysInMonth,
                    todayIso,
                    datesWithUrgent,
                    datesWithAny,
                  ),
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
        onTap: () => widget.onSelectDate(
          DateTime(date.year, date.month, date.day),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 1),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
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
                              : c.inkMuted.withValues(alpha: 0.78),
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
  const _MiniNavBtn({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Tooltip(
        message: tooltip,
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: Icon(icon, size: 16, color: c.inkMuted),
        ),
      ),
    );
  }
}

/// Compact "This week" assessment preview card for the desktop sidebar.
class WeekSidebarPreview extends StatelessWidget {
  const WeekSidebarPreview({
    super.key,
    required this.appState,
    required this.onSelectAssessment,
  });

  final AppState appState;
  final ValueChanged<Assessment> onSelectAssessment;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final now = DateTime.now();
    final allWeekItems = appState
        .radarAssessments(now)
        .where((a) {
          final d = a.daysUntil(now);
          return d != null && d >= 0 && d <= 7;
        })
        .toList();
    final visibleItems = allWeekItems.take(4).toList();
    final overflowCount = allWeekItems.length - visibleItems.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.bolt_rounded, size: 14, color: c.accent),
            const SizedBox(width: 5),
            Expanded(
              child: Text(
                "Week's Assessments",
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: c.ink,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (allWeekItems.isNotEmpty)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: c.accentSoft,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  '${allWeekItems.length}',
                  style: ObservatoryType.mono(
                    context,
                    size: 10.5,
                    weight: FontWeight.w600,
                    color: c.accent,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (visibleItems.isEmpty)
          Text(
            'Nothing due in the next 7 days.',
            style: TextStyle(fontSize: 11.5, color: c.inkMuted),
          )
        else ...[
          for (final a in visibleItems)
            Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: _WeekMiniItem(
                assessment: a,
                course: appState.schedule.findCourse(a.courseId),
                onTap: () => onSelectAssessment(a),
              ),
            ),
          if (overflowCount > 0)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                '+$overflowCount more this week',
                style: TextStyle(fontSize: 11, color: c.inkMuted),
              ),
            ),
        ],
      ],
    );
  }
}

class _WeekMiniItem extends StatelessWidget {
  const _WeekMiniItem({
    required this.assessment,
    required this.course,
    required this.onTap,
  });

  final Assessment assessment;
  final Course? course;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final dotColor = parseHexColor(course?.colorHex ?? '#2563EB');

    return Material(
      color: c.surface,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: c.hairline),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: dotColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      course?.name ?? assessment.courseId ?? assessment.type.label,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: c.ink,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                assessment.title,
                style: TextStyle(fontSize: 11.5, color: c.inkMuted),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 2),
              Text(
                '${assessment.dateIso ?? '—'}${assessment.startTime != null ? ' · ${assessment.startTime}' : ''}',
                style: ObservatoryType.mono(context, size: 10),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
