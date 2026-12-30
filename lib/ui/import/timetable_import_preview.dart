import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../core/ai/ocr_confidence_scorer.dart';
import '../../core/ai/vision_extractor.dart';
import '../../core/models/models.dart';
import '../../theme/tokens.dart';
import 'timetable_slot_row.dart';

/// Displays the compact image header card inside the timetable importer.
class SharedImageBanner extends StatelessWidget {
  const SharedImageBanner({
    super.key,
    required this.bytes,
    required this.fileName,
    this.isSharedSource = true,
  });

  final Uint8List bytes;
  final String fileName;
  final bool isSharedSource;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final prefix = isSharedSource ? 'Shared screenshot' : 'Selected image';
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: c.surfaceElevated,
        borderRadius: ObservatoryRadius.card,
        border: Border.all(color: c.hairline),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: Image.memory(
              bytes,
              width: 44,
              height: 44,
              fit: BoxFit.cover,
              excludeFromSemantics: true,
              errorBuilder: (_, __, ___) => Container(
                width: 44,
                height: 44,
                color: c.accentSoft,
                child: Icon(Icons.image_outlined, size: 20, color: c.accent),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  fileName,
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
                  '$prefix · ${(bytes.lengthInBytes / 1024).ceil()} KB',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: c.inkMuted,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Honest confidence-scored preview of extracted courses & weekly slots with
/// above-the-fold Merge/Replace selector, Needs-Review highlighting, and live
/// overlap alerts (`UC-07.3`–`07.4`).
class TimetableResultPreview extends StatelessWidget {
  const TimetableResultPreview({
    super.key,
    required this.result,
    this.scoredSlots,
    this.commitMode = TimetableCommitMode.merge,
    this.onCommitModeChanged,
    this.onRemoveSlot,
    this.onEditSlotRoom,
    this.controlsDisabled = false,
  });

  final ExtractedTimetableResult result;
  final List<ScoredOcrSlot>? scoredSlots;
  final TimetableCommitMode commitMode;
  final ValueChanged<TimetableCommitMode>? onCommitModeChanged;
  final ValueChanged<String>? onRemoveSlot;
  final ValueChanged<ScheduleSlot>? onEditSlotRoom;
  final bool controlsDisabled;

  static String _plural(int n, String singular, String plural) =>
      n == 1 ? '$n $singular' : '$n $plural';

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final courses = result.schedule.courses;
    final activeScored = scoredSlots ?? result.effectiveScoredSlots;
    final reviewSlots = activeScored.where((s) => s.needsReview).toList();
    final verifiedSlots = activeScored.where((s) => !s.needsReview).toList();
    final overlaps = OcrConfidenceScorer.detectOverlaps(
      [for (final s in activeScored) s.slot],
      courses,
    );

    final summary =
        '${_plural(courses.length, 'course', 'courses')} · '
        '${_plural(activeScored.length, 'weekly slot', 'weekly slots')}'
        '${result.droppedRows > 0 ? ' · ${_plural(result.droppedRows, 'unreadable row', 'unreadable rows')} skipped' : ''}';

    String courseLabel(String courseId) =>
        result.schedule.findCourse(courseId)?.displayName ?? courseId;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Divider(color: c.hairline, height: 1),
        const SizedBox(height: 10),
        Text(
          'Read with ${result.modelUsed}',
          style: TextStyle(fontSize: 12, color: c.inkMuted),
        ),
        const SizedBox(height: 4),
        Semantics(
          liveRegion: true,
          child: Text(
            summary,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: c.ink,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        if (onCommitModeChanged != null) ...[
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<TimetableCommitMode>(
              style: ButtonStyle(
                minimumSize: WidgetStateProperty.all(const Size(0, 48)),
              ),
              segments: const [
                ButtonSegment(
                  value: TimetableCommitMode.merge,
                  label: Text('Merge'),
                  icon: Icon(Icons.merge_rounded, size: 17),
                ),
                ButtonSegment(
                  value: TimetableCommitMode.replace,
                  label: Text('Replace'),
                  icon: Icon(Icons.swap_horiz_rounded, size: 17),
                ),
              ],
              selected: {commitMode},
              onSelectionChanged: controlsDisabled
                  ? null
                  : (sel) => onCommitModeChanged!(sel.first),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            commitMode == TimetableCommitMode.merge
                ? 'Merge adds new classes and keeps your existing slots, exams, and grades.'
                : 'Replace swaps your weekly class slots for this term. Exams, manual class changes, and grades stay intact.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
        if (overlaps.isNotEmpty) ...[
          const SizedBox(height: 10),
          Semantics(
            liveRegion: true,
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: c.solarGold.withValues(alpha: 0.14),
                borderRadius: ObservatoryRadius.card,
                border: Border.all(color: c.solarGold.withValues(alpha: 0.5)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.schedule_rounded, size: 16, color: c.high),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '${_plural(overlaps.length, 'time overlap', 'time overlaps')} found',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: c.high,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  for (final w in overlaps.take(3))
                    Text(
                      w.summary,
                      style: TextStyle(
                        fontSize: 12,
                        color: c.ink,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  if (overlaps.length > 3)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        '+ ${_plural(overlaps.length - 3, 'more overlap', 'more overlaps')}',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: c.inkMuted,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
        if (reviewSlots.isNotEmpty) ...[
          const SizedBox(height: 12),
          Row(children: [
            Icon(Icons.warning_amber_rounded, size: 15, color: c.high),
            const SizedBox(width: 6),
            Text('Needs review (${reviewSlots.length})', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: c.high)),
          ]),
          const SizedBox(height: 6),
          for (final s in reviewSlots.take(10))
            TimetableSlotPreviewRow(
              scored: s,
              courseName: courseLabel(s.slot.courseId),
              onRemove: (controlsDisabled || onRemoveSlot == null) ? null : () => onRemoveSlot!(s.slot.id),
              onEditRoom: (controlsDisabled || onEditSlotRoom == null) ? null : () => onEditSlotRoom!(s.slot),
            ),
        ],
        if (verifiedSlots.isNotEmpty && reviewSlots.length < 10) ...[
          const SizedBox(height: 10),
          Row(children: [
            Icon(Icons.check_circle_outline_rounded, size: 15, color: c.calm),
            const SizedBox(width: 6),
            Text('Ready to import (${verifiedSlots.length})', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: c.calm)),
          ]),
          const SizedBox(height: 6),
          for (final s in verifiedSlots.take(10 - reviewSlots.length))
            TimetableSlotPreviewRow(
              scored: s,
              courseName: courseLabel(s.slot.courseId),
              onRemove: (controlsDisabled || onRemoveSlot == null) ? null : () => onRemoveSlot!(s.slot.id),
              onEditRoom: (controlsDisabled || onEditSlotRoom == null) ? null : () => onEditSlotRoom!(s.slot),
            ),
        ],
        if (activeScored.length > 10)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              '+ ${_plural(activeScored.length - 10, 'more slot', 'more slots')}',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: c.accent,
              ),
            ),
          ),
      ],
    );
  }
}
