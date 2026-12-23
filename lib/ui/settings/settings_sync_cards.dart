import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../platform/updater.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';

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

  @override
  void dispose() {
    _clientIdCtrl.dispose();
    super.dispose();
  }

  Future<void> _connectGoogle() async {
    setState(() => _busy = true);
    try {
      await ref
          .read(appControllerProvider.notifier)
          .connectGoogle(clientId: _clientIdCtrl.text);
      widget.onStatus('Google account connected and synced.');
    } catch (e) {
      widget.onStatus('Google sign-in failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _backupDrive() async {
    setState(() => _busy = true);
    try {
      await ref.read(appControllerProvider.notifier).backupToDrive();
      widget.onStatus('Personal timetable & notes backed up to Google Drive.');
    } catch (e) {
      widget.onStatus('Drive backup failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restoreDrive() async {
    setState(() => _busy = true);
    try {
      final restored =
          await ref.read(appControllerProvider.notifier).restoreFromDrive();
      widget.onStatus(
        restored
            ? 'Restored personal timetable & notes from Google Drive.'
            : 'No QuizRadar backup found in Google Drive AppData.',
      );
    } catch (e) {
      widget.onStatus('Drive restore failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportJson() async {
    try {
      final jsonText =
          ref.read(appControllerProvider.notifier).exportPersonalJson();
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
      if (mounted) {
        widget.onStatus('Exported personal backup (no tokens included).');
      }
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
      const maxBackupBytes = 5 * 1024 * 1024;
      if (file.size > maxBackupBytes) {
        widget.onStatus('Backup file is too large (> 5 MB).');
        return;
      }
      final bytes = file.bytes ??
          (file.path != null ? await File(file.path!).readAsBytes() : null);
      if (!mounted) return;
      if (bytes == null || bytes.isEmpty) {
        widget.onStatus('Could not read the selected JSON file.');
        return;
      }
      final raw = utf8.decode(bytes);
      await ref.read(appControllerProvider.notifier).importPersonalJson(raw);
      if (mounted) widget.onStatus('Imported personal backup JSON.');
    } catch (e) {
      if (mounted) widget.onStatus('Import failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final appState = ref.watch(appControllerProvider).value ?? const AppState();
    final c = context.obs;
    if (!_seeded && (appState.googleClientId?.isNotEmpty ?? false)) {
      _clientIdCtrl.text = appState.googleClientId!;
      _seeded = true;
    }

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
                    'Google (Gmail & Drive)',
                    style: Theme.of(context).textTheme.titleMedium,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  appState.gmailConnected
                      ? (appState.gmailEmail ?? 'Connected')
                      : 'Not connected',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: appState.gmailConnected ? c.calm : c.inkMuted,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'OAuth PKCE stays local in your OS secure storage. Drive backups store only personal timetable, aliases, and checked topics — zero tokens.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            if (appState.gmailConnected)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: _busy ? null : _backupDrive,
                    icon: const Icon(Icons.cloud_upload_outlined, size: 16),
                    label: const Text('Backup to Drive'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _busy ? null : _restoreDrive,
                    icon: const Icon(Icons.cloud_download_outlined, size: 16),
                    label: const Text('Restore from Drive'),
                  ),
                  OutlinedButton(
                    onPressed: _busy
                        ? null
                        : () => ref
                            .read(appControllerProvider.notifier)
                            .disconnectGoogle(),
                    child: const Text('Disconnect'),
                  ),
                ],
              )
            else ...[
              TextField(
                controller: _clientIdCtrl,
                decoration: const InputDecoration(
                  labelText: 'Google OAuth Client ID (Desktop PKCE)',
                  hintText: 'xxxx.apps.googleusercontent.com',
                ),
              ),
              const SizedBox(height: 10),
              FilledButton.icon(
                onPressed: _busy ? null : _connectGoogle,
                icon: const Icon(Icons.login_rounded, size: 16),
                label: Text(_busy ? 'Waiting for browser…' : 'Connect Google'),
              ),
            ],
            const SizedBox(height: 14),
            Divider(color: c.hairline),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: _exportJson,
                  icon: const Icon(Icons.download_outlined, size: 16),
                  label: const Text('Export JSON'),
                ),
                OutlinedButton.icon(
                  onPressed: _importJson,
                  icon: const Icon(Icons.upload_outlined, size: 16),
                  label: const Text('Import JSON'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class SettingsUpdatesCard extends StatefulWidget {
  const SettingsUpdatesCard({super.key, required this.onStatus});
  final ValueChanged<String> onStatus;

  @override
  State<SettingsUpdatesCard> createState() => _SettingsUpdatesCardState();
}

class _SettingsUpdatesCardState extends State<SettingsUpdatesCard> {
  static const _currentVersion = '6.0.0';
  final _updater = AppUpdater();

  ReleaseInfo? _available;
  double? _downloadProgress;
  bool _checking = false;

  Future<void> _check() async {
    setState(() {
      _checking = true;
      _available = null;
    });
    try {
      final rel = await _updater.checkForUpdate(_currentVersion);
      if (!mounted) return;
      setState(() => _available = rel);
      widget.onStatus(
        rel == null
            ? 'You are on the latest version ($_currentVersion).'
            : 'Update ${rel.version} is available.',
      );
    } catch (e) {
      widget.onStatus('Update check failed: $e');
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _download() async {
    final rel = _available;
    if (rel == null) return;
    setState(() => _downloadProgress = 0.0);
    try {
      final file = await _updater.downloadVerified(
        rel,
        onProgress: (p) {
          if (mounted) setState(() => _downloadProgress = p);
        },
      );
      widget.onStatus('Verified SHA-256! Installer saved to: ${file.path}');
    } catch (e) {
      widget.onStatus('Download failed: $e');
    } finally {
      if (mounted) setState(() => _downloadProgress = null);
    }
  }

  @override
  Widget build(BuildContext context) {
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
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'QuizRadar v$_currentVersion',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Local-first · SHA-256 verified updates via GitHub Releases',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                OutlinedButton(
                  onPressed: _checking ? null : _check,
                  child: Text(_checking ? 'Checking…' : 'Check for updates'),
                ),
              ],
            ),
            if (_available != null) ...[
              const SizedBox(height: 12),
              Divider(color: c.hairline),
              const SizedBox(height: 10),
              Text(
                'Release ${_available!.version}',
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: c.ink),
              ),
              if (_available!.notes.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(_available!.notes, style: Theme.of(context).textTheme.bodySmall),
              ],
              const SizedBox(height: 10),
              if (_downloadProgress != null)
                LinearProgressIndicator(value: _downloadProgress)
              else
                FilledButton.icon(
                  onPressed: _download,
                  icon: const Icon(Icons.verified_outlined, size: 16),
                  label: const Text('Download & verify SHA-256'),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
