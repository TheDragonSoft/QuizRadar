import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../core/ai/ocr_confidence_scorer.dart';
import '../../core/ai/ocr_document.dart';
import '../../core/ai/vision_extractor.dart';
import '../../core/models/models.dart';
import '../../theme/tokens.dart';
import 'timetable_crop_editor.dart';
import 'timetable_import_diagnostics.dart';
import 'timetable_import_preview.dart';

/// Unified stage machine for the adaptive timetable importer (`UC-07.1`).
enum TimetableImportStage { idle, crop, extracting, review, error }

/// Pure layout scaffold for the adaptive timetable import dialog/sheet.
class TimetableImportScaffold extends StatelessWidget {
  const TimetableImportScaffold({
    super.key, required this.isSheet, required this.title, required this.subtitle, required this.bodyCopy,
    required this.isSharedSource, required this.picking, required this.extracting, required this.applying,
    required this.isImageOnlyPicker, required this.onPickFile, required this.onCancel, required this.onApply,
    required this.accentColor, this.stage, this.isDesktop = false, this.scrollController,
    this.activeBytes, this.fileName, this.transform = OcrImageTransform.identity,
    this.onTransformChanged, this.onScan, this.onAdjustCrop, this.canAdjustCrop = true,
    this.detectedLines = const [], this.error, this.result, this.scoredSlots,
    this.commitMode = TimetableCommitMode.merge, this.onCommitModeChanged,
    this.onRemoveSlot, this.onEditSlotRoom, this.onPastePath,
    this.showOffReadCta = false, this.onReadOnDevice, this.onRetry,
  });

  final bool isSheet, isDesktop, isSharedSource, picking, extracting, applying;
  final bool isImageOnlyPicker, canAdjustCrop, showOffReadCta;
  final TimetableImportStage? stage;
  final ScrollController? scrollController;
  final String title, subtitle, bodyCopy;
  final Uint8List? activeBytes;
  final String? fileName, error;
  final OcrImageTransform transform;
  final ValueChanged<OcrImageTransform>? onTransformChanged;
  final VoidCallback? onScan, onAdjustCrop, onPastePath, onReadOnDevice, onRetry;
  final List<String> detectedLines;
  final ExtractedTimetableResult? result;
  final List<ScoredOcrSlot>? scoredSlots;
  final TimetableCommitMode commitMode;
  final ValueChanged<TimetableCommitMode>? onCommitModeChanged;
  final ValueChanged<String>? onRemoveSlot;
  final ValueChanged<ScheduleSlot>? onEditSlotRoom;
  final VoidCallback onPickFile, onCancel, onApply;
  final Color accentColor;

  TimetableImportStage get _effectiveStage {
    if (stage != null) return stage!;
    if (extracting) return TimetableImportStage.extracting;
    if (result != null) return TimetableImportStage.review;
    if (error != null) return TimetableImportStage.error;
    return TimetableImportStage.idle;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final st = _effectiveStage;
    final applyLabel = applying
        ? 'Saving…'
        : (commitMode == TimetableCommitMode.merge ? 'Merge schedule' : 'Replace schedule');
    final hasSlots = (scoredSlots ?? result?.effectiveScoredSlots ?? const []).isNotEmpty;
    final isCrop = st == TimetableImportStage.crop && activeBytes != null && onTransformChanged != null;

    return Column(
      mainAxisSize: (isSheet || isCrop) ? MainAxisSize.max : MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (isSheet)
          Center(
            child: Container(
              width: 36,
              height: 4,
              margin: const EdgeInsets.only(top: 10, bottom: 4),
              decoration: BoxDecoration(color: c.hairline, borderRadius: BorderRadius.circular(99)),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 14, 22, 6),
          child: Text(title, style: Theme.of(context).textTheme.titleLarge),
        ),
        if (isCrop)
          Expanded(child: _buildCropBody(context))
        else if (isSheet)
          Expanded(child: _buildScrollBody(context, c, st))
        else
          Flexible(child: _buildScrollBody(context, c, st)),
        Divider(height: 1, color: c.hairline),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
                onPressed: (applying || extracting) ? null : onCancel,
                child: const Text('Cancel'),
              ),
              if (isCrop && onScan != null) ...[
                const SizedBox(width: 8),
                Flexible(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                    onPressed: extracting ? null : onScan,
                    icon: const Icon(Icons.document_scanner_outlined, size: 18),
                    label: const Text('Scan timetable', maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
                ),
              ] else if (st == TimetableImportStage.review && result != null) ...[
                const SizedBox(width: 8),
                Flexible(
                  child: FilledButton(
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                    onPressed: (applying || !hasSlots) ? null : onApply,
                    child: Text(applyLabel, maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCropBody(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(22, 0, 22, 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(subtitle, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: accentColor)),
        const SizedBox(height: 4),
        Text(
          isDesktop
              ? 'Drag corners to frame the weekly grid, or choose Scan timetable to read the full image.'
              : 'Drag corners to frame the weekly grid, or tap Scan timetable to read the full image.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 10),
        Expanded(
          child: TimetableCropEditor(
            bytes: activeBytes!,
            transform: transform,
            onChanged: onTransformChanged!,
            onChangeImage: onPickFile,
            isDesktop: isDesktop,
            disabled: picking || extracting,
          ),
        ),
      ],
    ),
  );

  Widget _buildScrollBody(BuildContext context, ObservatoryColors c, TimetableImportStage st) {
    final pickLabel = picking
        ? 'Opening picker…'
        : (activeBytes != null
              ? 'Change image'
              : (isImageOnlyPicker ? 'Choose screenshot' : 'Choose image or PDF'));

    return SingleChildScrollView(
      controller: scrollController,
      padding: const EdgeInsets.fromLTRB(22, 0, 22, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (st == TimetableImportStage.review && result != null)
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              children: [
                Text(
                  subtitle,
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: accentColor),
                ),
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    if (canAdjustCrop && onAdjustCrop != null)
                      TextButton(
                        style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
                        onPressed: (picking || extracting || applying) ? null : onAdjustCrop,
                        child: const Text('Adjust crop'),
                      ),
                    TextButton.icon(
                      style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
                      onPressed: (picking || extracting || applying) ? null : onPickFile,
                      icon: const Icon(Icons.upload_file_rounded, size: 17),
                      label: const Text('Change image'),
                    ),
                  ],
                ),
              ],
            )
          else ...[
            Text(subtitle, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: accentColor)),
            const SizedBox(height: 6),
            Text(bodyCopy, style: Theme.of(context).textTheme.bodySmall),
          ],
          if (activeBytes != null && st != TimetableImportStage.crop) ...[
            const SizedBox(height: 8),
            SharedImageBanner(
              bytes: activeBytes!,
              fileName: fileName ?? 'timetable.png',
              isSharedSource: isSharedSource,
            ),
          ],
          if (st == TimetableImportStage.extracting) ...[
            const SizedBox(height: 20),
            Row(
              children: [
                const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.2)),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Reading timetable on this device…',
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: c.ink),
                  ),
                ),
              ],
            ),
          ],
          if (st == TimetableImportStage.idle) ...[
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (showOffReadCta && onReadOnDevice != null)
                  FilledButton.icon(
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                    onPressed: extracting ? null : onReadOnDevice,
                    icon: const Icon(Icons.document_scanner_outlined, size: 18),
                    label: const Text('Read on device'),
                  )
                else
                  FilledButton.icon(
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                    onPressed: (picking || extracting) ? null : onPickFile,
                    icon: picking
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.upload_file_rounded, size: 18),
                    label: Text(pickLabel, maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
                if (onPastePath != null && !extracting)
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                    onPressed: picking ? null : onPastePath,
                    icon: const Icon(Icons.content_paste_rounded, size: 17),
                    label: const Text('Paste path (Ctrl+V)'),
                  ),
              ],
            ),
          ],
          if (st == TimetableImportStage.error && error != null) ...[
            const SizedBox(height: 12),
            TimetableImportDiagnostics(
              errorMessage: error!,
              detectedLines: detectedLines,
              canAdjustCrop: canAdjustCrop && activeBytes != null && onAdjustCrop != null,
              onAdjustCrop: onAdjustCrop ?? () {},
              onChangeImage: onPickFile,
            ),
          ],
          if (st == TimetableImportStage.review && result != null) ...[
            const SizedBox(height: 10),
            TimetableResultPreview(
              result: result!,
              scoredSlots: scoredSlots,
              commitMode: commitMode,
              onCommitModeChanged: onCommitModeChanged,
              onRemoveSlot: onRemoveSlot,
              onEditSlotRoom: onEditSlotRoom,
              controlsDisabled: applying,
            ),
          ],
        ],
      ),
    );
  }
}
