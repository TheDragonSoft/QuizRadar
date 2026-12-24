import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/app_controller.dart';
import '../../theme/tokens.dart';

/// Moodle connector card (`UC-05.1`, `05.2`, `05.5`) supporting Password +
/// Security Key login, `AuthExpired` recovery, disconnect cleanup options,
/// and restoring ignored Moodle courses.
class SettingsMoodleCard extends ConsumerStatefulWidget {
  const SettingsMoodleCard({super.key, required this.onStatus});
  final ValueChanged<String> onStatus;

  @override
  ConsumerState<SettingsMoodleCard> createState() => _SettingsMoodleCardState();
}

class _SettingsMoodleCardState extends ConsumerState<SettingsMoodleCard> {
  final _urlCtrl = TextEditingController();
  final _userCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _tokenCtrl = TextEditingController();
  bool _useToken = false;
  bool _busy = false;
  bool _seededUrl = false;
  Set<int> _ignoredIds = const {};

  @override
  void initState() {
    super.initState();
    _loadIgnored();
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    _userCtrl.dispose();
    _passCtrl.dispose();
    _tokenCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadIgnored() async {
    final ids = await ref.read(localStoreProvider).loadIgnoredMoodleCourseIds();
    if (mounted) setState(() => _ignoredIds = ids);
  }

  Future<void> _connect() async {
    setState(() => _busy = true);
    try {
      if (_useToken) {
        await ref.read(appControllerProvider.notifier).connectMoodleWithToken(
          baseUrl: _urlCtrl.text,
          token: _tokenCtrl.text,
        );
        if (!mounted) return;
        _tokenCtrl.clear();
      } else {
        await ref.read(appControllerProvider.notifier).connectMoodle(
          baseUrl: _urlCtrl.text,
          username: _userCtrl.text,
          password: _passCtrl.text,
        );
        if (!mounted) return;
        _passCtrl.clear();
      }
      widget.onStatus('Connected and synced Moodle.');
    } catch (e) {
      if (mounted) widget.onStatus('Moodle error: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _disconnect() async {
    var removeOnly = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: const Text('Disconnect Moodle?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Your Moodle token will be removed from secure storage. Manual items, overrides, and timetable slots stay intact.'),
              const SizedBox(height: 10),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: removeOnly,
                onChanged: (v) => setState(() => removeOnly = v ?? false),
                title: const Text('Also remove Moodle-only assessments', style: TextStyle(fontSize: 13.5)),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Disconnect')),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final removed = await ref.read(appControllerProvider.notifier).disconnectMoodle(removeMoodleOnlyItems: removeOnly);
    if (!mounted) return;
    final noun = removed == 1 ? 'assessment' : 'assessments';
    widget.onStatus(removeOnly ? 'Disconnected Moodle and removed $removed Moodle-only $noun.' : 'Disconnected Moodle. Synced items kept on this device.');
  }

  Future<void> _restoreIgnored(int moodleId) async {
    final next = Set<int>.from(_ignoredIds)..remove(moodleId);
    await ref.read(localStoreProvider).setIgnoredMoodleCourseIds(next);
    if (!mounted) return;
    setState(() => _ignoredIds = next);
    widget.onStatus('Moodle course #$moodleId will sync again on next refresh.');
  }

  @override
  Widget build(BuildContext context) {
    final appState = ref.watch(appControllerProvider).value ?? const AppState();
    final c = context.obs;
    if (!_seededUrl && appState.moodleUrl != null && appState.moodleUrl!.isNotEmpty) {
      _urlCtrl.text = appState.moodleUrl!;
      _seededUrl = true;
    }

    final needsReconnect = appState.moodleAuthExpired;
    final statusColor = needsReconnect
        ? c.critical
        : (appState.moodleConnected ? c.calm : c.inkMuted);
    final statusLabel = needsReconnect
        ? 'Session expired'
        : (appState.moodleConnected
              ? (appState.moodleSiteName ?? 'Connected')
              : 'Not connected');

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('Moodle', style: Theme.of(context).textTheme.titleMedium),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.14),
                    borderRadius: ObservatoryRadius.pill,
                  ),
                  child: Text(
                    statusLabel,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: statusColor,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (appState.moodleConnected && !needsReconnect)
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: appState.isSyncing
                        ? null
                        : () => ref.read(appControllerProvider.notifier).syncAllSources(),
                    icon: const Icon(Icons.sync_rounded, size: 16),
                    label: Text(appState.isSyncing ? 'Syncing…' : 'Sync now'),
                  ),
                  OutlinedButton(
                    onPressed: _disconnect,
                    child: const Text('Disconnect'),
                  ),
                ],
              )
            else ...[
              if (needsReconnect)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(
                    'Your Moodle session expired. Re-enter credentials or paste a fresh Security Key.',
                    style: TextStyle(fontSize: 12.5, color: c.critical),
                  ),
                ),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('Password')),
                  ButtonSegment(value: true, label: Text('Security Key (SSO)')),
                ],
                selected: {_useToken},
                onSelectionChanged: (s) => setState(() => _useToken = s.first),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _urlCtrl,
                decoration: const InputDecoration(
                  labelText: 'Moodle URL',
                  hintText: 'https://e-learning.youruni.edu',
                ),
              ),
              const SizedBox(height: 10),
              if (_useToken)
                TextField(
                  controller: _tokenCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Moodle Mobile Security Key',
                    hintText: 'From Moodle Preferences → Security keys',
                  ),
                )
              else
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    SizedBox(
                      width: 220,
                      child: TextField(
                        controller: _userCtrl,
                        decoration: const InputDecoration(labelText: 'Username'),
                      ),
                    ),
                    SizedBox(
                      width: 220,
                      child: TextField(
                        controller: _passCtrl,
                        obscureText: true,
                        decoration: const InputDecoration(labelText: 'Password'),
                      ),
                    ),
                  ],
                ),
              const SizedBox(height: 12),
              Row(
                children: [
                  FilledButton(
                    onPressed: _busy ? null : _connect,
                    child: Text(
                      _busy
                          ? 'Connecting…'
                          : (needsReconnect ? 'Reconnect Moodle' : 'Connect Moodle'),
                    ),
                  ),
                  if (needsReconnect) ...[
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: _disconnect,
                      child: const Text('Disconnect'),
                    ),
                  ],
                ],
              ),
            ],
            if (_ignoredIds.isNotEmpty) ...[
              const SizedBox(height: 14),
              Divider(color: c.hairline),
              const SizedBox(height: 8),
              Text(
                'Ignored Moodle courses',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.ink),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final id in _ignoredIds)
                    InputChip(
                      label: Text('Course #$id', style: ObservatoryType.mono(context, size: 11.5)),
                      onDeleted: () => _restoreIgnored(id),
                      deleteButtonTooltipMessage: 'Restore Moodle course #$id',
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
