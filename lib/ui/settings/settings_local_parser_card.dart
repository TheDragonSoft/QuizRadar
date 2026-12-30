import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/ai/local_parser_service.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import 'settings_local_parser_tile.dart';

/// 3-tier local QuizRadar Event & Timetable Parser GGUF catalog manager
/// (`Compact 0.5B`, `Balanced 1.5B`, `Pro 3B`) shown under Settings → Local Server.
class SettingsLocalParserPanel extends ConsumerStatefulWidget {
  const SettingsLocalParserPanel({super.key, required this.onStatus});
  final ValueChanged<String> onStatus;

  @override
  ConsumerState<SettingsLocalParserPanel> createState() =>
      _SettingsLocalParserPanelState();
}

class _SettingsLocalParserPanelState
    extends ConsumerState<SettingsLocalParserPanel> {
  List<LocalParserInstallState> _states = [
    for (final m in LocalParserService.curatedModels)
      LocalParserInstallState(
        model: m,
        installed: false,
        active: m.id == LocalParserService.defaultModelId,
      ),
  ];
  bool _loading = true;
  String? _busyId;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    if (!mounted) return;
    try {
      final activeId =
          (ref.read(appControllerProvider).value ?? const AppState())
              .localParserModelId;
      final states = await ref
          .read(localParserServiceProvider)
          .listModelStates(activeModelId: activeId);
      if (!mounted) return;
      setState(() {
        _states = states;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _selectTier(LocalParserModel model) async {
    await ref
        .read(appControllerProvider.notifier)
        .setLocalParserModelId(model.id);
    if (!mounted) return;
    widget.onStatus('Selected ${model.name} (${model.ollamaModelTag}).');
    await _refresh();
  }

  Future<void> _importGguf(LocalParserModel model) async {
    if (_busyId != null) return;
    FilePickerResult? picked;
    try {
      picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['gguf'],
      );
    } catch (_) {
      if (mounted) {
        widget.onStatus('Could not open the file picker. Try again.');
      }
      return;
    }
    final path = picked?.files.firstOrNull?.path;
    if (path == null || !mounted) return;

    setState(() => _busyId = model.id);
    try {
      await ref.read(localParserServiceProvider).importLocalGguf(model, path);
      if (!mounted) return;
      await ref
          .read(appControllerProvider.notifier)
          .setLocalParserModelId(model.id);
      if (!mounted) return;
      final verifiedText = model.expectedSha256 != null
          ? 'verified and stored locally'
          : 'stored locally';
      widget.onStatus('${model.name} $verifiedText.');
    } on ChecksumMismatchException catch (e) {
      if (mounted) widget.onStatus(e.toString());
    } on ArgumentError catch (e) {
      if (mounted) {
        widget.onStatus(
          e.message?.toString() ?? 'Select a valid .gguf model file.',
        );
      }
    } on FileSystemException {
      if (mounted) {
        widget.onStatus(
          'Could not save ${model.name}. Check available storage and file permissions.',
        );
      }
    } catch (_) {
      if (mounted) {
        widget.onStatus('Could not import ${model.name}. Try another .gguf file.');
      }
    } finally {
      if (mounted) {
        setState(() => _busyId = null);
        await _refresh();
      }
    }
  }

  Future<void> _deleteGguf(LocalParserModel model) async {
    if (_busyId != null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Remove ${model.name}?'),
        content: Text(
          'This frees ${model.sizeLabel} of local storage. '
          'You will need to re-import the .gguf file to use it again.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busyId = model.id);
    try {
      await ref.read(localParserServiceProvider).deleteModel(model);
      if (!mounted) return;
      widget.onStatus('Removed ${model.name} from device storage.');
    } on FileSystemException {
      if (mounted) {
        widget.onStatus(
          'Could not remove ${model.name}. Close any local server using it and try again.',
        );
      }
    } catch (_) {
      if (mounted) {
        widget.onStatus('Could not remove ${model.name}. Try again.');
      }
    } finally {
      if (mounted) {
        setState(() => _busyId = null);
        await _refresh();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final appState = ref.watch(appControllerProvider).value ?? const AppState();
    final c = context.obs;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 16),
        Divider(color: c.hairline, height: 1),
        const SizedBox(height: 14),
        Text(
          'Local event & OCR parser models (experimental)',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 4),
        Text(
          'Optional offline parser models for timetables, announcements, and bilingual EN/AR notices. Stored locally for your Ollama or llama-server endpoint — zero API key needed.',
          style: TextStyle(fontSize: 12, color: c.inkMuted, height: 1.35),
        ),
        const SizedBox(height: 10),
        if (_loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: ClipRRect(
              borderRadius: ObservatoryRadius.pill,
              child: LinearProgressIndicator(
                minHeight: 6,
                semanticsLabel: 'Loading parser models',
              ),
            ),
          )
        else
          for (final entry in _states) ...[
            SettingsLocalParserTile(
              entry: entry,
              isSelected: appState.localParserModelId == entry.model.id,
              isBusy: _busyId == entry.model.id,
              anyBusy: _busyId != null,
              onSelect: () => _selectTier(entry.model),
              onImport: () => _importGguf(entry.model),
              onDelete: () => _deleteGguf(entry.model),
            ),
            const SizedBox(height: 8),
          ],
      ],
    );
  }
}
