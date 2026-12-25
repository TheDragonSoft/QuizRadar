import 'package:flutter/material.dart';

import '../../core/ai/edge_ai_service.dart';
import '../../core/ai/ocr_confidence_scorer.dart';
import '../../core/ai/vision_extractor.dart';
import '../../core/models/models.dart';
import '../../theme/tokens.dart';
import '../shared/observatory_ui.dart';

/// Compact, high-contrast preview row for one extracted timetable slot (`UC-07.3`).
class TimetableSlotPreviewRow extends StatelessWidget {
  const TimetableSlotPreviewRow({
    super.key,
    required this.scored,
    required this.courseName,
    this.onRemove,
    this.onEditRoom,
  });

  static const _dayNames = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];

  final ScoredOcrSlot scored;
  final String courseName;
  final VoidCallback? onRemove;
  final VoidCallback? onEditRoom;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final s = scored.slot;
    final needsReview = scored.needsReview;
    final dayLabel = _dayNames[s.dayIndex.clamp(0, 6)];
    final roomLabel = (s.room?.trim().isNotEmpty ?? false)
        ? s.room!.trim()
        : kUnknownDisplay;
    final paritySuffix = s.weekParity == WeekParity.every
        ? ''
        : ' · ${s.weekParity.label}';

    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
      decoration: BoxDecoration(
        color: needsReview
            ? c.solarGold.withValues(alpha: 0.14)
            : c.surfaceElevated,
        borderRadius: ObservatoryRadius.card,
        border: Border.all(
          color: needsReview
              ? c.solarGold.withValues(alpha: 0.5)
              : c.hairline,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (needsReview) ...[
                Icon(
                  Icons.warning_amber_rounded,
                  size: 16,
                  color: c.high,
                  semanticLabel: 'Needs review',
                ),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      courseName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: c.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$dayLabel ${s.startTime}–${s.endTime}$paritySuffix · Room $roomLabel',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: c.inkMuted,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              if (onEditRoom != null)
                IconButton(
                  tooltip: 'Edit room for $courseName',
                  constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                  icon: Icon(Icons.edit_outlined, size: 18, color: c.inkMuted),
                  onPressed: onEditRoom,
                ),
              if (onRemove != null)
                IconButton(
                  tooltip: 'Remove $courseName slot',
                  constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                  icon: Icon(Icons.close_rounded, size: 18, color: c.inkMuted),
                  onPressed: onRemove,
                ),
            ],
          ),
          if (scored.reasons.isNotEmpty) ...[
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final r in scored.reasons)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: c.surface,
                        borderRadius: ObservatoryRadius.chip,
                        border: Border.all(
                          color: c.solarGold.withValues(alpha: 0.5),
                        ),
                      ),
                      child: Text(
                        r.label,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: c.high,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Shows an inline dialog to edit a single preview slot's room string,
/// owning the `TextEditingController` lifecycle cleanly across route animations.
Future<String?> showEditSlotRoomDialog(
  BuildContext context, {
  String? initialRoom,
}) => showDialog<String>(
  context: context,
  builder: (_) => _EditSlotRoomDialog(initialRoom: initialRoom),
);

class _EditSlotRoomDialog extends StatefulWidget {
  const _EditSlotRoomDialog({this.initialRoom});
  final String? initialRoom;

  @override
  State<_EditSlotRoomDialog> createState() => _EditSlotRoomDialogState();
}

class _EditSlotRoomDialogState extends State<_EditSlotRoomDialog> {
  late final TextEditingController _ctrl = TextEditingController(
    text: widget.initialRoom ?? '',
  );

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _submit() => Navigator.pop(context, _ctrl.text.trim());

  @override
  Widget build(BuildContext context) => ObservatoryDialogFrame(
    title: 'Edit room',
    maxWidth: 400,
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: _submit, child: const Text('Save')),
    ],
    child: TextField(
      controller: _ctrl,
      autofocus: true,
      textInputAction: TextInputAction.done,
      onSubmitted: (_) => _submit(),
      decoration: const InputDecoration(hintText: 'e.g. D204 or G202 B'),
    ),
  );
}

/// Re-scores a single slot after an inline room edit without discarding
/// unrelated OCR review reasons.
ScoredOcrSlot rescoreEditedSlotRoom(ScoredOcrSlot prev, String updatedRoom) {
  final nextReasons = List<OcrReviewReason>.from(prev.reasons);
  if (updatedRoom.isEmpty) {
    if (!nextReasons.contains(OcrReviewReason.missingRoom)) {
      nextReasons.add(OcrReviewReason.missingRoom);
    }
  } else {
    nextReasons.remove(OcrReviewReason.missingRoom);
  }
  return prev.copyWith(
    slot: updatedRoom.isEmpty
        ? prev.slot.copyWith(clearRoom: true)
        : prev.slot.copyWith(room: updatedRoom),
    confidence: nextReasons.isEmpty
        ? OcrSlotConfidence.high
        : OcrSlotConfidence.needsReview,
    reasons: nextReasons,
  );
}

/// Resolves honest subtitle + body explanation for the active import backend.
(String subtitle, String body) timetableImportModeCopy({
  required AiBackendMode mode,
  required String edgeModelId,
  required String localAiModel,
  required bool ocrSupported,
  required bool isSharedEntry,
}) {
  final model = EdgeAiService.modelById(edgeModelId);
  return switch (mode) {
    AiBackendMode.onDeviceEdge => (
      'On-device import',
      ocrSupported
          ? 'Runs locally on this device. Uses fast offline text reading first, then ${model.name} if needed.'
          : 'Runs locally on this device using ${model.name}. Choose a PNG, JPG, or WebP screenshot.',
    ),
    AiBackendMode.geminiByok => ('Gemini API', VisionExtractor.verbatimDisclosure),
    AiBackendMode.localOpenAi => (
      'Local server ($localAiModel)',
      'Sends the image only to your configured local server.',
    ),
    AiBackendMode.off => (
      (isSharedEntry || ocrSupported) ? 'Offline text reading' : 'AI import off',
      isSharedEntry
          ? 'AI import is off in Settings. You can still read this screenshot offline on your device — nothing is uploaded, and your setting stays off.'
          : (ocrSupported
                ? 'AI import is off in Settings. You can still pick a timetable screenshot to read it offline on this device.'
                : 'AI import is turned off. Turn on On-Device AI, Gemini, or Local Server in Settings first.'),
    ),
  };
}
