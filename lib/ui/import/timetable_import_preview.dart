import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../core/ai/vision_extractor.dart';
import '../../theme/tokens.dart';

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
        borderRadius: BorderRadius.circular(10),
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

/// Honest preview of extracted courses and weekly slots before writing to SQLite.
class TimetableResultPreview extends StatelessWidget {
  const TimetableResultPreview({super.key, required this.result});

  static const _dayNames = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
  static const _maxPreviewSlots = 10;

  final ExtractedTimetableResult result;

  static String _plural(int n, String singular, String plural) =>
      n == 1 ? '$n $singular' : '$n $plural';

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final courses = result.schedule.courses;
    final slots = result.schedule.slots;
    final overflowCount = slots.length > _maxPreviewSlots
        ? slots.length - _maxPreviewSlots
        : 0;
    final summary =
        '${_plural(courses.length, 'course', 'courses')} · '
        '${_plural(slots.length, 'weekly slot', 'weekly slots')}'
        '${result.droppedRows > 0 ? ' · ${_plural(result.droppedRows, 'unreadable row', 'unreadable rows')} skipped' : ''}';

    return Semantics(
      liveRegion: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Divider(color: c.hairline),
          const SizedBox(height: 10),
          Text(
            'Read with ${result.modelUsed}',
            style: TextStyle(fontSize: 12.5, color: c.inkMuted),
          ),
          const SizedBox(height: 6),
          Text(
            summary,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: c.ink,
            ),
          ),
          const SizedBox(height: 10),
          for (final course in courses)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                '${course.name} (${course.id})',
                style: TextStyle(fontSize: 13, color: c.ink),
              ),
            ),
          if (slots.isNotEmpty) ...[
            const SizedBox(height: 8),
            for (final s in slots.take(_maxPreviewSlots))
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Expanded(
                      child: Text(
                        '${_dayNames[s.dayIndex.clamp(0, 6)]} ${s.startTime}–${s.endTime} · '
                        '${result.schedule.findCourse(s.courseId)?.name ?? s.courseId}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: c.inkMuted,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      (s.room?.trim().isNotEmpty ?? false) ? s.room!.trim() : '—',
                      softWrap: false,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: c.inkMuted,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
            if (overflowCount > 0) ...[
              const SizedBox(height: 4),
              Text(
                '+ ${_plural(overflowCount, 'more slot', 'more slots')}',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: c.accent,
                ),
              ),
            ],
          ],
          const SizedBox(height: 10),
          Text(
            'Applying replaces your current weekly class slots with the schedule above.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}
