import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../core/util/date_formatters.dart';
import '../../theme/tokens.dart';
import '../shared/observatory_ui.dart';

/// Type + Course dropdown row for [showAssessmentFormSheet].
class AssessmentTypeCourseRow extends StatelessWidget {
  const AssessmentTypeCourseRow({
    super.key, required this.type, required this.courseId, required this.courses,
    required this.onTypeChanged, required this.onCourseChanged,
  });

  final AssessmentType type;
  final String? courseId;
  final List<Course> courses;
  final ValueChanged<AssessmentType> onTypeChanged;
  final ValueChanged<String?> onCourseChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return Row(
      children: [
        Expanded(
          child: DropdownButtonFormField<AssessmentType>(
            isExpanded: true,
            initialValue: type,
            dropdownColor: c.surface,
            borderRadius: ObservatoryRadius.card,
            icon: Icon(Icons.keyboard_arrow_down_rounded, size: 18, color: c.inkMuted),
            decoration: const InputDecoration(labelText: 'Type'),
            items: [
              for (final t in AssessmentType.values)
                DropdownMenuItem(value: t, child: Text(t.label, overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (v) { if (v != null) onTypeChanged(v); },
          ),
        ),
        if (courses.isNotEmpty) ...[
          const SizedBox(width: 10),
          Expanded(
            child: DropdownButtonFormField<String?>(
              isExpanded: true,
              initialValue: courses.any((x) => x.id == courseId) ? courseId : null,
              dropdownColor: c.surface,
              borderRadius: ObservatoryRadius.card,
              icon: Icon(Icons.keyboard_arrow_down_rounded, size: 18, color: c.inkMuted),
              decoration: const InputDecoration(labelText: 'Course'),
              items: [
                const DropdownMenuItem<String?>(value: null, child: Text('None')),
                for (final crs in courses)
                  DropdownMenuItem<String?>(
                    value: crs.id,
                    child: Text(crs.displayName, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: onCourseChanged,
            ),
          ),
        ],
      ],
    );
  }
}

/// Native date picker field + quick date chips (`Today`, `Tomorrow`, `Next week`)
/// and a `>= 48dp` Clear button so unknown dates honestly remain `—`.
class AssessmentDatePickerField extends StatelessWidget {
  const AssessmentDatePickerField({
    super.key, required this.dateIso, required this.onPickDate,
    required this.onQuickSelect, required this.onClear,
  });

  final String? dateIso;
  final VoidCallback onPickDate;
  final ValueChanged<String> onQuickSelect;
  final VoidCallback onClear;

  static String toIsoDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final todayIso = toIsoDate(now);
    final tomorrowIso = toIsoDate(now.add(const Duration(days: 1)));
    final nextWeekIso = toIsoDate(now.add(const Duration(days: 7)));
    final display = dateIso == null ? kUnknownDisplay : formatHumanDate(dateIso, now: now);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _PickerTile(
          label: 'Date',
          value: display,
          hasValue: dateIso != null,
          icon: Icons.calendar_today_outlined,
          clearTooltip: 'Clear date',
          onTap: onPickDate,
          onClear: dateIso != null ? onClear : null,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            _QuickDateChip(
              label: 'Today',
              selected: dateIso == todayIso,
              onTap: () { ObservatoryHaptics.selection(); onQuickSelect(todayIso); },
            ),
            _QuickDateChip(
              label: 'Tomorrow',
              selected: dateIso == tomorrowIso,
              onTap: () { ObservatoryHaptics.selection(); onQuickSelect(tomorrowIso); },
            ),
            _QuickDateChip(
              label: 'Next week',
              selected: dateIso == nextWeekIso,
              onTap: () { ObservatoryHaptics.selection(); onQuickSelect(nextWeekIso); },
            ),
          ],
        ),
      ],
    );
  }
}

/// Native time picker tile with `>= 48dp` Clear button so unknown times remain `—`.
class AssessmentTimePickerField extends StatelessWidget {
  const AssessmentTimePickerField({
    super.key, required this.label, required this.time24h,
    required this.onPickTime, required this.onClear,
  });

  final String label;
  final String? time24h;
  final VoidCallback onPickTime;
  final VoidCallback onClear;

  static TimeOfDay? parseTimeOfDay(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final parts = raw.trim().split(':');
    if (parts.length != 2) return null;
    final h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) return null;
    return TimeOfDay(hour: h, minute: m);
  }

  static String formatTimeOfDay(TimeOfDay t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    return _PickerTile(
      label: label,
      value: time24h ?? kUnknownDisplay,
      hasValue: time24h != null,
      icon: Icons.schedule_rounded,
      clearTooltip: 'Clear ${label.toLowerCase()}',
      onTap: onPickTime,
      onClear: time24h != null ? onClear : null,
    );
  }
}

class _PickerTile extends StatelessWidget {
  const _PickerTile({
    required this.label, required this.value, required this.hasValue,
    required this.icon, required this.clearTooltip, required this.onTap, this.onClear,
  });

  final String label;
  final String value;
  final bool hasValue;
  final IconData icon;
  final String clearTooltip;
  final VoidCallback onTap;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return Container(
      decoration: BoxDecoration(
        color: c.surfaceElevated,
        borderRadius: ObservatoryRadius.chip,
        border: Border.all(color: c.hairlineStrong),
      ),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              button: true,
              label: '$label: $value',
              child: InkWell(
                borderRadius: ObservatoryRadius.chip,
                onTap: () { ObservatoryHaptics.selection(); onTap(); },
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: ObservatoryTouch.mobileMin),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(10, 6, onClear != null ? 0 : 10, 6),
                    child: Row(
                      children: [
                        Icon(icon, size: 17, color: hasValue ? c.accent : c.inkMuted),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: c.inkMuted)),
                              Text(
                                value,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: ObservatoryType.mono(
                                  context,
                                  size: 13,
                                  weight: hasValue ? FontWeight.w700 : FontWeight.w500,
                                  color: hasValue ? c.ink : c.inkMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (onClear != null)
            SizedBox(
              width: ObservatoryTouch.mobileMin,
              height: ObservatoryTouch.mobileMin,
              child: IconButton(
                tooltip: clearTooltip,
                onPressed: () { ObservatoryHaptics.selection(); onClear!(); },
                icon: Icon(Icons.close_rounded, size: 16, color: c.inkMuted),
              ),
            ),
        ],
      ),
    );
  }
}

class _QuickDateChip extends StatelessWidget {
  const _QuickDateChip({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        color: selected ? c.accentSoft : c.surface,
        shape: RoundedRectangleBorder(
          borderRadius: ObservatoryRadius.pill,
          side: BorderSide(color: selected ? c.accent : c.hairline),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: MediaQuery.sizeOf(context).width < 600 ? ObservatoryTouch.mobileMin : 36,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              child: Center(
                widthFactor: 1,
                child: Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: selected ? c.accent : c.inkMuted)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
