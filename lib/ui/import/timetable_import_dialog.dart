import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/ai/edge_ai_service.dart';
import '../../core/ai/vision_extractor.dart';
import '../../core/models/models.dart';
import '../../platform/offline_ocr.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import 'timetable_import_scaffold.dart';

bool _isTimetableImportOpen = false;
bool get isTimetableImportOpen => _isTimetableImportOpen;

/// Opens the adaptive timetable importer with a global re-entrancy lock so
/// concurrent taps or Android Share Sheet intents never stack two modals.
Future<void> showTimetableImport(
  BuildContext context, {
  Uint8List? initialBytes,
  String? initialMimeType,
  String? initialFileName,
  OfflineOcrService? ocrService,
}) async {
  if (_isTimetableImportOpen) return;
  _isTimetableImportOpen = true;
  try {
    if (MediaQuery.sizeOf(context).width < 600) {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Colors.transparent,
        builder: (_) => DraggableScrollableSheet(
          initialChildSize: 0.62,
          minChildSize: 0.45,
          maxChildSize: 0.94,
          expand: false,
          builder: (ctx, sc) => Container(
            decoration: BoxDecoration(
              color: ctx.obs.surface,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
              border: Border(top: BorderSide(color: ctx.obs.hairline)),
            ),
            child: _TimetableImportContent(
              isSheet: true,
              scrollController: sc,
              initialBytes: initialBytes,
              initialMimeType: initialMimeType,
              initialFileName: initialFileName,
              ocrService: ocrService,
            ),
          ),
        ),
      );
    } else {
      await showDialog<void>(
        context: context,
        builder: (_) => TimetableImportDialog(
          initialBytes: initialBytes,
          initialMimeType: initialMimeType,
          initialFileName: initialFileName,
          ocrService: ocrService,
        ),
      );
    }
  } finally {
    _isTimetableImportOpen = false;
  }
}

class TimetableImportDialog extends StatelessWidget {
  const TimetableImportDialog({
    super.key,
    this.initialBytes,
    this.initialMimeType,
    this.initialFileName,
    this.ocrService,
  });

  final Uint8List? initialBytes;
  final String? initialMimeType;
  final String? initialFileName;
  final OfflineOcrService? ocrService;

  @override
  Widget build(BuildContext context) {
    final maxW = math.min(480.0, MediaQuery.sizeOf(context).width - 48.0);
    return Dialog(
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxW, maxHeight: 680),
        child: _TimetableImportContent(
          isSheet: false,
          initialBytes: initialBytes,
          initialMimeType: initialMimeType,
          initialFileName: initialFileName,
          ocrService: ocrService,
        ),
      ),
    );
  }
}

class _TimetableImportContent extends ConsumerStatefulWidget {
  const _TimetableImportContent({
    required this.isSheet,
    this.scrollController,
    this.initialBytes,
    this.initialMimeType,
    this.initialFileName,
    this.ocrService,
  });

  final bool isSheet;
  final ScrollController? scrollController;
  final Uint8List? initialBytes;
  final String? initialMimeType;
  final String? initialFileName;
  final OfflineOcrService? ocrService;

  @override
  ConsumerState<_TimetableImportContent> createState() =>
      _TimetableImportContentState();
}

class _TimetableImportContentState
    extends ConsumerState<_TimetableImportContent> {
  bool _picking = false;
  bool _extracting = false;
  bool _applying = false;
  bool _didAutoStart = false;
  late bool _sourceIsShared = widget.initialBytes != null;
  late Uint8List? _activeBytes = widget.initialBytes;
  late String? _activeMime = widget.initialMimeType;
  late String? _fileName = widget.initialFileName;
  String? _error;
  ExtractedTimetableResult? _result;

  OfflineOcrService get _ocr => widget.ocrService ?? const OfflineOcrService();
  bool get _isSharedEntry => widget.initialBytes != null;

  @override
  void initState() {
    super.initState();
    if (widget.initialBytes != null && widget.initialMimeType != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _didAutoStart) return;
        _didAutoStart = true;
        final mode = (ref.read(appControllerProvider).value ?? const AppState())
            .aiBackendMode;
        if (mode != AiBackendMode.off) {
          _extractBytes(
            bytes: widget.initialBytes!,
            mimeType: widget.initialMimeType!,
            fileName: widget.initialFileName ?? 'shared_timetable.png',
            fromShare: true,
          );
        }
      });
    }
  }

  Future<void> _pickAndExtract() async {
    if (_picking || _extracting || _applying) return;
    final mode = (ref.read(appControllerProvider).value ?? const AppState())
        .aiBackendMode;
    if (mode == AiBackendMode.off && !_ocr.isSupported) {
      setState(() => _error =
          'AI import is turned off. Turn on On-Device AI, Gemini, or Local Server in Settings first.');
      return;
    }
    setState(() { _picking = true; _error = null; });
    final imgOnly = mode == AiBackendMode.onDeviceEdge || mode == AiBackendMode.off;
    FilePickerResult? picked;
    try {
      picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: imgOnly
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
      setState(() => _error = 'Could not read the selected file.');
      return;
    }
    final mime = switch ((file.extension ?? '').toLowerCase()) {
      'png' => 'image/png',
      'jpg' || 'jpeg' => 'image/jpeg',
      'webp' => 'image/webp',
      'pdf' => 'application/pdf',
      _ => 'application/octet-stream',
    };
    await _extractBytes(
      bytes: bytes,
      mimeType: mime,
      fileName: file.name,
      offlineOcrOnly: mode == AiBackendMode.off,
      fromShare: false,
    );
  }

  Future<void> _extractBytes({
    required Uint8List bytes,
    required String mimeType,
    required String fileName,
    bool offlineOcrOnly = false,
    required bool fromShare,
  }) async {
    if (_extracting || _applying) return;
    final appState = ref.read(appControllerProvider).value ?? const AppState();
    setState(() {
      _extracting = true;
      _activeBytes = bytes;
      _activeMime = mimeType;
      _fileName = fileName;
      _sourceIsShared = fromShare;
      _error = null;
      _result = null;
    });
    try {
      final extractor = VisionExtractor(
        edgeAi: ref.read(edgeAiServiceProvider),
        offlineOcr: _ocr,
      );
      final res = offlineOcrOnly
          ? await extractor.extractOfflineOcrOnly(bytes: bytes, mimeType: mimeType)
          : await extractor.extractTimetable(
              bytes: bytes,
              mimeType: mimeType,
              mode: appState.aiBackendMode,
              geminiApiKey: await ref.read(secureStoreProvider).readGeminiApiKey(),
              edgeModelId: appState.edgeAiModelId,
              localBaseUrl: appState.localAiUrl,
              localModel: appState.localAiModel,
            );
      if (mounted) setState(() => _result = res);
    } on TimetableExtractionException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on ArgumentError catch (e) {
      if (mounted) setState(() => _error = e.message?.toString() ?? '$e');
    } on StateError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            'No timetable rows found in this image. Crop tightly around the weekly grid and try again.');
      }
    } finally {
      if (mounted) setState(() => _extracting = false);
    }
  }

  Future<void> _applySchedule() async {
    final res = _result;
    if (res == null || _applying) return;
    setState(() { _applying = true; _error = null; });
    try {
      await ref.read(appControllerProvider.notifier).applyExtractedSchedule(res.schedule);
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (mounted) {
        setState(() { _applying = false; _error = 'Could not save this schedule. Try again.'; });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final appState = ref.watch(appControllerProvider).value ?? const AppState();
    final model = EdgeAiService.modelById(appState.edgeAiModelId);
    final isOffWithOcr = appState.aiBackendMode == AiBackendMode.off && _ocr.isSupported;
    final showOffReadCta = _isSharedEntry &&
        appState.aiBackendMode == AiBackendMode.off &&
        _result == null &&
        _activeBytes != null;

    final (sub, body) = switch (appState.aiBackendMode) {
      AiBackendMode.onDeviceEdge => (
        'On-device import',
        _ocr.isSupported
            ? 'Runs locally on this device. Uses fast offline text reading first, then ${model.name} if needed.'
            : 'Runs locally on this device using ${model.name}. Choose a PNG, JPG, or WebP screenshot.',
      ),
      AiBackendMode.geminiByok => ('Gemini API', VisionExtractor.verbatimDisclosure),
      AiBackendMode.localOpenAi => (
        'Local server (${appState.localAiModel})',
        'Sends the image only to your configured local server.',
      ),
      AiBackendMode.off => (
        (_isSharedEntry || _ocr.isSupported) ? 'Offline text reading' : 'AI import off',
        _isSharedEntry
            ? 'AI import is off in Settings. You can still read this screenshot offline on your device — nothing is uploaded, and your setting stays off.'
            : (_ocr.isSupported
                  ? 'AI import is off in Settings. You can still pick a timetable screenshot to read it offline on this device.'
                  : 'AI import is turned off. Turn on On-Device AI, Gemini, or Local Server in Settings first.'),
      ),
    };

    return TimetableImportScaffold(
      isSheet: widget.isSheet,
      scrollController: widget.scrollController,
      title: _isSharedEntry ? 'Import shared timetable' : 'Import timetable',
      subtitle: sub,
      bodyCopy: body,
      activeBytes: _activeBytes,
      fileName: _fileName,
      isSharedSource: _sourceIsShared,
      picking: _picking,
      extracting: _extracting,
      applying: _applying,
      showOffReadCta: showOffReadCta,
      isImageOnlyPicker: appState.aiBackendMode == AiBackendMode.onDeviceEdge || isOffWithOcr,
      error: _error,
      result: _result,
      onReadOnDevice: () => _extractBytes(
        bytes: _activeBytes!,
        mimeType: _activeMime ?? 'image/png',
        fileName: _fileName ?? 'shared_timetable.png',
        offlineOcrOnly: true,
        fromShare: _sourceIsShared,
      ),
      onPickFile: _pickAndExtract,
      onRetry: () => _extractBytes(
        bytes: _activeBytes!,
        mimeType: _activeMime ?? 'image/png',
        fileName: _fileName ?? 'shared_timetable.png',
        offlineOcrOnly: appState.aiBackendMode == AiBackendMode.off,
        fromShare: _sourceIsShared,
      ),
      onCancel: () => Navigator.of(context).pop(),
      onApply: _applySchedule,
      accentColor: context.obs.accent,
    );
  }
}
