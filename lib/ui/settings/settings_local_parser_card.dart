import 'dart:io';

import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/ai/local_parser_service.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../import/notice_parser_sheet.dart';
import 'settings_local_parser_tile.dart';

/// 3-tier offline QuizRadar Event & Timetable Parser GGUF catalog manager
/// (`Compact 0.5B`, `Balanced 1.5B`, `Pro 3B`) with direct on-device downloads,
/// SHA-256 verification, local import, and an instant offline test sheet.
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
  String? _downloadingId;
  int _downloadPercent = 0;
  CancelToken? _cancelToken;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void dispose() {
    _cancelToken?.cancel();
    super.dispose();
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
    if (_busyId != null || _downloadingId != null) return;
    await ref
        .read(appControllerProvider.notifier)
        .setLocalParserModelId(model.id);
    if (!mounted) return;
    widget.onStatus('Selected ${model.name}.');
    await _refresh();
  }

  Future<void> _downloadGguf(LocalParserModel model) async {
    if (_busyId != null || _downloadingId != null) return;
    final token = CancelToken();
    setState(() {
      _downloadingId = model.id;
      _downloadPercent = 0;
      _cancelToken = token;
    });
    try {
      await ref.read(localParserServiceProvider).downloadModel(
        model,
        cancelToken: token,
        onProgress: (pct) {
          if (mounted) setState(() => _downloadPercent = pct.clamp(0, 100));
        },
      );
      if (!mounted) return;
      await ref
          .read(appControllerProvider.notifier)
          .setLocalParserModelId(model.id);
      if (!mounted) return;
      widget.onStatus('${model.name} downloaded and ready for offline use.');
    } on DioException catch (e) {
      if (!mounted) return;
      if (e.type == DioExceptionType.cancel) {
        widget.onStatus('Download cancelled.');
      } else {
        widget.onStatus(
          'Could not download ${model.name}. Check your connection and try again.',
        );
      }
    } on ChecksumMismatchException catch (e) {
      if (mounted) widget.onStatus(e.toString());
    } on StateError catch (e) {
      if (mounted) widget.onStatus(e.message);
    } catch (_) {
      if (mounted) {
        widget.onStatus('Could not download ${model.name}. Try again.');
      }
    } finally {
      if (mounted) {
        setState(() {
          _downloadingId = null;
          _cancelToken = null;
        });
        await _refresh();
      }
    }
  }

  Future<void> _importGguf(LocalParserModel model) async {
    if (_busyId != null || _downloadingId != null) return;
    setState(() => _busyId = model.id);
    try {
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
    if (_busyId != null || _downloadingId != null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Remove ${model.name}?'),
        content: Text(
          'This frees ${model.sizeLabel} of local storage. '
          'You can re-download or import the .gguf file anytime.',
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
    final anyBusy = _busyId != null || _downloadingId != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: Text(
                'Offline event & OCR parser models',
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: anyBusy ? null : () => showNoticeParserSheet(context),
              icon: const Icon(Icons.text_snippet_outlined, size: 15),
              label: const Text('Parse text'),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          'Runs directly on your device via llama.cpp for OCR repair and messy WhatsApp/Moodle notices — zero API key or external server needed.',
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
              isDownloading: _downloadingId == entry.model.id,
              anyBusy: anyBusy,
              progressPercent: _downloadPercent,
              onDownload: () => _downloadGguf(entry.model),
              onCancelDownload: () => _cancelToken?.cancel(),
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
