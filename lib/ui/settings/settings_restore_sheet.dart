import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/backup/backup_service.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../shared/busy_label.dart';

/// Adaptive Restore Backup sheet with pre-commit exact counts preview,
/// `.qradar` decryption, and Merge vs Replace commit (`UC-11.4`).
class RestoreBackupSheetBody extends ConsumerStatefulWidget {
  const RestoreBackupSheetBody({super.key, required this.onStatus});
  final ValueChanged<String> onStatus;

  @override
  ConsumerState<RestoreBackupSheetBody> createState() =>
      _RestoreBackupSheetBodyState();
}

class _RestoreBackupSheetBodyState
    extends ConsumerState<RestoreBackupSheetBody> {
  final _passCtrl = TextEditingController();
  Uint8List? _pickedBytes;
  String? _fileName;
  bool _needsPassphrase = false;
  BackupPayloadV2? _payload;
  RestorePreview? _preview;
  RestoreMode _mode = RestoreMode.merge;
  bool _obscure = true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickFile() async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    FilePickerResult? picked;
    try {
      picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['qradar', 'json'],
        withData: true,
      );
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not open the file picker.');
      return;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted || picked == null || picked.files.isEmpty) return;
    final f = picked.files.first;
    final bytes = f.bytes ?? (f.path != null ? await File(f.path!).readAsBytes() : null);
    if (!mounted || bytes == null || bytes.isEmpty) {
      if (mounted) setState(() => _error = 'Could not read the selected backup file.');
      return;
    }
    final isEnc = EncryptedArchive.isEncryptedArchive(bytes);
    setState(() {
      _pickedBytes = bytes;
      _fileName = f.name;
      _needsPassphrase = isEnc;
      _payload = null;
      _preview = null;
      _error = null;
    });
    if (!isEnc) await _inspect();
  }

  Future<void> _inspect() async {
    if (_pickedBytes == null || _busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final res = await ref.read(syncNotifierProvider.notifier).inspectBackupBytes(
        _pickedBytes!,
        passphrase: _needsPassphrase ? _passCtrl.text : null,
      );
      if (!mounted) return;
      setState(() { _payload = res.payload; _preview = res.preview; });
    } on BackupException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not unlock this backup file. Check the passphrase and try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _apply() async {
    if (_payload == null || _busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      await ref.read(syncNotifierProvider.notifier).applyBackupRestore(_payload!, mode: _mode);
      if (!mounted) return;
      widget.onStatus('Restored backup (${_preview!.summaryLine()}).');
      Navigator.pop(context);
    } on BackupException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not restore this backup. Your local data was not changed.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Restore backup', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
            onPressed: _busy ? null : _pickFile,
            icon: const Icon(Icons.upload_file_outlined, size: 17),
            label: Text(_fileName ?? 'Choose .qradar or .json file'),
          ),
          if (_needsPassphrase && _preview == null) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _passCtrl,
              obscureText: _obscure,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _inspect(),
              decoration: InputDecoration(
                labelText: 'Backup passphrase',
                suffixIcon: IconButton(
                  tooltip: _obscure ? 'Show passphrase' : 'Hide passphrase',
                  onPressed: () => setState(() => _obscure = !_obscure),
                  icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 18),
                ),
              ),
            ),
            const SizedBox(height: 10),
            FilledButton.tonal(
              style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
              onPressed: _busy ? null : _inspect,
              child: _busy ? const BusyLabel('Decrypting…') : const Text('Unlock backup'),
            ),
          ],
          if (_preview != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: c.surfaceElevated,
                borderRadius: ObservatoryRadius.chip,
                border: Border.all(color: c.hairline),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Backup contents', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.ink)),
                  const SizedBox(height: 4),
                  Text(_preview!.summaryLine(), style: ObservatoryType.mono(context, size: 12)),
                ],
              ),
            ),
            const SizedBox(height: 12),
            SegmentedButton<RestoreMode>(
              segments: const [
                ButtonSegment(value: RestoreMode.merge, label: Text('Merge')),
                ButtonSegment(value: RestoreMode.replace, label: Text('Replace local')),
              ],
              selected: {_mode},
              onSelectionChanged: (s) => setState(() => _mode = s.first),
            ),
          ],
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
              if (_payload != null) ...[
                const SizedBox(width: 8),
                FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
                  onPressed: _busy ? null : _apply,
                  child: _busy ? const BusyLabel('Restoring…') : const Text('Restore now'),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
