import 'package:flutter/material.dart';

import '../../core/ai/event_parser_json.dart';
import '../../theme/tokens.dart';

/// Strict Honesty-Doctrine preview of assessments, schedule exceptions, and
/// timetable slots decoded from an offline notice/text parse (`INV-01`).
class NoticeParserPreview extends StatelessWidget {
  const NoticeParserPreview({
    super.key,
    required this.result,
    this.elapsed,
  });

  final ParsedEventPayload result;
  final Duration? elapsed;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final latency = elapsed == null
        ? ''
        : ' · ${(elapsed!.inMilliseconds / 1000).toStringAsFixed(1)}s';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 14),
        Text(
          '${result.modelUsed}$latency',
          style: ObservatoryType.mono(context, size: 11.2, color: c.accent),
        ),
        const SizedBox(height: 8),
        for (final a in result.assessments)
          _ParsedRowCard(
            title: a.title,
            subtitle:
                '${a.courseName ?? a.courseId ?? kUnknownDisplay} · ${a.dateIso ?? kUnknownDisplay} ${a.startTime ?? ''}'
                    .trim(),
            trailing: a.room ?? kUnknownDisplay,
          ),
        for (final p in result.proposals)
          _ParsedRowCard(
            title: p.headline,
            subtitle: p.provenanceNote,
            trailing: p.newRoom ?? p.dateIso,
          ),
        if (result.slots.isNotEmpty)
          _ParsedRowCard(
            title: '${result.slots.length} timetable slot(s) parsed',
            subtitle: '${result.courses.length} course(s) detected',
            trailing: 'Schedule',
          ),
      ],
    );
  }
}

class _ParsedRowCard extends StatelessWidget {
  const _ParsedRowCard({
    required this.title,
    required this.subtitle,
    required this.trailing,
  });

  final String title;
  final String subtitle;
  final String trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: c.surfaceElevated,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.hairline),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: c.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(fontSize: 11.8, color: c.inkMuted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 120),
            child: Text(
              trailing,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: ObservatoryType.mono(context, size: 11, color: c.accent),
            ),
          ),
        ],
      ),
    );
  }
}
