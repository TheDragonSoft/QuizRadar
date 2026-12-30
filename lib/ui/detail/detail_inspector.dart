import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../core/util/date_formatters.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../radar/assessment_form_sheet.dart';
import '../shared/external_link_launcher.dart';
import '../shared/observatory_ui.dart';
import 'detail_checklist_notes.dart';
import 'detail_provenance_conflict.dart';

/// Live assessment detail inspector (`UC-04.4`–`04.10`, `UC-08.4`).
class AssessmentInspector extends ConsumerWidget {
  const AssessmentInspector({
    super.key, required this.assessment, required this.onClose,
    this.scrollController, this.showCloseButton = true,
  });

  final Assessment assessment;
  final VoidCallback onClose;
  final ScrollController? scrollController;
  final bool showCloseButton;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appState = ref.watch(appControllerProvider).value ?? const AppState();
    final c = context.obs;
    final isReadOnly = appState.isViewingArchived;
    final live = appState.assessments.cast<Assessment?>().firstWhere(
          (a) => a?.id == assessment.id,
          orElse: () => assessment,
        ) ??
        assessment;
    final course = appState.schedule.findCourse(live.courseId);
    final courseColor = parseHexColor(course?.colorHex ?? kDefaultCourseColorHex);
    final lifecycle = live.effectiveLifecycleState;
    final isDone = lifecycle == AssessmentLifecycleState.submitted ||
        lifecycle == AssessmentLifecycleState.graded;
    final isDismissed = lifecycle == AssessmentLifecycleState.dismissed;

    return ListView(
      controller: scrollController,
      padding: EdgeInsets.fromLTRB(20, showCloseButton ? 16 : 8, 20, 28 + MediaQuery.paddingOf(context).bottom),
      children: [
        ExcludeSemantics(
          child: Container(
            height: 3, margin: const EdgeInsets.only(bottom: 12),
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: [courseColor, courseColor.withValues(alpha: 0.12)]),
              borderRadius: ObservatoryRadius.pill,
            ),
          ),
        ),
        Row(
          children: [
            ExcludeSemantics(child: Container(width: 10, height: 10, decoration: BoxDecoration(color: courseColor, shape: BoxShape.circle))),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                course?.displayName ?? live.courseName ?? live.type.label,
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.inkMuted),
                maxLines: 1, overflow: TextOverflow.ellipsis,
              ),
            ),
            if (showCloseButton)
              IconButton(onPressed: onClose, icon: const Icon(Icons.close_rounded, size: 18), tooltip: 'Close'),
          ],
        ),
        const SizedBox(height: 4),
        Text(live.title, style: ObservatoryType.display(context, size: 22)),
        const SizedBox(height: 12),

        // Quick action bar (disabled cleanly on archived terms)
        Semantics(
          enabled: !isReadOnly,
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.tonalIcon(
              style: FilledButton.styleFrom(minimumSize: const Size(0, ObservatoryTouch.mobileMin)),
              onPressed: isReadOnly ? null : () { ObservatoryHaptics.success(); ref.read(radarNotifierProvider.notifier).markSubmitted(live.id, submitted: !isDone); },
              icon: _swapped(context, Icon(isDone ? Icons.undo_rounded : Icons.check_rounded, key: ValueKey(isDone), size: 17)),
              label: _swapped(context, Text(isDone ? 'Mark active' : 'Mark done', key: ValueKey(isDone))),
            ),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, ObservatoryTouch.mobileMin)),
              onPressed: isReadOnly ? null : () { ObservatoryHaptics.confirm(); showAssessmentFormSheet(context, existing: live); },
              icon: const Icon(Icons.edit_outlined, size: 16),
              label: const Text('Edit'),
            ),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, ObservatoryTouch.mobileMin)),
              onPressed: isReadOnly ? null : () { ObservatoryHaptics.selection(); ref.read(radarNotifierProvider.notifier).togglePin(live.id); },
              icon: _swapped(context, Icon(live.isPinned ? Icons.push_pin_rounded : Icons.push_pin_outlined, key: ValueKey(live.isPinned), size: 16, color: live.isPinned ? c.solarGold : null)),
              label: _swapped(context, Text(live.isPinned ? 'Pinned' : 'Pin', key: ValueKey(live.isPinned))),
            ),
          ]),
        ),
        const SizedBox(height: 14),

        // Key facts card (strict Honesty Doctrine "—")
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: c.surfaceElevated,
            borderRadius: ObservatoryRadius.card,
            border: Border.all(color: c.hairline),
          ),
          child: Column(
            children: [
              _FactRow('Date', formatHumanDate(live.dateIso)),
              _FactRow(
                'Time',
                live.startTime != null
                    ? '${live.startTime}${live.endTime != null ? ' – ${live.endTime}' : ''}'
                    : kUnknownDisplay,
              ),
              _FactRow('Room', live.room ?? kUnknownDisplay),
              _FactRow('Instructor', live.instructor ?? kUnknownDisplay),
              _FactRow('Status', live.submissionStatus.label),
              if (live.weightPercent != null) _FactRow('Weight', '${live.weightPercent!.toStringAsFixed(0)}%'),
              if (live.cutoffIso != null) _FactRow('Cut-off', formatHumanTimestamp(live.cutoffIso)),
              if (live.rawScore != null) _FactRow('Score', '${live.rawScore} / ${live.maxScore ?? kUnknownDisplay}'),
            ],
          ),
        ),
        const SizedBox(height: 12),

        DetailProvenanceAndConflict(assessment: live, isReadOnly: isReadOnly),

        if (live.feedback != null && live.feedback!.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text('Instructor feedback', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: c.surfaceElevated,
              borderRadius: ObservatoryRadius.chip,
              border: Border.all(color: c.hairline),
            ),
            child: Text(live.feedback!, style: TextStyle(fontSize: 13, color: c.ink)),
          ),
        ],

        const SizedBox(height: 16),
        DetailChecklistAndNotes(assessment: live, isReadOnly: isReadOnly),

        if (live.sourceSnippet != null && live.sourceSnippet!.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text('Source notice', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 6),
          Text(live.sourceSnippet!, style: TextStyle(fontSize: 13, height: 1.45, color: c.inkMuted)),
        ],

        const SizedBox(height: 20),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (live.sourceUrl != null)
              FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                onPressed: () => launchSafeExternalUrl(context, live.sourceUrl),
                icon: const Icon(Icons.open_in_new_rounded, size: 16),
                label: Text('Open in ${live.source.label}'),
              ),
            if (!isReadOnly)
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, ObservatoryTouch.mobileMin)),
                onPressed: () async {
                  ObservatoryHaptics.destructive();
                  final radar = ref.read(radarNotifierProvider.notifier);
                  if (isDismissed) {
                    await radar.markSubmitted(live.id, submitted: false);
                  } else {
                    await radar.dismissAssessment(live.id);
                    if (context.mounted) onClose();
                  }
                },
                icon: Icon(isDismissed ? Icons.restore_rounded : Icons.visibility_off_outlined, size: 16),
                label: Text(isDismissed ? 'Restore' : 'Dismiss'),
              ),
            if (!isReadOnly && live.source == AssessmentSource.manual)
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, ObservatoryTouch.mobileMin)),
                onPressed: () async {
                  ObservatoryHaptics.destructive();
                  final ok = await showObservatoryConfirmDialog(
                    context, title: 'Delete assessment?',
                    body: 'Removes "${live.title}" from your radar and schedule. This cannot be undone.',
                    confirmLabel: 'Delete', destructive: true,
                  );
                  if (!ok || !context.mounted) return;
                  await ref.read(appControllerProvider.notifier).deleteAssessment(live.id);
                  if (context.mounted) onClose();
                },
                icon: Icon(Icons.delete_outline_rounded, size: 16, color: c.critical),
                label: Text('Delete', style: TextStyle(color: c.critical)),
              ),
          ],
        ),
      ],
    );
  }
}

class ChangeInspector extends ConsumerWidget {
  const ChangeInspector({super.key, required this.event, required this.onClose, this.showCloseButton = true});

  final ChangeEvent event;
  final VoidCallback onClose;
  final bool showCloseButton;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.obs;
    final courses = ref.watch(coursesNotifierProvider).valueOrNull?.schedule;
    final courseName = courses?.findCourse(event.courseId)?.displayName;
    final headerLabel = courseName != null
        ? '$courseName · ${event.kind.label}'
        : (event.courseId != null && !event.courseId!.startsWith('course_')
            ? '${event.courseId} · ${event.kind.label}'
            : event.kind.label);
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
                  headerLabel,
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.accent),
                ),
              ),
            if (showCloseButton)
              IconButton(tooltip: 'Close', onPressed: onClose, icon: const Icon(Icons.close_rounded, size: 18)),
            ],
          ),
          const SizedBox(height: 4),
          Text(event.title, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: c.ink)),
          const SizedBox(height: 10),
          Text(event.summary, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: c.ink)),
          if (event.detail != null && event.detail!.isNotEmpty) ...[
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: c.surfaceElevated,
                borderRadius: ObservatoryRadius.card,
                border: Border.all(color: c.hairline),
              ),
              child: Text(event.detail!, style: TextStyle(fontSize: 13.5, height: 1.45, color: c.ink)),
            ),
          ],
          const SizedBox(height: 12),
          Text(
            'Detected ${formatHumanTimestamp(event.detectedAtIso)}',
            style: ObservatoryType.mono(context, size: 12),
          ),
        ],
      ),
    );
  }
}

Widget _swapped(BuildContext context, Widget child) =>
    AnimatedSwitcher(duration: ObservatoryMotion.resolve(context, ObservatoryMotion.fast), child: child);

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
          SizedBox(width: 88, child: Text(label, style: TextStyle(fontSize: 12.5, color: c.inkMuted))),
          Expanded(child: Text(value, style: ObservatoryType.mono(context, size: 12.5, color: c.ink))),
        ],
      ),
    );
  }
}
