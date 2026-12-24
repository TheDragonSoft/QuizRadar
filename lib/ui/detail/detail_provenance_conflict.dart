import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../shared/external_link_launcher.dart';

/// Side-by-side Conflict Resolution (`UC-08.4`), Evidence Provenance list,
/// and Override Reset Preview (`UC-04.5`).
class DetailProvenanceAndConflict extends ConsumerWidget {
  const DetailProvenanceAndConflict({
    super.key,
    required this.assessment,
    required this.isReadOnly,
  });

  final Assessment assessment;
  final bool isReadOnly;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.obs;
    final radarState = ref.watch(radarNotifierProvider).valueOrNull;
    final evidence = (radarState?.evidence ?? const <AssessmentEvidence>[])
        .where((e) => e.assessmentId == assessment.id)
        .toList();
    final override = radarState?.overrides[assessment.id];
    final hasFieldOverrides =
        override != null && override.overriddenFields.isNotEmpty;
    final isConflicted =
        assessment.effectiveLifecycleState == AssessmentLifecycleState.conflicted ||
        assessment.effectiveConfidence == ConfidenceTier.conflicted;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (isConflicted && evidence.isNotEmpty) ...[
          _ConflictResolutionBox(
            assessment: assessment,
            evidence: evidence,
            hasOverride: hasFieldOverrides,
            isReadOnly: isReadOnly,
          ),
          const SizedBox(height: 14),
        ],
        if (hasFieldOverrides) ...[
          _OverrideResetStrip(
            assessment: assessment,
            userOverride: override,
            evidence: evidence,
            isReadOnly: isReadOnly,
          ),
          const SizedBox(height: 12),
        ],
        if (assessment.provenanceNote != null &&
            assessment.provenanceNote!.isNotEmpty) ...[
          Text(
            assessment.provenanceNote!,
            style: TextStyle(fontSize: 12.5, color: c.inkMuted),
          ),
          const SizedBox(height: 10),
        ],
        if (evidence.length > 1) ...[
          Text('Sources (${evidence.length})',
              style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 6),
          for (final ev in evidence)
            Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: c.surfaceElevated,
                borderRadius: ObservatoryRadius.chip,
                border: Border.all(color: c.hairline),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          ev.source.label,
                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.ink),
                        ),
                        Text(
                          '${ev.extractedDateIso ?? kUnknownDisplay}${ev.extractedTime != null ? ' · ${ev.extractedTime}' : ''}${ev.extractedRoom != null ? ' · ${ev.extractedRoom}' : ''}',
                          style: ObservatoryType.mono(context, size: 11),
                        ),
                      ],
                    ),
                  ),
                  if (ev.sourceUrl != null)
                    IconButton(
                      tooltip: 'Open ${ev.source.label} link',
                      constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                      icon: Icon(Icons.open_in_new_rounded, size: 16, color: c.accent),
                      onPressed: () => launchSafeExternalUrl(context, ev.sourceUrl),
                    ),
                ],
              ),
            ),
        ],
      ],
    );
  }
}

class _ConflictResolutionBox extends ConsumerWidget {
  const _ConflictResolutionBox({
    required this.assessment,
    required this.evidence,
    required this.hasOverride,
    required this.isReadOnly,
  });

  final Assessment assessment;
  final List<AssessmentEvidence> evidence;
  final bool hasOverride;
  final bool isReadOnly;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.obs;
    final candidates = evidence.take(2).toList();

    Widget candidateCard(AssessmentEvidence ev) => Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: ObservatoryRadius.chip,
        border: Border.all(color: c.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(ev.source.label, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: c.ink)),
          const SizedBox(height: 4),
          Text('Date: ${ev.extractedDateIso ?? kUnknownDisplay}', style: ObservatoryType.mono(context, size: 11.5, color: c.ink)),
          Text('Time: ${ev.extractedTime ?? kUnknownDisplay}', style: ObservatoryType.mono(context, size: 11.5, color: c.ink)),
          Text('Room: ${ev.extractedRoom ?? kUnknownDisplay}', style: ObservatoryType.mono(context, size: 11.5, color: c.ink)),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 44),
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
              onPressed: isReadOnly
                  ? null
                  : () => ref
                      .read(radarNotifierProvider.notifier)
                      .resolveConflict(assessment.id, UseEvidenceChoice(ev.id)),
              child: Text(
                'Choose ${ev.source.label}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ],
      ),
    );

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: c.critical.withValues(alpha: 0.08),
        borderRadius: ObservatoryRadius.card,
        border: Border.all(color: c.critical.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.compare_arrows_rounded, size: 17, color: c.critical),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Sources disagree — choose which details to keep',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.critical),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (ctx, box) => (box.maxWidth >= 310 && candidates.length == 2)
                ? IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: candidateCard(candidates[0])),
                        const SizedBox(width: 8),
                        Expanded(child: candidateCard(candidates[1])),
                      ],
                    ),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [for (var i = 0; i < candidates.length; i++) ...[if (i > 0) const SizedBox(height: 8), candidateCard(candidates[i])]],
                  ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              if (hasOverride)
                OutlinedButton(
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
                  onPressed: isReadOnly
                      ? null
                      : () => ref
                          .read(radarNotifierProvider.notifier)
                          .resolveConflict(
                            assessment.id,
                            CustomValueChoice(
                              dateIso: assessment.dateIso,
                              startTime: assessment.startTime,
                              endTime: assessment.endTime,
                              room: assessment.room,
                            ),
                          ),
                  child: const Text('Keep my edit'),
                ),
              if (candidates.length >= 2)
                OutlinedButton(
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
                  onPressed: isReadOnly
                      ? null
                      : () => ref
                          .read(radarNotifierProvider.notifier)
                          .splitEvidence(assessment.id, candidates.last.id),
                  child: const Text('Split into two'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _OverrideResetStrip extends ConsumerWidget {
  const _OverrideResetStrip({
    required this.assessment,
    required this.userOverride,
    required this.evidence,
    required this.isReadOnly,
  });

  final Assessment assessment;
  final AssessmentOverride userOverride;
  final List<AssessmentEvidence> evidence;
  final bool isReadOnly;

  static const _fieldLabels = {
    'dateIso': 'date', 'startTime': 'time', 'endTime': 'end time',
    'cutoffIso': 'cut-off', 'room': 'room', 'title': 'title',
    'type': 'type', 'group': 'group', 'instructor': 'instructor',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.obs;
    final fields = userOverride.overriddenFields.keys
        .map((k) => _fieldLabels[k] ?? k)
        .join(', ');
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: c.accentSoft,
        borderRadius: ObservatoryRadius.chip,
        border: Border.all(color: c.accent.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Icon(Icons.edit_note_rounded, size: 17, color: c.accent),
          const SizedBox(width: 8),
          Expanded(
            child: Text('Edited by you ($fields)', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.ink)),
          ),
          TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
            onPressed: isReadOnly
                ? null
                : () => ref
                    .read(radarNotifierProvider.notifier)
                    .resetOverrides(assessment.id),
            child: const Text('Reset to synced'),
          ),
        ],
      ),
    );
  }
}
