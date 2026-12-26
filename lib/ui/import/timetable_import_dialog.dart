import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/ai/ocr_confidence_scorer.dart';
import '../../core/ai/ocr_document.dart';
import '../../core/ai/vision_extractor.dart';
import '../../core/models/models.dart';
import '../../platform/desktop_intake.dart';
import '../../platform/offline_ocr.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import 'timetable_crop_utils.dart';
import 'timetable_import_scaffold.dart';
import 'timetable_slot_row.dart';

bool _isTimetableImportOpen = false;
bool get isTimetableImportOpen => _isTimetableImportOpen;

const _unrecoverableCodes = {'unsupported_mime', 'decode_failed', 'too_large', 'invalid_input'};

/// Opens the adaptive timetable importer with a global re-entrancy lock so
/// concurrent taps or Android Share Sheet intents never stack two modals.
Future<void> showTimetableImport(
  BuildContext context, {
  Uint8List? initialBytes,
  String? initialMimeType,
  String? initialFileName,
  OfflineOcrService? ocrService,
  bool completeOnboarding = false,
}) async {
  if (_isTimetableImportOpen) return;
  _isTimetableImportOpen = true;
  final sheetController = DraggableScrollableController();
  try {
    if (MediaQuery.sizeOf(context).width < 600) {
      await showModalBottomSheet<void>(
        context: context, isScrollControlled: true, useSafeArea: true,
        backgroundColor: Colors.transparent,
        builder: (_) => DraggableScrollableSheet(
          controller: sheetController,
          initialChildSize: initialBytes != null ? 0.94 : 0.68,
          minChildSize: 0.45, maxChildSize: 0.94, expand: false,
          builder: (ctx, sc) => Container(
            decoration: BoxDecoration(
              color: ctx.obs.surface,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
              border: Border(top: BorderSide(color: ctx.obs.hairline)),
            ),
            child: _TimetableImportContent(
              isSheet: true, scrollController: sc, sheetController: sheetController,
              initialBytes: initialBytes, initialMimeType: initialMimeType,
              initialFileName: initialFileName, ocrService: ocrService,
              completeOnboarding: completeOnboarding,
            ),
          ),
        ),
      );
    } else {
      await showDialog<void>(
        context: context,
        builder: (_) => TimetableImportDialog(
          initialBytes: initialBytes, initialMimeType: initialMimeType,
          initialFileName: initialFileName, ocrService: ocrService,
          completeOnboarding: completeOnboarding,
        ),
      );
    }
  } finally {
    sheetController.dispose();
    _isTimetableImportOpen = false;
  }
}

class TimetableImportDialog extends StatelessWidget {
  const TimetableImportDialog({
    super.key, this.initialBytes, this.initialMimeType, this.initialFileName,
    this.ocrService, this.completeOnboarding = false,
  });

  final Uint8List? initialBytes;
  final String? initialMimeType, initialFileName;
  final OfflineOcrService? ocrService;
  final bool completeOnboarding;

  @override
  Widget build(BuildContext context) => Dialog(
    insetPadding: const EdgeInsets.all(24),
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: math.min(540.0, MediaQuery.sizeOf(context).width - 48.0), maxHeight: 740,
      ),
      child: _TimetableImportContent(
        isSheet: false, initialBytes: initialBytes, initialMimeType: initialMimeType,
        initialFileName: initialFileName, ocrService: ocrService, completeOnboarding: completeOnboarding,
      ),
    ),
  );
}

class _TimetableImportContent extends ConsumerStatefulWidget {
  const _TimetableImportContent({
    required this.isSheet, this.scrollController, this.sheetController,
    this.initialBytes, this.initialMimeType, this.initialFileName,
    this.ocrService, this.completeOnboarding = false,
  });

  final bool isSheet, completeOnboarding;
  final ScrollController? scrollController;
  final DraggableScrollableController? sheetController;
  final Uint8List? initialBytes;
  final String? initialMimeType, initialFileName;
  final OfflineOcrService? ocrService;

  @override
  ConsumerState<_TimetableImportContent> createState() => _TimetableImportContentState();
}

class _TimetableImportContentState extends ConsumerState<_TimetableImportContent> {
  TimetableImportStage _stage = TimetableImportStage.idle;
  bool _picking = false, _applying = false;
  late bool _sourceIsShared = widget.initialBytes != null;
  late Uint8List? _activeBytes = widget.initialBytes;
  late String? _activeMime = widget.initialMimeType;
  late String? _fileName = widget.initialFileName;
  OcrImageTransform _transform = OcrImageTransform.identity;
  String? _error, _errorCode;
  List<String> _detectedLines = const [];
  ExtractedTimetableResult? _result;
  List<ScoredOcrSlot>? _editableSlots;
  TimetableCommitMode _commitMode = TimetableCommitMode.merge;

  OfflineOcrService get _ocr => widget.ocrService ?? const OfflineOcrService();
  bool get _isSharedEntry => widget.initialBytes != null;
  bool get _isPdf => _activeMime == 'application/pdf';

  @override
  void initState() {
    super.initState();
    if (widget.initialBytes != null) {
      final sniffed = ImageMimeSniffer.detect(widget.initialBytes!, fileExtension: widget.initialFileName?.split('.').last);
      _activeMime = sniffed ?? widget.initialMimeType ?? 'image/png';
      _stage = _isPdf ? TimetableImportStage.extracting : TimetableImportStage.crop;
      if (_isPdf) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _scanActiveBytes();
        });
      }
    }
  }

  void _expandSheetForCrop() {
    final sc = widget.sheetController;
    if (sc != null && sc.isAttached) sc.jumpTo(0.94);
  }

  Future<void> _pickImage() async {
    if (_picking || _stage == TimetableImportStage.extracting || _applying) return;
    final mode = (ref.read(appControllerProvider).value ?? const AppState()).aiBackendMode;
    if (mode == AiBackendMode.off && !_ocr.isSupported) {
      setState(() { _stage = TimetableImportStage.error; _errorCode = 'no_vision_model'; _error = 'AI import is turned off. Turn on On-Device AI, Gemini, or Local Server in Settings first.'; });
      return;
    }
    setState(() { _picking = true; _error = null; });
    try {
      final picked = await pickValidatedTimetableFile(imageOnly: mode == AiBackendMode.onDeviceEdge || mode == AiBackendMode.off);
      if (mounted && picked != null) _enterSource(bytes: picked.bytes, mimeType: picked.mimeType, fileName: picked.fileName, fromShare: false);
    } on TimetableExtractionException catch (e) {
      if (mounted) setState(() { _stage = TimetableImportStage.error; _errorCode = e.code; _error = e.message; });
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  void _enterSource({required Uint8List bytes, required String mimeType, required String fileName, required bool fromShare}) {
    if (mimeType != 'application/pdf') _expandSheetForCrop();
    setState(() {
      _activeBytes = bytes; _activeMime = mimeType; _fileName = fileName; _sourceIsShared = fromShare;
      _transform = OcrImageTransform.identity;
      _error = null; _errorCode = null; _detectedLines = const []; _result = null; _editableSlots = null;
      _stage = mimeType == 'application/pdf' ? TimetableImportStage.extracting : TimetableImportStage.crop;
    });
    if (mimeType == 'application/pdf') _scanActiveBytes();
  }

  Future<void> _scanActiveBytes() async {
    final bytes = _activeBytes, mime = _activeMime;
    if (bytes == null || mime == null || _applying) return;
    final appState = ref.read(appControllerProvider).value ?? const AppState();
    setState(() { _stage = TimetableImportStage.extracting; _error = null; _errorCode = null; _detectedLines = const []; _result = null; _editableSlots = null; });
    try {
      final res = await runTimetableExtraction(
        bytes: bytes, mimeType: mime, transform: _transform, appState: appState,
        edgeAi: ref.read(edgeAiServiceProvider), offlineOcr: _ocr,
        readGeminiKey: () => ref.read(secureStoreProvider).readGeminiApiKey(),
      );
      if (mounted) setState(() { _result = res; _editableSlots = List<ScoredOcrSlot>.from(res.effectiveScoredSlots); _stage = TimetableImportStage.review; });
    } on TimetableExtractionException catch (e) {
      if (mounted) setState(() { _stage = TimetableImportStage.error; _errorCode = e.code; _error = e.message; _detectedLines = e.detectedLines; });
    } on ArgumentError catch (e) {
      if (mounted) setState(() { _stage = TimetableImportStage.error; _errorCode = 'unsupported_mime'; _error = e.message?.toString() ?? '$e'; });
    } on StateError catch (e) {
      if (mounted) setState(() { _stage = TimetableImportStage.error; _errorCode = 'no_vision_model'; _error = e.message; });
    } catch (_) {
      if (mounted) setState(() { _stage = TimetableImportStage.error; _errorCode = 'ocr_failed'; _error = VisionExtractor.plainErrorMessage('ocr_failed'); });
    }
  }

  Future<void> _pasteClipboardPath() async {
    if (_picking || _stage == TimetableImportStage.extracting || _applying) return;
    final raw = (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim() ?? '';
    if (raw.isEmpty) {
      if (mounted) setState(() { _stage = TimetableImportStage.error; _errorCode = 'invalid_input'; _error = 'Copy an image file path first, then press Ctrl+V or Paste.'; });
      return;
    }
    try {
      final res = await DesktopIntake.readValidatedImageFile(raw);
      if (mounted) _enterSource(bytes: res.bytes, mimeType: res.mimeType, fileName: res.fileName, fromShare: false);
    } on ArgumentError catch (e) {
      if (mounted) setState(() { _stage = TimetableImportStage.error; _errorCode = 'unsupported_mime'; _error = e.message?.toString() ?? '$e'; });
    }
  }

  Future<void> _editSlotRoom(ScheduleSlot slot) async {
    if (_applying) return;
    final updated = await showEditSlotRoomDialog(context, initialRoom: slot.room);
    if (updated == null || !mounted || _editableSlots == null) return;
    setState(() => _editableSlots = [for (final s in _editableSlots!) if (s.slot.id == slot.id) rescoreEditedSlotRoom(s, updated) else s]);
  }

  Future<void> _applySchedule() async {
    final res = _result;
    if (res == null || _applying) return;
    setState(() { _applying = true; _error = null; });
    try {
      final finalSchedule = ScheduleData(
        semester: res.schedule.semester, courses: res.schedule.courses,
        slots: [for (final s in (_editableSlots ?? res.effectiveScoredSlots)) s.slot],
      );
      await ref.read(appControllerProvider.notifier).applyExtractedSchedule(
        finalSchedule, mode: _commitMode, completeOnboarding: widget.completeOnboarding,
      );
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (mounted) setState(() { _applying = false; _stage = TimetableImportStage.error; _error = 'Could not save this schedule. Try again.'; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final appState = ref.watch(appControllerProvider).value ?? const AppState();
    final isOffWithOcr = appState.aiBackendMode == AiBackendMode.off && _ocr.isSupported;
    final (sub, body) = timetableImportModeCopy(
      mode: appState.aiBackendMode, edgeModelId: appState.edgeAiModelId,
      localAiModel: appState.localAiModel, ocrSupported: _ocr.isSupported, isSharedEntry: _isSharedEntry,
    );
    final isDesktop = !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);
    final canAdjustCrop = _activeBytes != null && !_isPdf && !_unrecoverableCodes.contains(_errorCode);
    final scaffold = TimetableImportScaffold(
      isSheet: widget.isSheet, isDesktop: isDesktop, scrollController: widget.scrollController,
      stage: _stage, title: _isSharedEntry ? 'Import shared timetable' : 'Import timetable',
      subtitle: sub, bodyCopy: body, activeBytes: _activeBytes, fileName: _fileName,
      isSharedSource: _sourceIsShared, picking: _picking,
      extracting: _stage == TimetableImportStage.extracting, applying: _applying,
      isImageOnlyPicker: appState.aiBackendMode == AiBackendMode.onDeviceEdge || isOffWithOcr,
      transform: _transform, onTransformChanged: (t) => setState(() => _transform = t),
      onScan: _scanActiveBytes,
      onAdjustCrop: canAdjustCrop ? () { _expandSheetForCrop(); setState(() { _stage = TimetableImportStage.crop; _error = null; }); } : null,
      canAdjustCrop: canAdjustCrop, detectedLines: _detectedLines, error: _error,
      result: _result, scoredSlots: _editableSlots, commitMode: _commitMode,
      onCommitModeChanged: (m) => setState(() => _commitMode = m),
      onRemoveSlot: (id) => setState(() => _editableSlots = _editableSlots?.where((s) => s.slot.id != id).toList()),
      onEditSlotRoom: _editSlotRoom, onPickFile: _pickImage,
      onPastePath: isDesktop ? _pasteClipboardPath : null,
      onCancel: () => Navigator.of(context).pop(), onApply: _applySchedule, accentColor: context.obs.accent,
    );
    if (!isDesktop) return scaffold;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyV, control: true): _pasteClipboardPath,
        const SingleActivator(LogicalKeyboardKey.keyV, meta: true): _pasteClipboardPath,
        if (_stage == TimetableImportStage.crop && !_picking && !_applying) ...{
          const SingleActivator(LogicalKeyboardKey.keyR): () => setState(() => _transform = _transform.rotateClockwise()),
          const SingleActivator(LogicalKeyboardKey.enter): _scanActiveBytes,
        },
      },
      child: Focus(autofocus: true, child: scaffold),
    );
  }
}
