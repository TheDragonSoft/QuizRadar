import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../platform/quiet_hours_config.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../shared/busy_label.dart';
import 'settings_quiet_hours_section.dart';

/// Local notifications, Quiet Hours, Morning Digest, and denied-permission
/// status card (`UC-09.3`–`09.6`).
class SettingsNotificationsCard extends ConsumerStatefulWidget {
  const SettingsNotificationsCard({
    super.key,
    required this.onStatus,
    this.permissionDeniedOverride,
  });

  final ValueChanged<String> onStatus;
  final bool? permissionDeniedOverride;

  @override
  ConsumerState<SettingsNotificationsCard> createState() =>
      _SettingsNotificationsCardState();
}

class _SettingsNotificationsCardState
    extends ConsumerState<SettingsNotificationsCard>
    with WidgetsBindingObserver {
  bool _sendingTest = false;
  bool _permissionDenied = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkPermissionSilently();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkPermissionSilently();
    }
  }

  Future<void> _checkPermissionSilently() async {
    if (!mounted) return;
    if (widget.permissionDeniedOverride != null) {
      setState(() => _permissionDenied = widget.permissionDeniedOverride!);
      return;
    }
    final enabled = await ref
        .read(settingsNotifierProvider.notifier)
        .areNotificationsEnabled();
    if (mounted) setState(() => _permissionDenied = !enabled);
  }

  Future<void> _sendTest() async {
    setState(() => _sendingTest = true);
    try {
      final ok = await ref.read(appControllerProvider.notifier).sendTestAlert();
      if (!mounted) return;
      setState(() => _permissionDenied = !ok);
      widget.onStatus(
        ok
            ? 'Test alert sent. Check your notification shade or taskbar.'
            : 'System notifications are off. Allow QuizRadar notifications in OS Settings.',
      );
    } catch (_) {
      if (mounted) widget.onStatus('Could not send a test alert right now.');
    } finally {
      if (mounted) setState(() => _sendingTest = false);
    }
  }

  Future<void> _requestAgain() async {
    final ok = await ref.read(notificationServiceProvider).requestPermission();
    if (!mounted) return;
    setState(() => _permissionDenied = !ok);
    widget.onStatus(
      ok
          ? 'Notifications enabled.'
          : 'Open system settings for QuizRadar to allow notifications.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final (examRemindersEnabled, changeAlertsEnabled, quietHours) = ref.watch(
      settingsNotifierProvider.select((s) => (
        s.valueOrNull?.examRemindersEnabled ?? true,
        s.valueOrNull?.changeAlertsEnabled ?? true,
        s.valueOrNull?.quietHours ?? const QuietHoursConfig(),
      )),
    );
    final c = context.obs;
    final denied = widget.permissionDeniedOverride ?? _permissionDenied;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Alerts & reminders',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
                  onPressed: _sendingTest ? null : _sendTest,
                  child: _sendingTest
                      ? const BusyLabel('Sending…')
                      : const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.notifications_active_outlined, size: 15),
                            SizedBox(width: 6),
                            Text('Test alert'),
                          ],
                        ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Local OS notifications on Android and Windows — no push servers.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (denied) ...[
              const SizedBox(height: 12),
              Semantics(
                liveRegion: true,
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: c.solarGold.withValues(alpha: 0.14),
                    borderRadius: ObservatoryRadius.chip,
                    border: Border.all(color: c.solarGold.withValues(alpha: 0.45)),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.notifications_off_outlined, size: 18, color: c.high),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'System notifications are off. Allow notifications to receive reminders.',
                          style: TextStyle(fontSize: 12.5, color: c.ink),
                        ),
                      ),
                      TextButton(
                        style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
                        onPressed: _requestAgain,
                        child: const Text('Allow'),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: 10),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              value: examRemindersEnabled,
              onChanged: (v) async {
                await ref.read(appControllerProvider.notifier).setExamRemindersEnabled(v);
                await _checkPermissionSilently();
              },
              title: Text(
                'Exam & deadline reminders',
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: c.ink),
              ),
              subtitle: Text(
                'Reminders cancel automatically once submitted or dismissed.',
                style: TextStyle(fontSize: 12, color: c.inkMuted),
              ),
            ),
            Divider(color: c.hairline, height: 12),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              value: changeAlertsEnabled,
              onChanged: (v) async {
                await ref.read(appControllerProvider.notifier).setChangeAlertsEnabled(v);
                await _checkPermissionSilently();
              },
              title: Text(
                'Live sync change alerts',
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: c.ink),
              ),
              subtitle: Text(
                'Grouped updates when Moodle posts grades, shifts a deadline, or a professor emails.',
                style: TextStyle(fontSize: 12, color: c.inkMuted),
              ),
            ),
            SettingsQuietHoursSection(
              config: quietHours,
              remindersEnabled: examRemindersEnabled,
              onChanged: (cfg) => ref.read(settingsNotifierProvider.notifier).setQuietHours(cfg),
            ),
          ],
        ),
      ),
    );
  }
}
