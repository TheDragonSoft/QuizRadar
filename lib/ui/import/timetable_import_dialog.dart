import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/ai/edge_ai_service.dart';
import '../../core/ai/vision_extractor.dart';
import '../../core/models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';

/// Interactive Timetable / Syllabus AI import dialog with honest preview
/// before writing anything to local SQLite.
class TimetableImportDialog extends ConsumerStatefulWidget {
  const TimetableImportDialog({super.key});

  @override
  ConsumerState<TimetableImportDialog> createState() =>
      _TimetableImportDialogState();
}

class _TimetableImportDialogState extends ConsumerState<TimetableImportDialog> {
  static const _dayNames = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];

  bool _picking = false;
  bool _extracting = false;
  bool _applying = false;
  String? _fileName;
  String? _error;
  ExtractedTimetableResult? _result;

  Future<void> _pickAndExtract() async {
    if (_picking || _extracting || _applying) return;
    final appState = ref.read(appControllerProvider).value ?? const AppState();
    if (appState.aiBackendMode == AiBackendMode.off) {
      setState(() {
        _error =
            'AI import is currently Off. Enable On-Device AI, Gemini Key, or Local Server in Settings first.';
      });
      return;
    }

    setState(() {
      _picking = true;
      _error = null;
    });

    final isOnDevice = appState.aiBackendMode == AiBackendMode.onDeviceEdge;
    FilePickerResult? picked;
    try {
      picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: isOnDevice
            ? const ['png', 'jpg', 'jpeg', 'webp']
            : const ['png', 'jpg', 'jpeg', 'webp', 'pdf'],
        withData: true,
      );
    } finally {
      if (mounted) setState(() => _picking = false);
    }
    if (!mounted || picked == null || picked.files.isEmpty) return;

    final file = picked.files.first;
    final bytes = file.bytes ??
        (file.path != null ? await File(file.path!).readAsBytes() : null);
    if (!mounted) return;
    if (bytes == null || bytes.isEmpty) {
      setState(() => _error = 'Could not read selected file.');
      return;
    }

    final ext = (file.extension ?? '').toLowerCase();
    final mime = switch (ext) {
      'png' => 'image/png',
      'jpg' || 'jpeg' => 'image/jpeg',
      'webp' => 'image/webp',
      'pdf' => 'application/pdf',
      _ => 'application/octet-stream',
    };

    setState(() {
      _extracting = true;
      _fileName = file.name;
      _error = null;
      _result = null;
    });

    try {
      final apiKey = await ref.read(secureStoreProvider).readGeminiApiKey();
      final res = await VisionExtractor(
        edgeAi: ref.read(edgeAiServiceProvider),
      ).extractTimetable(
        bytes: bytes,
        mimeType: mime,
        mode: appState.aiBackendMode,
        geminiApiKey: apiKey,
        edgeModelId: appState.edgeAiModelId,
        localBaseUrl: appState.localAiUrl,
        localModel: appState.localAiModel,
      );
      if (mounted) setState(() => _result = res);
    } catch (e) {
      final hint = appState.aiBackendMode == AiBackendMode.onDeviceEdge
          ? '\n\nTip: Crop closely to the timetable table or try LFM2.5-VL 1.6B Extract / Gemma 4 E2B for denser schedules.'
          : '';
      if (mounted) setState(() => _error = 'Extraction failed: $e$hint');
    } finally {
      if (mounted) setState(() => _extracting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final appState = ref.watch(appControllerProvider).value ?? const AppState();
    final c = context.obs;

    return AlertDialog(
      title: const Text('Import timetable or syllabus'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                appState.aiBackendMode == AiBackendMode.onDeviceEdge
                    ? 'Backend: On-Device (${EdgeAiService.modelById(appState.edgeAiModelId).name})'
                    : 'Backend: ${appState.aiBackendMode.label}',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: c.accent,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                appState.aiBackendMode == AiBackendMode.onDeviceEdge
                    ? 'Your timetable image is analyzed 100% locally on this device — zero cloud uploads. '
                        '${Platform.isWindows ? 'Uses instant built-in Windows OCR first, with your downloaded LiteRT-LM model as fallback.' : 'Choose a PNG, JPG, or WebP screenshot.'}'
                    : VisionExtractor.verbatimDisclosure,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: (_picking || _extracting) ? null : _pickAndExtract,
                icon: (_picking || _extracting)
                    ? const SizedBox(
                        width: 15,
                        height: 15,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.upload_file_rounded, size: 18),
                label: Text(
                  _picking
                      ? 'Opening file picker…'
                      : (_extracting
                            ? 'Analyzing ${_fileName ?? 'file'}…'
                            : (appState.aiBackendMode ==
                                      AiBackendMode.onDeviceEdge
                                  ? 'Choose timetable screenshot'
                                  : 'Choose image or PDF')),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: TextStyle(fontSize: 13, color: c.critical)),
              ],
              if (_result != null) ...[
                const SizedBox(height: 16),
                Divider(color: c.hairline),
                const SizedBox(height: 10),
                Text(
                  'Extracted via ${_result!.modelUsed}',
                  style: TextStyle(fontSize: 12.5, color: c.inkMuted),
                ),
                const SizedBox(height: 6),
                Text(
                  '${_result!.schedule.courses.length} course(s) · ${_result!.schedule.slots.length} weekly slot(s)'
                  '${_result!.droppedRows > 0 ? ' · ${_result!.droppedRows} unreadable row(s) dropped' : ''}',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: c.ink,
                  ),
                ),
                const SizedBox(height: 10),
                for (final course in _result!.schedule.courses)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      '${course.id} — ${course.name}',
                      style: TextStyle(fontSize: 13, color: c.ink),
                    ),
                  ),
                if (_result!.schedule.slots.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  for (final s in _result!.schedule.slots.take(10))
                    Text(
                      '${_dayNames[s.dayIndex.clamp(0, 6)]} ${s.startTime}–${s.endTime} · ${_result!.schedule.findCourse(s.courseId)?.name ?? s.courseId} (${s.room ?? '—'})',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: c.inkMuted,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                ],
                const SizedBox(height: 8),
                Text(
                  'Applying will replace your current weekly class slots with the preview above.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _applying ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        if (_result != null)
          FilledButton(
            onPressed: _applying
                ? null
                : () async {
                    setState(() => _applying = true);
                    try {
                      await ref
                          .read(appControllerProvider.notifier)
                          .applyExtractedSchedule(_result!.schedule);
                      if (context.mounted) Navigator.of(context).pop();
                    } catch (e) {
                      if (mounted) {
                        setState(() {
                          _applying = false;
                          _error = 'Failed to apply schedule: $e';
                        });
                      }
                    }
                  },
            child: Text(_applying ? 'Applying…' : 'Apply schedule'),
          ),
      ],
    );
  }
}
