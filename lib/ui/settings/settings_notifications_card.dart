import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/app_controller.dart';
import '../../theme/tokens.dart';

/// Local notifications & exam alerts configuration card in Settings.
class SettingsNotificationsCard extends ConsumerStatefulWidget {
  const SettingsNotificationsCard({super.key, required this.onStatus});
  final ValueChanged<String> onStatus;

  @override
  ConsumerState<SettingsNotificationsCard> createState() =>
      _SettingsNotificationsCardState();
}

class _SettingsNotificationsCardState
    extends ConsumerState<SettingsNotificationsCard> {
  bool _sendingTest = false;

  Future<void> _sendTest() async {
    setState(() => _sendingTest = true);
    try {
      final ok = await ref.read(appControllerProvider.notifier).sendTestAlert();
      widget.onStatus(
        ok
            ? 'Test alert sent! Check your notification shade or taskbar.'
            : 'Notification permission was denied by the OS.',
      );
    } catch (e) {
      widget.onStatus('Could not send alert: $e');
    } finally {
      if (mounted) setState(() => _sendingTest = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final appState = ref.watch(appControllerProvider).value ?? const AppState();
    final c = context.obs;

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
                OutlinedButton.icon(
                  onPressed: _sendingTest ? null : _sendTest,
                  icon: const Icon(Icons.notifications_active_outlined, size: 15),
                  label: Text(_sendingTest ? 'Sending…' : 'Test alert'),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Local OS notifications on Android and Windows — no push servers.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 10),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              value: appState.examRemindersEnabled,
              onChanged: (v) => ref
                  .read(appControllerProvider.notifier)
                  .setExamRemindersEnabled(v),
              title: Text(
                'Exam & deadline reminders',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  color: c.ink,
                ),
              ),
              subtitle: Text(
                'Heads-up 24 hours before (plus 2 hours before when a time is known).',
                style: TextStyle(fontSize: 12, color: c.inkMuted),
              ),
            ),
            Divider(color: c.hairline, height: 12),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              value: appState.changeAlertsEnabled,
              onChanged: (v) => ref
                  .read(appControllerProvider.notifier)
                  .setChangeAlertsEnabled(v),
              title: Text(
                'Live sync change alerts',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  color: c.ink,
                ),
              ),
              subtitle: Text(
                'Notify when Moodle posts new grades, shifts a deadline, or a professor emails.',
                style: TextStyle(fontSize: 12, color: c.inkMuted),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
