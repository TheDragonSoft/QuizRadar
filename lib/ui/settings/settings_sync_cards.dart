import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../platform/google_oauth.dart';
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
            : 'No QuizRadar backup found in Google Drive.',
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
    final stored = appState.googleClientId;
    if (!_seeded &&
        stored != null &&
        stored.isNotEmpty &&
        stored != GoogleOAuthClient.defaultClientId &&
        stored != GoogleOAuthClient.defaultAndroidClientId) {
      _clientIdCtrl.text = stored;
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
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: (appState.gmailConnected ? c.calm : c.inkMuted)
                        .withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    appState.gmailConnected
                        ? (appState.gmailEmail ?? 'Connected')
                        : 'Not signed in',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: appState.gmailConnected ? c.calm : c.inkMuted,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Scan university emails for quiz announcements and back up your personal timetable & checked topics privately to Google Drive.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 14),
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
                    label: const Text('Restore'),
                  ),
                  OutlinedButton(
                    onPressed: _busy
                        ? null
                        : () => ref
                            .read(appControllerProvider.notifier)
                            .disconnectGoogle(),
                    child: const Text('Sign out'),
                  ),
                ],
              )
            else if (!GoogleOAuthClient.isSupportedPlatform) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: c.surfaceElevated,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: c.hairline),
                ),
                child: Row(
                  children: [
                    const SizedBox(
                      width: 18,
                      height: 18,
                      child: CustomPaint(painter: _GoogleGPainter()),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '1-click Sign in with Google works on Android and Desktop. Use Offline JSON backup below on this platform.',
                        style: TextStyle(fontSize: 12.5, color: c.inkMuted),
                      ),
                    ),
                  ],
                ),
              ),
            ] else ...[
              // Clean standard "Sign in with Google" button (zero raw Client ID clutter)
              _SignInWithGoogleButton(
                busy: _busy,
                onPressed: _connectGoogle,
              ),
              const SizedBox(height: 8),
              InkWell(
                onTap: () => setState(() => _showAdvanced = !_showAdvanced),
                borderRadius: BorderRadius.circular(6),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          'Custom OAuth Client ID (optional)',
                          style: TextStyle(fontSize: 12, color: c.inkMuted),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        _showAdvanced
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                        size: 16,
                        color: c.inkMuted,
                      ),
                    ],
                  ),
                ),
              ),
              if (_showAdvanced) ...[
                const SizedBox(height: 8),
                TextField(
                  controller: _clientIdCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Override Client ID (leave blank for default)',
                    hintText: 'xxxx.apps.googleusercontent.com',
                  ),
                ),
              ],
            ],
            const SizedBox(height: 14),
            Divider(color: c.hairline),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              children: [
                Text(
                  'Offline JSON backup',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: c.inkMuted,
                  ),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _exportJson,
                      icon: const Icon(Icons.download_outlined, size: 15),
                      label: const Text('Export'),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: _importJson,
                      icon: const Icon(Icons.upload_outlined, size: 15),
                      label: const Text('Import'),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SignInWithGoogleButton extends StatelessWidget {
  const _SignInWithGoogleButton({
    required this.busy,
    required this.onPressed,
  });

  final bool busy;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return SizedBox(
      height: 44,
      child: OutlinedButton(
        onPressed: busy ? null : onPressed,
        style: OutlinedButton.styleFrom(
          backgroundColor: isDark ? const Color(0xFF131314) : Colors.white,
          foregroundColor: isDark ? const Color(0xFFE3E3E3) : const Color(0xFF1F1F1F),
          side: BorderSide(
            color: isDark ? const Color(0xFF8E918F) : const Color(0xFF747775),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 18),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (busy)
              const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            else
              const SizedBox(
                width: 18,
                height: 18,
                child: CustomPaint(painter: _GoogleGPainter()),
              ),
            const SizedBox(width: 12),
            Flexible(
              child: Text(
                busy ? 'Waiting for Google sign-in…' : 'Sign in with Google',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GoogleGPainter extends CustomPainter {
  const _GoogleGPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.width / 2;
    final center = Offset(r, r);
    final stroke = size.width * 0.21;
    final rect = Rect.fromCircle(center: center, radius: r - stroke / 2);

    Paint arc(Color color) => Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.butt;

    // Red top-left arc
    canvas.drawArc(rect, -2.55, 1.85, false, arc(const Color(0xFFEA4335)));
    // Yellow left arc
    canvas.drawArc(rect, 2.35, 1.45, false, arc(const Color(0xFFFBBC05)));
    // Green bottom arc
    canvas.drawArc(rect, 0.72, 1.75, false, arc(const Color(0xFF34A853)));
    // Blue right arc + horizontal bar
    canvas.drawArc(rect, -0.05, 0.90, false, arc(const Color(0xFF4285F4)));
    canvas.drawLine(
      Offset(center.dx, center.dy),
      Offset(size.width - stroke * 0.15, center.dy),
      Paint()
        ..color = const Color(0xFF4285F4)
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.butt,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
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
                        'Local-first · SHA-256 verified updates',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                OutlinedButton(
                  onPressed: _checking ? null : _check,
                  child: Text(_checking ? 'Checking…' : 'Check updates'),
                ),
              ],
            ),
            if (_available != null) ...[
              const SizedBox(height: 12),
              Divider(color: c.hairline),
              const SizedBox(height: 10),
              Text(
                'Release ${_available!.version}',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: c.ink,
                ),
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
