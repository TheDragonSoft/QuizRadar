import 'dart:io';
import 'dart:math' as math;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/ai/ocr_confidence_scorer.dart';
import '../../core/ai/vision_extractor.dart';
import '../../core/models/models.dart';
import '../../platform/desktop_intake.dart';
import '../../platform/offline_ocr.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import 'timetable_import_scaffold.dart';
import 'timetable_slot_row.dart';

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
  bool completeOnboarding = false,
}) async {
  if (_isTimetableImportOpen) return;
  _isTimetableImportOpen = true;
  try {
    if (MediaQuery.sizeOf(context).width < 600) {
      await showModalBottomSheet<void>(
        context: context, isScrollControlled: true, useSafeArea: true,
        backgroundColor: Colors.transparent,
        builder: (_) => DraggableScrollableSheet(
          initialChildSize: 0.68, minChildSize: 0.45, maxChildSize: 0.94, expand: false,
          builder: (ctx, sc) => Container(
            decoration: BoxDecoration(
              color: ctx.obs.surface,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
              border: Border(top: BorderSide(color: ctx.obs.hairline)),
            ),
            child: _TimetableImportContent(
              isSheet: true, scrollController: sc, initialBytes: initialBytes,
              initialMimeType: initialMimeType, initialFileName: initialFileName,
              ocrService: ocrService, completeOnboarding: completeOnboarding,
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
        maxWidth: math.min(520.0, MediaQuery.sizeOf(context).width - 48.0), maxHeight: 720,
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
    required this.isSheet, this.scrollController, this.initialBytes,
    this.initialMimeType, this.initialFileName, this.ocrService, this.completeOnboarding = false,
  });

  final bool isSheet, completeOnboarding;
  final ScrollController? scrollController;
  final Uint8List? initialBytes;
  final String? initialMimeType, initialFileName;
  final OfflineOcrService? ocrService;

  @override
  ConsumerState<_TimetableImportContent> createState() =>
      _TimetableImportContentState();
}

class _TimetableImportContentState extends ConsumerState<_TimetableImportContent> {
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
  List<ScoredOcrSlot>? _editableSlots;
  TimetableCommitMode _commitMode = TimetableCommitMode.merge;

  OfflineOcrService get _ocr => widget.ocrService ?? const OfflineOcrService();
  bool get _isSharedEntry => widget.initialBytes != null;

  @override
  void initState() {
    super.initState();
    if (widget.initialBytes != null && widget.initialMimeType != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _didAutoStart) return;
        _didAutoStart = true;
        final mode = (ref.read(appControllerProvider).value ?? const AppState()).aiBackendMode;
        if (mode != AiBackendMode.off) {
          _extractBytes(bytes: widget.initialBytes!, mimeType: widget.initialMimeType!, fileName: widget.initialFileName ?? 'shared_timetable.png', fromShare: true);
        }
      });
    }
  }

  Future<void> _pickAndExtract() async {
    if (_picking || _extracting || _applying) return;
    final mode = (ref.read(appControllerProvider).value ?? const AppState()).aiBackendMode;
    if (mode == AiBackendMode.off && !_ocr.isSupported) {
      setState(() => _error = 'AI import is turned off. Turn on On-Device AI, Gemini, or Local Server in Settings first.');
      return;
    }
    setState(() { _picking = true; _error = null; });
    final imgOnly = mode == AiBackendMode.onDeviceEdge || mode == AiBackendMode.off;
    FilePickerResult? picked;
    try {
      picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: imgOnly ? const ['png', 'jpg', 'jpeg', 'webp'] : const ['png', 'jpg', 'jpeg', 'webp', 'pdf'],
        withData: true,
      );
    } finally {
      if (mounted) setState(() => _picking = false);
    }
    if (!mounted || picked == null || picked.files.isEmpty) return;
    final file = picked.files.first;
    final bytes = file.bytes ?? (file.path != null ? await File(file.path!).readAsBytes() : null);
    if (!mounted || bytes == null || bytes.isEmpty) {
      if (mounted) setState(() => _error = 'Could not read the selected file.');
      return;
    }
    final mime = switch ((file.extension ?? '').toLowerCase()) {
      'png' => 'image/png', 'jpg' || 'jpeg' => 'image/jpeg',
      'webp' => 'image/webp', 'pdf' => 'application/pdf', _ => 'application/octet-stream',
    };
    await _extractBytes(bytes: bytes, mimeType: mime, fileName: file.name, offlineOcrOnly: mode == AiBackendMode.off, fromShare: false);
  }

  Future<void> _extractBytes({
    required Uint8List bytes, required String mimeType, required String fileName,
    bool offlineOcrOnly = false, required bool fromShare,
  }) async {
    if (_extracting || _applying) return;
    final appState = ref.read(appControllerProvider).value ?? const AppState();
    setState(() {
      _extracting = true; _activeBytes = bytes; _activeMime = mimeType;
      _fileName = fileName; _sourceIsShared = fromShare;
      _error = null; _result = null; _editableSlots = null;
    });
    try {
      final extractor = VisionExtractor(edgeAi: ref.read(edgeAiServiceProvider), offlineOcr: _ocr);
      final res = offlineOcrOnly
          ? await extractor.extractOfflineOcrOnly(bytes: bytes, mimeType: mimeType)
          : await extractor.extractTimetable(
              bytes: bytes, mimeType: mimeType, mode: appState.aiBackendMode,
              geminiApiKey: await ref.read(secureStoreProvider).readGeminiApiKey(),
              edgeModelId: appState.edgeAiModelId,
              localBaseUrl: appState.localAiUrl, localModel: appState.localAiModel,
            );
      if (mounted) {
        setState(() {
          _result = res;
          _editableSlots = List<ScoredOcrSlot>.from(res.effectiveScoredSlots);
        });
      }
    } on TimetableExtractionException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on ArgumentError catch (e) {
      if (mounted) setState(() => _error = e.message?.toString() ?? '$e');
    } on StateError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'No timetable rows found in this image. Crop tightly around the weekly grid and try again.');
    } finally {
      if (mounted) setState(() => _extracting = false);
    }
  }

  Future<void> _pasteClipboardPath() async {
    if (_picking || _extracting || _applying) return;
    final mode = (ref.read(appControllerProvider).value ?? const AppState()).aiBackendMode;
    if (mode == AiBackendMode.off && !_ocr.isSupported) {
      setState(() => _error = 'AI import is turned off. Turn on On-Device AI, Gemini, or Local Server in Settings first.');
      return;
    }
    final raw = (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim() ?? '';
    if (raw.isEmpty) {
      if (mounted) setState(() => _error = 'Copy an image file path first, then press Ctrl+V or Paste.');
      return;
    }
    try {
      final res = await DesktopIntake.readValidatedImageFile(raw);
      if (mounted) await _extractBytes(bytes: res.bytes, mimeType: res.mimeType, fileName: res.fileName, offlineOcrOnly: mode == AiBackendMode.off, fromShare: false);
    } on ArgumentError catch (e) {
      if (mounted) setState(() => _error = e.message?.toString() ?? '$e');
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
      if (mounted) setState(() { _applying = false; _error = 'Could not save this schedule. Try again.'; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final appState = ref.watch(appControllerProvider).value ?? const AppState();
    final isOffWithOcr = appState.aiBackendMode == AiBackendMode.off && _ocr.isSupported;
    final showOffReadCta = _isSharedEntry && appState.aiBackendMode == AiBackendMode.off && _result == null && _activeBytes != null;
    final (sub, body) = timetableImportModeCopy(
      mode: appState.aiBackendMode, edgeModelId: appState.edgeAiModelId,
      localAiModel: appState.localAiModel, ocrSupported: _ocr.isSupported,
      isSharedEntry: _isSharedEntry,
    );
    final isDesktop = !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);
    final scaffold = TimetableImportScaffold(
      isSheet: widget.isSheet, scrollController: widget.scrollController,
      title: _isSharedEntry ? 'Import shared timetable' : 'Import timetable',
      subtitle: sub, bodyCopy: body, activeBytes: _activeBytes, fileName: _fileName,
      isSharedSource: _sourceIsShared, picking: _picking, extracting: _extracting,
      applying: _applying, showOffReadCta: showOffReadCta,
      isImageOnlyPicker: appState.aiBackendMode == AiBackendMode.onDeviceEdge || isOffWithOcr,
      error: _error, result: _result, scoredSlots: _editableSlots, commitMode: _commitMode,
      onCommitModeChanged: (m) => setState(() => _commitMode = m),
      onRemoveSlot: (id) => setState(() => _editableSlots = _editableSlots?.where((s) => s.slot.id != id).toList()),
      onEditSlotRoom: _editSlotRoom,
      onReadOnDevice: () => _extractBytes(bytes: _activeBytes!, mimeType: _activeMime ?? 'image/png', fileName: _fileName ?? 'shared_timetable.png', offlineOcrOnly: true, fromShare: _sourceIsShared),
      onPickFile: _pickAndExtract,
      onPastePath: isDesktop ? _pasteClipboardPath : null,
      onRetry: () => _extractBytes(bytes: _activeBytes!, mimeType: _activeMime ?? 'image/png', fileName: _fileName ?? 'shared_timetable.png', offlineOcrOnly: appState.aiBackendMode == AiBackendMode.off, fromShare: _sourceIsShared),
      onCancel: () => Navigator.of(context).pop(),
      onApply: _applySchedule,
      accentColor: context.obs.accent,
    );
    if (!isDesktop) return scaffold;
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.keyV, control: true): _pasteClipboardPath},
      child: Focus(autofocus: true, child: scaffold),
    );
  }
}
