import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';

import '../../platform/updater.dart';
import '../../theme/tokens.dart';
import '../shared/busy_label.dart';

/// Settings card for SHA-256 verified GitHub Releases updates.
class SettingsUpdatesCard extends StatefulWidget {
  const SettingsUpdatesCard({
    super.key,
    required this.onStatus,
    this.updater,
    this.currentVersion = '7.3.1',
    this.isDesktopOverride,
    this.includePreReleases = false,
    this.onTogglePreReleases,
  });

  final ValueChanged<String> onStatus;
  final AppUpdater? updater;
  final String currentVersion;
  final bool? isDesktopOverride;
  final bool includePreReleases;
  final ValueChanged<bool>? onTogglePreReleases;

  @override
  State<SettingsUpdatesCard> createState() => _SettingsUpdatesCardState();
}

class _SettingsUpdatesCardState extends State<SettingsUpdatesCard> {
  static const _metaSecurityErr =
      'Update metadata failed security check. Try again later.';
  late final AppUpdater _updater = widget.updater ?? AppUpdater();

  ReleaseInfo? _available;
  double? _downloadProgress;
  bool _verifying = false;
  bool _checking = false;
  String? _error;
  File? _verifiedFile;

  bool get _isDesktop =>
      widget.isDesktopOverride ??
      (Platform.isWindows || Platform.isLinux || Platform.isMacOS);

  void _fail(String msg) {
    if (!mounted) return;
    setState(() => _error = msg);
    widget.onStatus(msg);
  }
  Future<void> _check() async {
    if (_checking || _downloadProgress != null) return;
    setState(() {
      _checking = true;
      _available = null;
      _verifiedFile = null;
      _error = null;
    });
    try {
      final rel = await _updater.checkForUpdate(
        widget.currentVersion,
        includePreReleases: widget.includePreReleases,
      );
      if (!mounted) return;
      setState(() => _available = rel);
      widget.onStatus(
        rel == null
            ? "You're on the latest version (v${widget.currentVersion})."
            : 'Update ${rel.version} is available.',
      );
    } on UpdateException catch (e) {
      _fail(e.message);
    } on FormatException {
      _fail(_metaSecurityErr);
    } on ArgumentError {
      _fail(_metaSecurityErr);
    } catch (_) {
      _fail('Could not check for updates. Check your internet connection and try again.');
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _download() async {
    final rel = _available;
    if (rel == null || _downloadProgress != null) return;
    setState(() {
      _downloadProgress = 0.0;
      _verifying = false;
      _error = null;
      _verifiedFile = null;
    });
    try {
      final file = await _updater.downloadVerified(
        rel,
        onProgress: (progress) {
          if (!mounted) return;
          setState(() {
            _downloadProgress = progress;
            if (progress >= 1.0) _verifying = true;
          });
        },
      );
      if (!mounted) return;
      setState(() => _verifiedFile = file);
      widget.onStatus('Verified update downloaded: ${p.basename(file.path)}');
    } on UpdateException catch (e) {
      _fail(e.message);
    } on FormatException {
      _fail(_metaSecurityErr);
    } on ArgumentError {
      _fail(_metaSecurityErr);
    } catch (_) {
      _fail('Could not save the downloaded update. Try again.');
    } finally {
      if (mounted) {
        setState(() {
          _downloadProgress = null;
          _verifying = false;
        });
      }
    }
  }

  Future<void> _copyPath(String path) async {
    await Clipboard.setData(ClipboardData(text: path));
    if (mounted) widget.onStatus('Copied update path to clipboard.');
  }

  Future<void> _openFolder(String filePath) async {
    final folder = p.dirname(filePath);
    try {
      if (Platform.isWindows) { await Process.start('explorer.exe', ['/select,', filePath]); }
      else if (Platform.isMacOS) { await Process.start('open', ['-R', filePath]); }
      else if (Platform.isLinux) { await Process.start('xdg-open', [folder]); }
    } catch (_) { await _copyPath(folder); }
  }

  Future<void> _openDownloadLink() async {
    final uri = Uri.tryParse(_available?.downloadUrl ?? '');
    if (uri != null && uri.scheme == 'https') await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  String _verifiedGuidance(String path) => switch (p.extension(path).toLowerCase()) {
    '.zip' => 'Verified (SHA-256). Extract the zip to update QuizRadar.',
    '.exe' || '.msix' => 'Verified (SHA-256). Run the installer to update QuizRadar.',
    '.apk' => 'Verified (SHA-256). Open the download link to save the APK to your Downloads folder and install.',
    _ => 'Verified (SHA-256). Ready to install.',
  };

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final pct = ((_downloadProgress ?? 0) * 100).round().clamp(0, 100);
    final isApk = _verifiedFile != null && p.extension(_verifiedFile!.path).toLowerCase() == '.apk';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('QuizRadar v${widget.currentVersion}', style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: 2),
                      Text('Local-first · Verified updates', style: Theme.of(context).textTheme.bodySmall),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                  onPressed: (_checking || _downloadProgress != null) ? null : _check,
                  child: _checking ? const BusyLabel('Checking…') : const Text('Check for updates'),
                ),
              ],
            ),
            if (widget.onTogglePreReleases != null) ...[
              const SizedBox(height: 6),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                value: widget.includePreReleases,
                onChanged: widget.onTogglePreReleases,
                title: Text('Include pre-releases', style: TextStyle(fontSize: 13.5, color: c.ink)),
                subtitle: Text('Offer beta builds alongside stable releases.', style: TextStyle(fontSize: 12, color: c.inkMuted)),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 10),
              Semantics(liveRegion: true, child: Text(_error!, style: TextStyle(fontSize: 12.8, color: c.critical))),
            ],
            if (_available != null) ...[
              const SizedBox(height: 12),
              Divider(color: c.hairline),
              const SizedBox(height: 10),
              Text('Release ${_available!.version}', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: c.ink)),
              if (_available!.notes.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(_available!.notes, style: Theme.of(context).textTheme.bodySmall),
              ],
              const SizedBox(height: 12),
              if (_downloadProgress != null) ...[
                Text(
                  _verifying ? 'Verifying SHA-256…' : 'Downloading… $pct%',
                  style: ObservatoryType.mono(context, size: 12.5, weight: FontWeight.w600, color: c.ink),
                ),
                const SizedBox(height: 6),
                LinearProgressIndicator(
                  value: _verifying ? null : _downloadProgress,
                  semanticsLabel: _verifying ? 'Verifying update integrity' : 'Downloading update',
                  semanticsValue: _verifying ? null : '$pct%',
                ),
              ] else if (_verifiedFile == null)
                FilledButton.icon(
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                  onPressed: _download,
                  icon: const Icon(Icons.verified_outlined, size: 16),
                  label: const Text('Download update'),
                ),
            ],
            if (_verifiedFile != null) ...[
              const SizedBox(height: 12),
              Semantics(
                liveRegion: true,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: c.calm.withValues(alpha: 0.08),
                    borderRadius: ObservatoryRadius.chip,
                    border: Border.all(color: c.calm.withValues(alpha: 0.30)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.verified_rounded, size: 16, color: c.calm),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              p.basename(_verifiedFile!.path),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.ink),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(_verifiedGuidance(_verifiedFile!.path), style: TextStyle(fontSize: 12.5, color: c.inkMuted)),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                            onPressed: () => _copyPath(_verifiedFile!.path),
                            icon: const Icon(Icons.copy_rounded, size: 15),
                            label: const Text('Copy path'),
                          ),
                          if (_isDesktop)
                            FilledButton.tonalIcon(
                              style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                              onPressed: () => _openFolder(_verifiedFile!.path),
                              icon: const Icon(Icons.folder_open_rounded, size: 15),
                              label: const Text('Open folder'),
                            )
                          else if (isApk && _available != null)
                            FilledButton.tonalIcon(
                              style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                              onPressed: _openDownloadLink,
                              icon: const Icon(Icons.open_in_browser_rounded, size: 15),
                              label: const Text('Open download link'),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
