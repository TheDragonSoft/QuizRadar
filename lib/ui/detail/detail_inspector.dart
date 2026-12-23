import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/models/models.dart';
import '../../core/plan/planner.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';

class AssessmentInspector extends ConsumerWidget {
  const AssessmentInspector({
    super.key,
    required this.assessment,
    required this.onClose,
    this.scrollController,
  });

  final Assessment assessment;
  final VoidCallback onClose;
  final ScrollController? scrollController;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appState = ref.watch(appControllerProvider).value ?? const AppState();
    final c = context.obs;
    final course = appState.schedule.findCourse(assessment.courseId);
    final courseColor = parseHexColor(course?.colorHex ?? '#2563EB');

    return ListView(
      controller: scrollController,
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
      children: [
        Row(
          children: [
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(color: courseColor, shape: BoxShape.circle),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                course != null && course.name.trim().isNotEmpty
                    ? course.name.trim()
                    : assessment.courseName?.trim().isNotEmpty == true
                        ? assessment.courseName!.trim()
                        : assessment.type.label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: c.inkMuted,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            IconButton(
              onPressed: onClose,
              icon: const Icon(Icons.close_rounded, size: 18),
              tooltip: 'Close',
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          assessment.title,
          style: ObservatoryType.display(context, size: 26),
        ),
        const SizedBox(height: 16),

        // Key facts table (honest "—" for every unknown field)
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: c.surfaceElevated,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: c.hairline),
          ),
          child: Column(
            children: [
              _FactRow('Date', assessment.dateIso ?? '—'),
              _FactRow(
                'Time',
                assessment.startTime != null
                    ? '${assessment.startTime}${assessment.endTime != null ? ' – ${assessment.endTime}' : ''}'
                    : '—',
              ),
              _FactRow('Room', assessment.room ?? '—'),
              _FactRow('Instructor', assessment.instructor ?? '—'),
              _FactRow('Status', assessment.submissionStatus.label),
              if (assessment.cutoffIso != null)
                _FactRow('Cut-off', assessment.cutoffIso!),
              if (assessment.rawScore != null)
                _FactRow(
                  'Score',
                  '${assessment.rawScore} / ${assessment.maxScore ?? '—'}',
                ),
            ],
          ),
        ),

        if (assessment.provenanceNote != null) ...[
          const SizedBox(height: 12),
          Text(
            assessment.provenanceNote!,
            style: TextStyle(fontSize: 12.5, color: c.inkMuted),
          ),
        ],

        if (assessment.warnings.isNotEmpty) ...[
          const SizedBox(height: 14),
          for (final w in assessment.warnings)
            Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: c.high.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: c.high.withValues(alpha: 0.35)),
              ),
              child: Row(
                children: [
                  Icon(Icons.priority_high_rounded, size: 16, color: c.high),
                  const SizedBox(width: 8),
                  Expanded(child: Text(w, style: TextStyle(fontSize: 13, color: c.ink))),
                ],
              ),
            ),
        ],

        if (assessment.feedback != null && assessment.feedback!.isNotEmpty) ...[
          const SizedBox(height: 18),
          Text('Instructor feedback', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: c.surfaceElevated,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: c.hairline),
            ),
            child: Text(assessment.feedback!, style: TextStyle(fontSize: 13, color: c.ink)),
          ),
        ],

        if (assessment.topics.isNotEmpty) ...[
          const SizedBox(height: 18),
          Text('Topics checklist', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 6),
          for (final topic in assessment.topics)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              controlAffinity: ListTileControlAffinity.leading,
              title: Text(topic, style: TextStyle(fontSize: 13.5, color: c.ink)),
              value: appState.completedTopics.contains(
                topicKeyFor(assessment.id, topic),
              ),
              onChanged: (_) => ref
                  .read(appControllerProvider.notifier)
                  .toggleTopic(assessment.id, topic),
            ),
        ],

        if (assessment.sourceSnippet != null &&
            assessment.sourceSnippet!.isNotEmpty) ...[
          const SizedBox(height: 18),
          Text('Source notice', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Text(
            assessment.sourceSnippet!,
            style: TextStyle(fontSize: 13, height: 1.45, color: c.inkMuted),
          ),
        ],

        const SizedBox(height: 22),
        Row(
          children: [
            if (assessment.sourceUrl != null)
              Expanded(
                child: FilledButton.icon(
                  onPressed: () {
                    final uri = Uri.tryParse(assessment.sourceUrl!);
                    if (uri != null &&
                        (uri.scheme == 'https' || uri.scheme == 'http')) {
                      launchUrl(uri, mode: LaunchMode.externalApplication);
                    }
                  },
                  icon: const Icon(Icons.open_in_new_rounded, size: 16),
                  label: const Text('Open in LMS'),
                ),
              ),
            if (assessment.source == AssessmentSource.manual) ...[
              if (assessment.sourceUrl != null) const SizedBox(width: 10),
              OutlinedButton.icon(
                onPressed: () async {
                  await ref
                      .read(appControllerProvider.notifier)
                      .deleteAssessment(assessment.id);
                  if (context.mounted) onClose();
                },
                icon: Icon(Icons.delete_outline_rounded, size: 16, color: c.critical),
                label: Text('Delete', style: TextStyle(color: c.critical)),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

class ChangeInspector extends StatelessWidget {
  const ChangeInspector({
    super.key,
    required this.event,
    required this.onClose,
  });

  final ChangeEvent event;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  event.courseId != null
                      ? '${event.courseId} · ${event.kind.label}'
                      : event.kind.label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: c.accent,
                  ),
                ),
              ),
              IconButton(
                onPressed: onClose,
                icon: const Icon(Icons.close_rounded, size: 18),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            event.title,
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: c.ink),
          ),
          const SizedBox(height: 10),
          Text(
            event.summary,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: c.ink,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          if (event.detail != null && event.detail!.isNotEmpty) ...[
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: c.surfaceElevated,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: c.hairline),
              ),
              child: Text(
                event.detail!,
                style: TextStyle(fontSize: 13.5, height: 1.45, color: c.ink),
              ),
            ),
          ],
          const SizedBox(height: 12),
          Text(
            'Detected ${_safeUtcStamp(event.detectedAtIso)}',
            style: TextStyle(
              fontSize: 12,
              color: c.inkMuted,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }

  static String _safeUtcStamp(String raw) {
    final clean = raw.replaceFirst('T', ' ');
    return clean.length >= 16 ? '${clean.substring(0, 16)} UTC' : clean;
  }
}

class _FactRow extends StatelessWidget {
  const _FactRow(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 88,
            child: Text(label, style: TextStyle(fontSize: 12.5, color: c.inkMuted)),
          ),
          Expanded(
            child: Text(
              value,
              style: ObservatoryType.mono(
                context,
                size: 12.5,
                weight: FontWeight.w500,
                color: c.ink,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
