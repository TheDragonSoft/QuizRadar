import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../core/ai/ocr_confidence_scorer.dart';
import '../../core/ai/vision_extractor.dart';
import '../../core/models/models.dart';
import '../../theme/tokens.dart';
import '../shared/observatory_ui.dart';
import 'timetable_import_preview.dart';

/// Pure layout scaffold for the adaptive timetable import dialog/sheet.
class TimetableImportScaffold extends StatelessWidget {
  const TimetableImportScaffold({
    super.key,
    required this.isSheet,
    required this.title,
    required this.subtitle,
    required this.bodyCopy,
    required this.isSharedSource,
    required this.picking,
    required this.extracting,
    required this.applying,
    required this.showOffReadCta,
    required this.isImageOnlyPicker,
    required this.onReadOnDevice,
    required this.onPickFile,
    required this.onRetry,
    required this.onCancel,
    required this.onApply,
    required this.accentColor,
    this.scrollController,
    this.activeBytes,
    this.fileName,
    this.error,
    this.result,
    this.scoredSlots,
    this.commitMode = TimetableCommitMode.merge,
    this.onCommitModeChanged,
    this.onRemoveSlot,
    this.onEditSlotRoom,
    this.onPastePath,
  });

  final bool isSheet;
  final ScrollController? scrollController;
  final String title;
  final String subtitle;
  final String bodyCopy;
  final Uint8List? activeBytes;
  final String? fileName;
  final bool isSharedSource;
  final bool picking;
  final bool extracting;
  final bool applying;
  final bool showOffReadCta;
  final bool isImageOnlyPicker;
  final String? error;
  final ExtractedTimetableResult? result;
  final List<ScoredOcrSlot>? scoredSlots;
  final TimetableCommitMode commitMode;
  final ValueChanged<TimetableCommitMode>? onCommitModeChanged;
  final ValueChanged<String>? onRemoveSlot;
  final ValueChanged<ScheduleSlot>? onEditSlotRoom;
  final VoidCallback onReadOnDevice;
  final VoidCallback onPickFile;
  final VoidCallback? onPastePath;
  final VoidCallback onRetry;
  final VoidCallback onCancel;
  final VoidCallback onApply;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final pickLabel = picking
        ? 'Opening picker…'
        : (extracting
              ? 'Reading file…'
              : (activeBytes != null
                    ? 'Choose another image'
                    : (isImageOnlyPicker
                          ? 'Choose screenshot'
                          : 'Choose image or PDF')));
    final applyLabel = applying
        ? 'Saving…'
        : (commitMode == TimetableCommitMode.merge
              ? 'Merge schedule'
              : 'Replace schedule');
    final hasSlots = (scoredSlots ?? result?.effectiveScoredSlots ?? const []).isNotEmpty;

    return Column(
      mainAxisSize: isSheet ? MainAxisSize.max : MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (isSheet)
          Center(
            child: Container(
              width: 36,
              height: 4,
              margin: const EdgeInsets.only(top: 10, bottom: 4),
              decoration: BoxDecoration(
                color: c.hairlineStrong,
                borderRadius: ObservatoryRadius.pill,
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 16, 22, 8),
          child: Text(title, style: Theme.of(context).textTheme.titleLarge),
        ),
        if (isSheet)
          Expanded(child: _buildScrollBody(context, c, pickLabel))
        else
          Flexible(child: _buildScrollBody(context, c, pickLabel)),
        Divider(height: 1, color: c.hairline),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
                onPressed: applying ? null : onCancel,
                child: const Text('Cancel'),
              ),
              if (result != null) ...[
                const SizedBox(width: 8),
                Flexible(
                  child: FilledButton(
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                    onPressed: (applying || !hasSlots) ? null : onApply,
                    child: Text(
                      applyLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildScrollBody(
    BuildContext context,
    ObservatoryColors c,
    String pickLabel,
  ) {
    final pickIcon = (picking || extracting)
        ? ObservatorySpinner(size: 16, color: c.accent)
        : const Icon(Icons.upload_file_rounded, size: 18);

    return SingleChildScrollView(
      controller: scrollController,
      padding: const EdgeInsets.fromLTRB(22, 0, 22, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (result == null) ...[
            Text(
              subtitle,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: accentColor,
              ),
            ),
            const SizedBox(height: 6),
            Text(bodyCopy, style: Theme.of(context).textTheme.bodySmall),
          ] else
            Row(
              children: [
                Expanded(
                  child: Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: accentColor,
                    ),
                  ),
                ),
                TextButton.icon(
                  style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
                  onPressed: (picking || extracting || applying) ? null : onPickFile,
                  icon: const Icon(Icons.upload_file_rounded, size: 17),
                  label: const Text('Change image'),
                ),
              ],
            ),
          if (activeBytes != null) ...[
            const SizedBox(height: 8),
            SharedImageBanner(
              bytes: activeBytes!,
              fileName: fileName ?? 'timetable.png',
              isSharedSource: isSharedSource,
            ),
          ],
          if (result == null) ...[
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (showOffReadCta)
                  FilledButton.icon(
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                    onPressed: extracting ? null : onReadOnDevice,
                    icon: extracting
                        ? ObservatorySpinner(size: 16, color: Theme.of(context).colorScheme.onPrimary)
                        : const Icon(Icons.document_scanner_outlined, size: 18),
                    label: Text(extracting ? 'Reading…' : 'Read on device'),
                  )
                else
                  FilledButton.icon(
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                    onPressed: (picking || extracting) ? null : onPickFile,
                    icon: pickIcon,
                    label: Text(
                      pickLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                if (onPastePath != null && !extracting)
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                    onPressed: picking ? null : onPastePath,
                    icon: const Icon(Icons.content_paste_rounded, size: 17),
                    label: const Text('Paste path (Ctrl+V)'),
                  ),
                if (error != null && activeBytes != null && !extracting)
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                    onPressed: onRetry,
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text('Retry'),
                  ),
              ],
            ),
          ],
          if (extracting && result == null) ...[
            const SizedBox(height: 14),
            const OcrPreviewSkeleton(stageLabel: 'Reading timetable…'),
          ],
          if (error != null) ...[
            const SizedBox(height: 12),
            Semantics(
              liveRegion: true,
              child: Text(
                error!,
                style: TextStyle(fontSize: 13, color: c.critical),
              ),
            ),
          ],
          if (result != null) ...[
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
