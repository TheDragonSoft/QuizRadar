import 'package:flutter/material.dart';

import '../../core/ai/ocr_confidence_scorer.dart';
import '../../theme/tokens.dart';
import '../shared/observatory_ui.dart';

/// Calm 3-step visual progress indicator (`1. Pick -> 2. Scan -> 3. Review`)
/// rendered at the top of the mobile timetable import sheet.
class MobileImportStepBar extends StatelessWidget {
  const MobileImportStepBar({super.key, required this.activeStep});
  final int activeStep;

  static const _labels = ['1. Pick', '2. Scan', '3. Review'];

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return Row(
      children: [
        for (var i = 0; i < _labels.length; i++) ...[
          if (i > 0)
            Expanded(
              child: Container(
                height: 1.5,
                margin: const EdgeInsets.symmetric(horizontal: 6),
                color: i <= activeStep ? c.accent : c.hairline,
              ),
            ),
          Flexible(
            flex: 0,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(
                color: i == activeStep
                    ? c.accentSoft
                    : (i < activeStep ? c.calm.withValues(alpha: 0.12) : c.surfaceElevated),
                borderRadius: ObservatoryRadius.pill,
                border: Border.all(
                  color: i == activeStep
                      ? c.accent
                      : (i < activeStep ? c.calm.withValues(alpha: 0.35) : c.hairline),
                ),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  _labels[i],
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: i == activeStep ? FontWeight.w700 : FontWeight.w600,
                    color: i == activeStep ? c.accent : (i < activeStep ? c.calm : c.inkMuted),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Sticky safe-area bottom action bar for the timetable import dialog & mobile sheet.
class TimetableImportFooterBar extends StatelessWidget {
  const TimetableImportFooterBar({
    super.key,
    required this.isSheet,
    required this.hasResult,
    required this.slotCount,
    required this.commitMode,
    required this.showOffReadCta,
    required this.picking,
    required this.extracting,
    required this.applying,
    required this.pickLabel,
    required this.onCancel,
    required this.onApply,
    required this.onPickFile,
    required this.onReadOnDevice,
  });

  final bool isSheet;
  final bool hasResult;
  final int slotCount;
  final TimetableCommitMode commitMode;
  final bool showOffReadCta;
  final bool picking;
  final bool extracting;
  final bool applying;
  final String pickLabel;
  final VoidCallback onCancel;
  final VoidCallback onApply;
  final VoidCallback onPickFile;
  final VoidCallback onReadOnDevice;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final applyLabel = applying
        ? 'Saving…'
        : (commitMode == TimetableCommitMode.merge ? 'Merge schedule' : 'Replace schedule');
    final bottomInset = isSheet ? MediaQuery.paddingOf(context).bottom : 0.0;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 12, 20, 16 + bottomInset),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (isSheet && hasResult && slotCount > 0) ...[
            Text(
              'Import $slotCount ${slotCount == 1 ? 'class' : 'classes'}',
              style: ObservatoryType.mono(context, size: 11.5, color: c.inkMuted, weight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
          ],
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
                onPressed: applying ? null : onCancel,
                child: const Text('Cancel'),
              ),
              const SizedBox(width: 8),
              if (hasResult)
                Flexible(
                  child: FilledButton(
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                    onPressed: (applying || slotCount == 0) ? null : onApply,
                    child: Text(applyLabel, maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
                )
              else if (isSheet)
                Flexible(
                  child: showOffReadCta
                      ? FilledButton.icon(
                          style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                          onPressed: extracting ? null : onReadOnDevice,
                          icon: extracting
                              ? ObservatorySpinner(size: 16, color: Theme.of(context).colorScheme.onPrimary)
                              : const Icon(Icons.document_scanner_outlined, size: 18),
                          label: Text(extracting ? 'Reading…' : 'Read on device', maxLines: 1, overflow: TextOverflow.ellipsis),
                        )
                      : FilledButton.icon(
                          style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                          onPressed: (picking || extracting) ? null : onPickFile,
                          icon: (picking || extracting)
                              ? ObservatorySpinner(size: 16, color: Theme.of(context).colorScheme.onPrimary)
                              : const Icon(Icons.upload_file_rounded, size: 18),
                          label: Text(pickLabel, maxLines: 1, overflow: TextOverflow.ellipsis),
                        ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
