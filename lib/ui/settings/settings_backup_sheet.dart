import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../connectors/drive_sync/drive_merge.dart';
import '../../core/backup/backup_service.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../shared/busy_label.dart';
import 'settings_restore_sheet.dart';

/// Opens adaptive Export Backup sheet (`.qradar` AES-256-GCM recommended vs `.json`).
Future<void> showExportBackupSheet(
  BuildContext context, {
  required ValueChanged<String> onStatus,
}) => _showAdaptiveSheet(context, _ExportBackupBody(onStatus: onStatus));

/// Opens adaptive Restore Backup sheet with pre-commit exact counts preview
/// and Merge vs Replace selection (`UC-11.4`).
Future<void> showRestoreBackupSheet(
  BuildContext context, {
  required ValueChanged<String> onStatus,
}) => _showAdaptiveSheet(context, RestoreBackupSheetBody(onStatus: onStatus));

/// Opens cross-device Google Drive conflict comparison sheet (`UC-11.2`).
Future<DriveMergeResolution?> showDriveConflictSheet(
  BuildContext context,
  DriveMergePlan plan,
) => showDialog<DriveMergeResolution>(
  context: context,
  builder: (ctx) => AlertDialog(
    title: const Text('Resolve Drive backup conflict'),
    content: SizedBox(
      width: 420,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Another device updated your QuizRadar backup (${plan.conflicts.length} conflicting '
            '${plan.conflicts.length == 1 ? 'change' : 'changes'}).',
            style: Theme.of(ctx).textTheme.bodyMedium,
          ),
          const SizedBox(height: 10),
          Text(
            'This device: ${plan.localCourseCount} ${plan.localCourseCount == 1 ? 'course' : 'courses'}, '
            '${plan.localSlotCount} ${plan.localSlotCount == 1 ? 'slot' : 'slots'}\n'
            'Remote backup: ${plan.remoteCourseCount} ${plan.remoteCourseCount == 1 ? 'course' : 'courses'}, '
            '${plan.remoteSlotCount} ${plan.remoteSlotCount == 1 ? 'slot' : 'slots'}',
            style: ObservatoryType.mono(ctx, size: 12),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
      OutlinedButton(
        onPressed: () => Navigator.pop(ctx, DriveMergeResolution.keepLocal),
        child: const Text('Keep this device'),
      ),
      OutlinedButton(
        onPressed: () => Navigator.pop(ctx, DriveMergeResolution.restoreRemote),
        child: const Text('Restore remote'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(ctx, DriveMergeResolution.smartMerge),
        child: const Text('Smart merge (newest wins)'),
      ),
    ],
  ),
);

Future<void> _showAdaptiveSheet(BuildContext context, Widget child) {
  if (MediaQuery.sizeOf(context).width >= 600) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: ctx.obs.surface,
        shape: RoundedRectangleBorder(
          borderRadius: ObservatoryRadius.sheet,
          side: BorderSide(color: ctx.obs.hairline),
        ),
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 480), child: child),
      ),
    );
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
      child: Container(
        decoration: BoxDecoration(
          color: ctx.obs.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
          border: Border.all(color: ctx.obs.hairline),
        ),
        child: child,
      ),
    ),
  );
}

class _ExportBackupBody extends ConsumerStatefulWidget {
  const _ExportBackupBody({required this.onStatus});
  final ValueChanged<String> onStatus;

  @override
  ConsumerState<_ExportBackupBody> createState() => _ExportBackupBodyState();
}

class _ExportBackupBodyState extends ConsumerState<_ExportBackupBody> {
  final _passCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  bool _encrypted = true;
  bool _obscure = true;
  bool _confirmTouched = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _passCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _export() async {
    if (_busy) return;
    if (_encrypted) {
      if (_passCtrl.text.length < EncryptedArchive.minPassphraseLength) {
        setState(() => _error = 'Passphrase must be at least 8 characters.');
        return;
      }
      if (_passCtrl.text != _confirmCtrl.text) {
        setState(() => _error = 'Passphrases do not match.');
        return;
      }
    }
    setState(() { _busy = true; _error = null; });
    try {
      final sync = ref.read(syncNotifierProvider.notifier);
      final bytes = _encrypted
          ? await sync.exportEncryptedBackup(_passCtrl.text)
          : Uint8List.fromList(utf8.encode(await sync.exportPersonalJsonAsync()));
      final path = await FilePicker.platform.saveFile(
        dialogTitle: 'Export QuizRadar backup',
        fileName: _encrypted ? 'quizradar_backup.qradar' : 'quizradar_backup.json',
        type: FileType.custom,
        allowedExtensions: [_encrypted ? 'qradar' : 'json'],
        bytes: bytes,
      );
      if (!mounted || path == null) return;
      if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
        await File(path).writeAsBytes(bytes);
      }
      if (!mounted) return;
      widget.onStatus(_encrypted ? 'Exported encrypted .qradar backup.' : 'Exported plain JSON backup (no tokens included).');
      Navigator.pop(context);
    } on BackupException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not save the backup file. Check folder permissions and try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final lenOk = _passCtrl.text.length >= EncryptedArchive.minPassphraseLength;
    final matchOk = _passCtrl.text == _confirmCtrl.text;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Export local backup', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: true, label: Text('Encrypted (.qradar)')),
              ButtonSegment(value: false, label: Text('Plain JSON')),
            ],
            selected: {_encrypted},
            onSelectionChanged: (s) => setState(() { _encrypted = s.first; _error = null; }),
          ),
          const SizedBox(height: 12),
          if (_encrypted) ...[
            Text(
              'Recommended. AES-256-GCM encrypted with your passphrase. Keep it safe — it cannot be recovered.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _passCtrl,
              obscureText: _obscure,
              textInputAction: TextInputAction.next,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: 'Passphrase (at least 8 characters)',
                suffixIcon: IconButton(
                  tooltip: _obscure ? 'Show passphrase' : 'Hide passphrase',
                  onPressed: () => setState(() => _obscure = !_obscure),
                  icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 18),
                ),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _confirmCtrl,
              obscureText: _obscure,
              textInputAction: TextInputAction.done,
              onChanged: (_) => setState(() => _confirmTouched = true),
              onSubmitted: (_) { if (!_busy && lenOk && matchOk) _export(); },
              decoration: InputDecoration(
                labelText: 'Confirm passphrase',
                errorText: _confirmTouched && !matchOk ? 'Passphrases do not match' : null,
              ),
            ),
          ] else
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: c.surfaceElevated,
                borderRadius: ObservatoryRadius.chip,
                border: Border.all(color: c.hairline),
              ),
              child: Text(
                'Unencrypted file. Readable by anyone with file access; contains no passwords or tokens.',
                style: TextStyle(fontSize: 12.5, color: c.inkMuted),
              ),
            ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Semantics(liveRegion: true, child: Text(_error!, style: TextStyle(fontSize: 13, color: c.critical))),
          ],
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
                onPressed: _busy ? null : () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
              const SizedBox(width: 8),
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
                onPressed: (_busy || (_encrypted && (!lenOk || !matchOk))) ? null : _export,
                child: _busy ? const BusyLabel('Exporting…') : const Text('Export'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
