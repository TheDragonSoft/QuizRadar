import 'package:flutter/material.dart';

import '../../platform/notification_planner.dart';
import '../../theme/tokens.dart';

/// Quiet Hours & Reminder Tier controls embedded inside
/// `SettingsNotificationsCard` (`UC-09.3`, `UC-09.4`).
class SettingsQuietHoursSection extends StatelessWidget {
  const SettingsQuietHoursSection({
    super.key,
    required this.config,
    required this.remindersEnabled,
    required this.onChanged,
  });

  final QuietHoursConfig config;
  final bool remindersEnabled;
  final ValueChanged<QuietHoursConfig> onChanged;

  Future<void> _pickTime(
    BuildContext context, {
    required String currentHm,
    required ValueChanged<String> onPicked,
  }) async {
    final parsed = NotificationPlanner.parseHm(currentHm) ?? (23, 0);
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: parsed.$1, minute: parsed.$2),
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (picked == null || !context.mounted) return;
    final hh = picked.hour.toString().padLeft(2, '0');
    final mm = picked.minute.toString().padLeft(2, '0');
    onPicked('$hh:$mm');
  }

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (remindersEnabled) ...[
          Divider(color: c.hairline, height: 14),
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 6),
            child: Text(
              'Reminder timing',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.ink),
            ),
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            controlAffinity: ListTileControlAffinity.leading,
            value: config.enable48hExams,
            onChanged: (v) => onChanged(config.copyWith(enable48hExams: v ?? true)),
            title: const Text('48 hours before', style: TextStyle(fontSize: 13)),
            subtitle: Text('Midterms and finals only', style: TextStyle(fontSize: 11.5, color: c.inkMuted)),
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            controlAffinity: ListTileControlAffinity.leading,
            value: config.enable24h,
            onChanged: (v) => onChanged(config.copyWith(enable24h: v ?? true)),
            title: const Text('24 hours before', style: TextStyle(fontSize: 13)),
            subtitle: Text('Fires at 09:00 if no exact start time is listed', style: TextStyle(fontSize: 11.5, color: c.inkMuted)),
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            controlAffinity: ListTileControlAffinity.leading,
            value: config.enable2h,
            onChanged: (v) => onChanged(config.copyWith(enable2h: v ?? true)),
            title: const Text('2 hours before', style: TextStyle(fontSize: 13)),
            subtitle: Text('Timed exams only', style: TextStyle(fontSize: 11.5, color: c.inkMuted)),
          ),
        ],
        Divider(color: c.hairline, height: 14),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          value: config.enabled,
          onChanged: (v) => onChanged(config.copyWith(enabled: v)),
          title: Text(
            'Quiet hours & morning digest',
            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: c.ink),
          ),
          subtitle: Text(
            'Hold overnight sync alerts and deliver one summary when quiet hours end.',
            style: TextStyle(fontSize: 12, color: c.inkMuted),
          ),
        ),
        if (config.enabled) ...[
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: _TimePickerTile(
                  label: 'Quiet starts',
                  valueHm: config.startHm,
                  onTap: () => _pickTime(
                    context,
                    currentHm: config.startHm,
                    onPicked: (hm) => onChanged(config.copyWith(startHm: hm)),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _TimePickerTile(
                  label: 'Quiet ends',
                  valueHm: config.endHm,
                  onTap: () => _pickTime(
                    context,
                    currentHm: config.endHm,
                    onPicked: (hm) => onChanged(config.copyWith(endHm: hm)),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            controlAffinity: ListTileControlAffinity.leading,
            value: config.allowUrgent2hBypass,
            onChanged: (v) => onChanged(config.copyWith(allowUrgent2hBypass: v ?? true)),
            title: const Text('Allow urgent reminders (< 2h)', style: TextStyle(fontSize: 13)),
            subtitle: Text(
              'Lets critical 2-hour exam reminders through during quiet hours.',
              style: TextStyle(fontSize: 11.5, color: c.inkMuted),
            ),
          ),
        ],
      ],
    );
  }
}

class _TimePickerTile extends StatelessWidget {
  const _TimePickerTile({
    required this.label,
    required this.valueHm,
    required this.onTap,
  });

  final String label;
  final String valueHm;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return Semantics(
      button: true,
      label: '$label time $valueHm',
      child: Material(
        color: c.surfaceElevated,
        borderRadius: ObservatoryRadius.chip,
        child: InkWell(
          onTap: onTap,
          borderRadius: ObservatoryRadius.chip,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                borderRadius: ObservatoryRadius.chip,
                border: Border.all(color: c.hairline),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(label, style: TextStyle(fontSize: 11.5, color: c.inkMuted)),
                        Text(
                          valueHm,
                          style: ObservatoryType.mono(context, size: 14, weight: FontWeight.w700, color: c.ink),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.schedule_rounded, size: 17, color: c.accent),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
