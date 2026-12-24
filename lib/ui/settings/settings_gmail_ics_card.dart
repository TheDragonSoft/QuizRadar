import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../platform/google_oauth.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';

/// Google Sign-In (Gmail + Drive), disconnect options (`UC-06.1`–`06.2`),
/// and Offline JSON backup card.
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
  bool _busy = false;
  bool _seeded = false;
  bool _showAdvanced = false;

  @override
  void dispose() {
    _clientIdCtrl.dispose();
    super.dispose();
  }

  Future<void> _connectGoogle() async {
    setState(() => _busy = true);
    try {
      final override = _clientIdCtrl.text.trim();
      await ref.read(appControllerProvider.notifier).connectGoogle(
        clientId: override.isEmpty ? null : override,
      );
      widget.onStatus('Signed in with Google and synced Gmail.');
    } catch (e) {
      widget.onStatus('Google sign-in failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signOutGoogle() async {
    var removeOnly = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: const Text('Sign out of Google?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'OAuth tokens will be removed from secure storage. Manual items and overrides stay intact.',
              ),
              const SizedBox(height: 10),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: removeOnly,
                onChanged: (v) => setState(() => removeOnly = v ?? false),
                title: const Text(
                  'Also remove Gmail-only assessments',
                  style: TextStyle(fontSize: 13.5),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Sign out')),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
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
  }

  Future<void> _runDrive(Future<String> Function() action) async {
    setState(() => _busy = true);
    try {
      widget.onStatus(await action());
    } catch (e) {
      widget.onStatus('Drive error: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportJson() async {
    try {
      final jsonText = ref.read(appControllerProvider.notifier).exportPersonalJson();
      final bytes = Uint8List.fromList(utf8.encode(jsonText));
      final path = await FilePicker.platform.saveFile(
        dialogTitle: 'Export QuizRadar backup',
        fileName: 'quizradar_backup.json',
        type: FileType.custom,
        allowedExtensions: const ['json'],
        bytes: bytes,
      );
      if (!mounted || path == null) return;
      if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
        await File(path).writeAsBytes(bytes);
      }
      if (mounted) widget.onStatus('Exported personal backup (no tokens included).');
    } catch (e) {
      if (mounted) widget.onStatus('Export failed: $e');
    }
  }

  Future<void> _importJson() async {
    try {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['json'],
        withData: true,
      );
      if (!mounted || picked == null || picked.files.isEmpty) return;
      final file = picked.files.first;
      if (file.size > 5 * 1024 * 1024) {
        widget.onStatus('Backup file is too large (> 5 MB).');
        return;
      }
      final bytes = file.bytes ?? (file.path != null ? await File(file.path!).readAsBytes() : null);
      if (!mounted || bytes == null || bytes.isEmpty) return;
      await ref.read(appControllerProvider.notifier).importPersonalJson(utf8.decode(bytes));
      if (mounted) widget.onStatus('Imported personal backup JSON.');
    } catch (e) {
      if (mounted) widget.onStatus('Import failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final appState = ref.watch(appControllerProvider).value ?? const AppState();
    final c = context.obs;
    final stored = appState.googleClientId;
    if (!_seeded && stored != null && stored.isNotEmpty &&
        stored != GoogleOAuthClient.defaultClientId &&
        stored != GoogleOAuthClient.defaultAndroidClientId) {
      _clientIdCtrl.text = stored;
      _seeded = true;
    }

    final expired = appState.gmailAuthExpired;
    final statusColor = expired ? c.critical : (appState.gmailConnected ? c.calm : c.inkMuted);
    final statusLabel = expired
        ? 'Session expired'
        : (appState.gmailConnected ? (appState.gmailEmail ?? 'Connected') : 'Not signed in');

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('Google (Gmail & Drive)', style: Theme.of(context).textTheme.titleMedium),
                ),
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
            const SizedBox(height: 6),
            Text(
              'Scan university emails for quiz announcements and back up your personal timetable & notes to Google Drive.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 14),
            if (appState.gmailConnected && !expired)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: _busy ? null : () => _runDrive(() async {
                      await ref.read(appControllerProvider.notifier).backupToDrive();
                      return 'Backed up to Google Drive.';
                    }),
                    icon: const Icon(Icons.cloud_upload_outlined, size: 16),
                    label: const Text('Backup to Drive'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _busy ? null : () => _runDrive(() async {
                      final ok = await ref.read(appControllerProvider.notifier).restoreFromDrive();
                      return ok ? 'Restored from Google Drive.' : 'No QuizRadar backup found in Drive.';
                    }),
                    icon: const Icon(Icons.cloud_download_outlined, size: 16),
                    label: const Text('Restore'),
                  ),
                  OutlinedButton(
                    onPressed: _busy ? null : _signOutGoogle,
                    child: const Text('Sign out'),
                  ),
                ],
              )
            else if (!GoogleOAuthClient.isSupportedPlatform)
              Text(
                '1-click Sign in with Google works on Android and Desktop. Use Offline JSON backup below.',
                style: TextStyle(fontSize: 12.5, color: c.inkMuted),
              )
            else ...[
              FilledButton.icon(
                onPressed: _busy ? null : _connectGoogle,
                icon: Icon(_busy ? Icons.hourglass_top_rounded : Icons.login_rounded, size: 17),
                label: Text(_busy ? 'Waiting for Google…' : (expired ? 'Reconnect Google' : 'Sign in with Google')),
              ),
              const SizedBox(height: 6),
              TextButton(
                onPressed: () => setState(() => _showAdvanced = !_showAdvanced),
                child: Text(_showAdvanced ? 'Hide custom OAuth Client ID' : 'Custom OAuth Client ID (optional)'),
              ),
              if (_showAdvanced)
                TextField(
                  controller: _clientIdCtrl,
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
                Text('Offline JSON backup', style: TextStyle(fontSize: 12.5, color: c.inkMuted)),
                OutlinedButton.icon(
                  onPressed: _exportJson,
                  icon: const Icon(Icons.download_outlined, size: 15),
                  label: const Text('Export'),
                ),
                OutlinedButton.icon(
                  onPressed: _importJson,
                  icon: const Icon(Icons.upload_outlined, size: 15),
                  label: const Text('Import'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
