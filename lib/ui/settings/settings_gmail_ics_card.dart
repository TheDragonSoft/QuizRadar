import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../connectors/drive_sync/drive_merge.dart';
import '../../core/backup/backup_service.dart';
import '../../core/models/models.dart';
import '../../platform/google_oauth.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../shared/busy_label.dart';
import 'google_sign_in_button.dart';
import 'settings_backup_sheet.dart';
import 'settings_source_dialogs.dart';

enum _GoogleCardAction { signingIn, backingUp, restoring, signingOut }

/// Google Sign-In (Gmail + Drive), per-action busy indicators, non-blocking
/// Gmail sync (`UC-06.1`–`06.2`), and local archive backup card.
class SettingsGoogleAndBackupCard extends ConsumerStatefulWidget {
  const SettingsGoogleAndBackupCard({super.key, required this.onStatus});
  final ValueChanged<String> onStatus;

  @override
  ConsumerState<SettingsGoogleAndBackupCard> createState() =>
      _SettingsGoogleAndBackupCardState();
}

class _SettingsGoogleAndBackupCardState
    extends ConsumerState<SettingsGoogleAndBackupCard> {
  final _clientIdCtrl = TextEditingController();
  _GoogleCardAction? _activeAction;
  bool _seeded = false;
  bool _showAdvanced = false;

  bool get _anyBusy => _activeAction != null;

  @override
  void dispose() {
    _clientIdCtrl.dispose();
    super.dispose();
  }

  Future<void> _connectGoogle() async {
    if (_anyBusy) return;
    setState(() => _activeAction = _GoogleCardAction.signingIn);
    try {
      final override = _clientIdCtrl.text.trim();
      await ref.read(appControllerProvider.notifier).connectGoogle(
        clientId: override.isEmpty ? null : override,
      );
      if (!mounted) return;
      final email = ref.read(authNotifierProvider).valueOrNull?.gmailEmail?.trim();
      widget.onStatus(
        (email != null && email.isNotEmpty)
            ? 'Signed in as $email.'
            : 'Signed in with Google.',
      );
    } catch (e) {
      final safe = SyncRun.sanitizeErrorMessage(e.toString()) ?? 'Try again.';
      if (mounted) widget.onStatus('Google sign-in failed: $safe');
    } finally {
      if (mounted) setState(() => _activeAction = null);
    }
  }

  Future<void> _signOutGoogle() async {
    if (_anyBusy) return;
    final removeOnly = await showDisconnectSourceDialog(
      context,
      title: 'Sign out of Google?',
      body: 'OAuth tokens will be removed from secure storage. Manual items and overrides stay intact.',
      checkboxLabel: 'Also remove Gmail-only assessments',
      confirmLabel: 'Sign out',
    );
    if (removeOnly == null || !mounted) return;
    setState(() => _activeAction = _GoogleCardAction.signingOut);
    try {
      final removed = await ref
          .read(appControllerProvider.notifier)
          .disconnectGoogle(removeGmailOnlyItems: removeOnly);
      if (!mounted) return;
      final noun = removed == 1 ? 'item' : 'items';
      widget.onStatus(
        removeOnly
            ? 'Signed out of Google and removed $removed Gmail-only $noun.'
            : 'Signed out of Google.',
      );
    } finally {
      if (mounted) setState(() => _activeAction = null);
    }
  }

  Future<void> _backupToDrive() async {
    if (_anyBusy) return;
    setState(() => _activeAction = _GoogleCardAction.backingUp);
    try {
      await ref.read(appControllerProvider.notifier).backupToDrive();
      if (mounted) widget.onStatus('Backed up to Google Drive.');
    } catch (e) {
      final safe = SyncRun.sanitizeErrorMessage(e.toString()) ?? 'Check your connection and try again.';
      if (mounted) widget.onStatus('Google Drive error: $safe');
    } finally {
      if (mounted) setState(() => _activeAction = null);
    }
  }

  Future<void> _restoreDriveWithMerge() async {
    if (_anyBusy) return;
    setState(() => _activeAction = _GoogleCardAction.restoring);
    try {
      final sync = ref.read(syncNotifierProvider.notifier);
      final plan = await sync.inspectDriveConflict();
      if (!mounted) return;
      if (plan == null) {
        widget.onStatus('No QuizRadar backup found in Google Drive.');
        return;
      }
      if (!plan.hasConflicts) {
        await sync.applyBackupRestore(plan.mergedPayload, mode: RestoreMode.merge);
        if (mounted) widget.onStatus('Merged personal backup from Google Drive.');
        return;
      }
      final choice = await showDriveConflictSheet(context, plan);
      if (!mounted || choice == null) return;
      if (choice == DriveMergeResolution.keepLocal) {
        await sync.backupToDrive();
        if (mounted) widget.onStatus('Kept this device and updated Google Drive backup.');
      } else if (choice == DriveMergeResolution.restoreRemote) {
        await sync.applyBackupRestore(plan.remotePayload, mode: RestoreMode.replace);
        if (mounted) widget.onStatus('Restored remote backup from Google Drive.');
      } else {
        await sync.applyBackupRestore(plan.mergedPayload, mode: RestoreMode.merge);
        await sync.backupToDrive();
        if (mounted) widget.onStatus('Merged local and Drive backups cleanly.');
      }
    } catch (e) {
      final safe = SyncRun.sanitizeErrorMessage(e.toString()) ?? 'Check your connection and try again.';
      if (mounted) widget.onStatus('Google Drive error: $safe');
    } finally {
      if (mounted) setState(() => _activeAction = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final (stored, gmailEmail, gmailConnected) = ref.watch(
      authNotifierProvider.select((a) => (
        a.valueOrNull?.googleClientId,
        a.valueOrNull?.gmailEmail,
        a.valueOrNull?.gmailConnected ?? false,
      )),
    );
    final (expired, gmailSyncing, gmailQueued) = ref.watch(
      syncNotifierProvider.select((s) => (
        s.valueOrNull?.gmailAuthExpired ?? false,
        s.valueOrNull?.isSourceSyncing('gmail') ?? false,
        s.valueOrNull?.isSourceQueued('gmail') ?? false,
      )),
    );
    final c = context.obs;
    if (!_seeded && stored != null && stored.isNotEmpty &&
        stored != GoogleOAuthClient.defaultClientId &&
        stored != GoogleOAuthClient.defaultAndroidClientId) {
      _clientIdCtrl.text = stored;
      _seeded = true;
    }

    final statusColor = expired ? c.critical : (gmailConnected ? c.calm : c.inkMuted);
    final statusLabel = expired
        ? 'Session expired'
        : (gmailConnected ? (gmailEmail ?? 'Connected') : 'Not signed in');

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text('Google (Gmail & Drive)', style: Theme.of(context).textTheme.titleMedium)),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.14),
                    borderRadius: ObservatoryRadius.pill,
                  ),
                  child: Text(statusLabel, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: statusColor)),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Scan university emails for quiz announcements and back up your personal timetable & notes to Google Drive.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 14),
            if (gmailConnected && !expired) ...[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton(
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
                    onPressed: _anyBusy ? null : _backupToDrive,
                    child: _activeAction == _GoogleCardAction.backingUp
                        ? const BusyLabel('Backing up…')
                        : const Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.cloud_upload_outlined, size: 16), SizedBox(width: 8), Text('Backup to Drive')]),
                  ),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
                    onPressed: _anyBusy ? null : _restoreDriveWithMerge,
                    child: _activeAction == _GoogleCardAction.restoring
                        ? const BusyLabel('Restoring…')
                        : const Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.cloud_download_outlined, size: 16), SizedBox(width: 8), Text('Restore')]),
                  ),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
                    onPressed: _anyBusy ? null : _signOutGoogle,
                    child: _activeAction == _GoogleCardAction.signingOut
                        ? const BusyLabel('Signing out…')
                        : const Text('Sign out'),
                  ),
                ],
              ),
              if (gmailSyncing || gmailQueued) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    ObservatorySpinner(size: 14, color: c.accent),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        gmailSyncing
                            ? 'Scanning academic emails…'
                            : 'Queued to scan emails next…',
                        style: TextStyle(fontSize: 12, color: c.inkMuted),
                      ),
                    ),
                  ],
                ),
              ],
            ] else if (!GoogleOAuthClient.isSupportedPlatform)
              Text(
                '1-click Sign in with Google works on Android and Desktop. Use Offline JSON backup below.',
                style: TextStyle(fontSize: 12.5, color: c.inkMuted),
              )
            else ...[
              GoogleSignInButton(
                busy: _activeAction == _GoogleCardAction.signingIn,
                onPressed: _connectGoogle,
                label: _activeAction == _GoogleCardAction.signingIn
                    ? 'Waiting for Google…'
                    : (expired ? 'Reconnect with Google' : 'Sign in with Google'),
              ),
              const SizedBox(height: 6),
              TextButton(
                onPressed: _anyBusy ? null : () => setState(() => _showAdvanced = !_showAdvanced),
                child: Text(_showAdvanced ? 'Hide custom OAuth Client ID' : 'Custom OAuth Client ID (optional)'),
              ),
              if (_showAdvanced)
                TextField(
                  controller: _clientIdCtrl,
                  enabled: !_anyBusy,
                  decoration: const InputDecoration(
                    labelText: 'Override Client ID (optional)',
                    hintText: 'xxxx.apps.googleusercontent.com',
                  ),
                ),
            ],
            const SizedBox(height: 12),
            Divider(color: c.hairline),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('Local backup (.qradar / .json)', style: TextStyle(fontSize: 12.5, color: c.inkMuted)),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
                  onPressed: () => showExportBackupSheet(context, onStatus: widget.onStatus),
                  icon: const Icon(Icons.lock_outline_rounded, size: 15),
                  label: const Text('Export'),
                ),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
                  onPressed: () => showRestoreBackupSheet(context, onStatus: widget.onStatus),
                  icon: const Icon(Icons.upload_outlined, size: 15),
                  label: const Text('Restore'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
