import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../shared/busy_label.dart';
import '../shared/moodle_credentials_fields.dart';
import 'settings_source_dialogs.dart';

/// Moodle connector card (`UC-05.1`, `05.2`, `05.5`) supporting Password +
/// Security Key login, inline error UX, non-blocking background sync,
/// `AuthExpired` recovery, disconnect cleanup options, and ignored courses.
class SettingsMoodleCard extends ConsumerStatefulWidget {
  const SettingsMoodleCard({super.key, required this.onStatus});
  final ValueChanged<String> onStatus;

  @override
  ConsumerState<SettingsMoodleCard> createState() => _SettingsMoodleCardState();
}

class _SettingsMoodleCardState extends ConsumerState<SettingsMoodleCard> {
  final _moodle = MoodleSignInController();
  bool _useToken = false;
  bool _signingIn = false;
  bool _disconnecting = false;
  bool _seededUrl = false;
  Set<int> _ignoredIds = const {};

  @override
  void initState() {
    super.initState();
    _loadIgnored();
  }

  @override
  void dispose() {
    _moodle.dispose();
    super.dispose();
  }

  Future<void> _loadIgnored() async {
    final ids = await ref.read(localStoreProvider).loadIgnoredMoodleCourseIds();
    if (mounted) setState(() => _ignoredIds = ids);
  }

  Future<void> _connect() async {
    if (_signingIn || !_moodle.validate(useToken: _useToken)) return;
    setState(() => _signingIn = true);
    try {
      if (_useToken) {
        await ref.read(appControllerProvider.notifier).connectMoodleWithToken(
          baseUrl: _moodle.urlCtrl.text,
          token: _moodle.tokenCtrl.text,
        );
        if (!mounted) return;
        _moodle.tokenCtrl.clear();
      } else {
        await ref.read(appControllerProvider.notifier).connectMoodle(
          baseUrl: _moodle.urlCtrl.text,
          username: _moodle.userCtrl.text,
          password: _moodle.passCtrl.text,
        );
        if (!mounted) return;
        _moodle.passCtrl.clear();
      }
      _moodle.clearErrors();
      final site = ref.read(authNotifierProvider).valueOrNull?.moodleSiteName?.trim();
      final target = (site != null && site.isNotEmpty) ? site : 'Moodle';
      widget.onStatus('Connected to $target.');
    } catch (e) {
      if (mounted) _moodle.applyError(context, e);
    } finally {
      if (mounted) setState(() => _signingIn = false);
    }
  }

  Future<void> _disconnect() async {
    if (_disconnecting) return;
    final removeOnly = await showDisconnectSourceDialog(
      context,
      title: 'Disconnect Moodle?',
      body: 'Your Moodle token will be removed from secure storage. Manual items, overrides, and timetable slots stay intact.',
      checkboxLabel: 'Also remove Moodle-only assessments',
      confirmLabel: 'Disconnect',
    );
    if (removeOnly == null || !mounted) return;
    setState(() => _disconnecting = true);
    try {
      final removed = await ref
          .read(appControllerProvider.notifier)
          .disconnectMoodle(removeMoodleOnlyItems: removeOnly);
      if (!mounted) return;
      final noun = removed == 1 ? 'assessment' : 'assessments';
      widget.onStatus(
        removeOnly
            ? 'Disconnected Moodle and removed $removed Moodle-only $noun.'
            : 'Disconnected Moodle. Synced items kept on this device.',
      );
    } finally {
      if (mounted) setState(() => _disconnecting = false);
    }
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
    final (moodleUrl, moodleSiteName, moodleConnected) = ref.watch(
      authNotifierProvider.select((a) => (
        a.valueOrNull?.moodleUrl,
        a.valueOrNull?.moodleSiteName,
        a.valueOrNull?.moodleConnected ?? false,
      )),
    );
    final (needsReconnect, moodleSyncing, moodleQueued) = ref.watch(
      syncNotifierProvider.select((s) => (
        s.valueOrNull?.moodleAuthExpired ?? false,
        s.valueOrNull?.isSourceSyncing('moodle') ?? false,
        s.valueOrNull?.isSourceQueued('moodle') ?? false,
      )),
    );
    final c = context.obs;
    if (!_seededUrl && moodleUrl != null && moodleUrl.isNotEmpty) {
      _moodle.urlCtrl.text = moodleUrl;
      _seededUrl = true;
    }

    final moodleBusy = moodleSyncing || moodleQueued;
    final statusColor = needsReconnect
        ? c.critical
        : (moodleConnected ? c.calm : c.inkMuted);
    final statusLabel = needsReconnect
        ? 'Session expired'
        : (moodleConnected ? (moodleSiteName ?? 'Connected') : 'Not connected');

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text('Moodle', style: Theme.of(context).textTheme.titleMedium)),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.14),
                    borderRadius: ObservatoryRadius.pill,
                  ),
                  child: Text(
                    statusLabel,
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: statusColor),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (moodleConnected && !needsReconnect) ...[
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  FilledButton(
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                    onPressed: (moodleBusy || _disconnecting)
                        ? null
                        : () => ref.read(appControllerProvider.notifier).syncSingleSource('moodle'),
                    child: moodleBusy
                        ? const BusyLabel('Syncing…')
                        : const Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.sync_rounded, size: 16), SizedBox(width: 8), Text('Sync now')]),
                  ),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                    onPressed: _disconnecting ? null : _disconnect,
                    child: _disconnecting ? const BusyLabel('Disconnecting…') : const Text('Disconnect'),
                  ),
                ],
              ),
              if (moodleBusy) ...[
                const SizedBox(height: 8),
                Text(
                  moodleSyncing
                      ? 'Fetching courses and deadlines…'
                      : 'Queued to sync next…',
                  style: TextStyle(fontSize: 12, color: c.inkMuted),
                ),
              ],
            ] else ...[
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('Password')),
                  ButtonSegment(value: true, label: Text('Security Key (SSO)')),
                ],
                selected: {_useToken},
                onSelectionChanged: _signingIn
                    ? null
                    : (s) => setState(() {
                        _useToken = s.first;
                        _moodle.clearErrors();
                      }),
              ),
              const SizedBox(height: 12),
              MoodleCredentialsFields(
                controller: _moodle,
                useToken: _useToken,
                allowSideBySide: true,
                enabled: !_signingIn,
                fallbackBanner: needsReconnect
                    ? 'Your Moodle session expired. Re-enter credentials or paste a fresh Security Key.'
                    : null,
                onSubmit: _connect,
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton(
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                    onPressed: _signingIn ? null : _connect,
                    child: _signingIn
                        ? const BusyLabel('Signing in…')
                        : Text(needsReconnect ? 'Reconnect Moodle' : 'Connect Moodle'),
                  ),
                  if (needsReconnect)
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                      onPressed: (_signingIn || _disconnecting) ? null : _disconnect,
                      child: _disconnecting ? const BusyLabel('Disconnecting…') : const Text('Disconnect'),
                    ),
                ],
              ),
            ],
            if (_ignoredIds.isNotEmpty) ...[
              const SizedBox(height: 14),
              Divider(color: c.hairline),
              const SizedBox(height: 8),
              Text('Ignored Moodle courses', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.ink)),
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
