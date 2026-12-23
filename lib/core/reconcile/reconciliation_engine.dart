import '../models/models.dart';
import 'reconciliation_matcher.dart';
import 'reconciliation_models.dart';
import 'reconciliation_resolution.dart';

export 'reconciliation_matcher.dart';
export 'reconciliation_models.dart';

/// Pure-Dart multi-source evidence reconciliation, conflict flagging,
/// user-override precedence (`INV-04`), and dismissed non-resurrection (`UC-08.3`–`08.5`).
class ReconciliationEngine {
  const ReconciliationEngine();

  static const _matcher = ReconciliationMatcher();

  ReconciliationResult reconcile({
    required Assessment candidate,
    required AssessmentEvidence incomingEvidence,
    required List<Assessment> existingAssessments,
    required List<AssessmentEvidence> existingEvidence,
    required Map<String, AssessmentOverride> overrides,
    required Set<String> splitExclusions,
    required DateTime nowUtc,
  }) {
    final matched = _matcher.findMatch(
      incoming: candidate,
      incomingEvidence: incomingEvidence,
      existingAssessments: existingAssessments,
      existingEvidence: existingEvidence,
      splitExclusions: splitExclusions,
    );

    if (matched == null) {
      final ev = incomingEvidence.copyWith(assessmentId: candidate.id, isConflicting: false);
      return ReconciliationResult(assessment: candidate, evidenceToUpsert: [ev], isNew: true);
    }

    final currentEvs = existingEvidence.where((e) => e.assessmentId == matched.id).toList();
    final attachedEv = incomingEvidence.copyWith(assessmentId: matched.id);
    final override = overrides[matched.id];

    // UC-04.8: Dismissed items NEVER resurrect; silently store evidence only.
    if (matched.effectiveLifecycleState == AssessmentLifecycleState.dismissed) {
      return ReconciliationResult(
        assessment: matched,
        evidenceToUpsert: [attachedEv.copyWith(isConflicting: false)],
      );
    }

    final diffFields = _disagreeingFields(matched, attachedEv);
    if (diffFields.isNotEmpty) {
      final allDiffsOverridden =
          override != null && diffFields.every((f) => override.hasOverride(f));
      if (allDiffsOverridden && !_isNewerThan(attachedEv.observedAtIso, override.updatedAtIso)) {
        return ReconciliationResult(
          assessment: matched,
          evidenceToUpsert: [attachedEv.copyWith(isConflicting: false)],
        );
      }

      final conflictingNew = attachedEv.copyWith(isConflicting: true);
      final updatedExisting = [
        for (final e in currentEvs)
          if (e.id != conflictingNew.id) e.copyWith(isConflicting: true),
      ];
      final primaryField = diffFields.firstWhere(
        (f) => !(override?.hasOverride(f) ?? false),
        orElse: () => diffFields.first,
      );
      final isOverriddenField = override?.hasOverride(primaryField) ?? false;
      final summary = isOverriddenField
          ? _overrideConflictSummary(matched, conflictingNew, primaryField)
          : _sourceConflictSummary(matched, conflictingNew, primaryField);
      final updated = matched.copyWith(
        lifecycleState: AssessmentLifecycleState.conflicted,
        confidence: ConfidenceTier.conflicted,
        updatedAtIso: nowUtc.toIso8601String(),
      );
      return ReconciliationResult(
        assessment: updated,
        evidenceToUpsert: [...updatedExisting, conflictingNew],
        conflictDetected: true,
        changeEvent: ChangeEvent(
          id: 'ch_conflict_${matched.id}_${nowUtc.microsecondsSinceEpoch}',
          kind: ChangeKind.sourceConflict,
          courseId: matched.courseId,
          title: matched.title,
          summary: summary,
          entityId: matched.id,
          detectedAtIso: nowUtc.toIso8601String(),
        ),
      );
    }

    // Agreement or enrichment of null fields (strictly honoring INV-04 overrides)
    final wasUndated = matched.dateIso == null;
    final nextDate = (override?.hasOverride('dateIso') ?? false)
        ? matched.dateIso
        : (matched.dateIso ?? attachedEv.extractedDateIso ?? candidate.dateIso);
    final nextStart = (override?.hasOverride('startTime') ?? false)
        ? matched.startTime
        : (matched.startTime ?? attachedEv.extractedTime ?? candidate.startTime);
    final nextEnd = (override?.hasOverride('endTime') ?? false)
        ? matched.endTime
        : (matched.endTime ?? candidate.endTime);
    final nextRoom = (override?.hasOverride('room') ?? false)
        ? matched.room
        : (matched.room ?? attachedEv.extractedRoom ?? candidate.room);
    final mergedTopics = {...matched.topics, ...candidate.topics}.toList();

    final mergedEvs = [
      for (final e in currentEvs)
        if (e.id != attachedEv.id) e,
      attachedEv.copyWith(isConflicting: false),
    ];
    final stillConflicting = ReconciliationResolution.evidenceDisagrees(mergedEvs);
    final datedSources = {
      for (final e in mergedEvs)
        if (e.extractedDateIso != null && e.extractedDateIso == nextDate) e.source,
    };

    var nextConf = matched.effectiveConfidence;
    var nextProvenance = matched.provenanceNote;
    var nextState = matched.effectiveLifecycleState;

    if (wasUndated && nextDate != null) {
      nextState = AssessmentLifecycleState.scheduled;
      nextProvenance = 'Date added from ${humanSourceLabel(attachedEv.source)}.';
      if (attachedEv.source == AssessmentSource.moodle || attachedEv.source == AssessmentSource.ics) {
        nextConf = ConfidenceTier.verified;
      }
    } else if (!stillConflicting) {
      if (nextState == AssessmentLifecycleState.conflicted) {
        nextState = nextDate == null
            ? AssessmentLifecycleState.undated
            : AssessmentLifecycleState.scheduled;
        nextConf = ConfidenceTier.defaultForSource(matched.source);
      }
      if (datedSources.length >= 2) {
        nextConf = ConfidenceTier.corroborated;
        final labels = datedSources.map(humanSourceLabel).toList()..sort();
        nextProvenance = labels.length == 2
            ? 'Confirmed by ${labels[0]} and ${labels[1]}.'
            : 'Confirmed by ${labels.length} sources (${labels.join(', ')}).';
      }
    }

    final evsOut = stillConflicting
        ? [attachedEv.copyWith(isConflicting: false)]
        : [for (final e in mergedEvs) e.copyWith(isConflicting: false)];

    return ReconciliationResult(
      assessment: matched.copyWith(
        dateIso: nextDate,
        startTime: nextStart,
        endTime: nextEnd,
        room: nextRoom,
        topics: mergedTopics,
        lifecycleState: nextState,
        confidence: nextConf,
        provenanceNote: nextProvenance,
        updatedAtIso: nowUtc.toIso8601String(),
      ),
      evidenceToUpsert: evsOut,
    );
  }

  ResolutionResult resolveConflict({
    required Assessment assessment,
    required List<AssessmentEvidence> evidence,
    required ConflictResolutionChoice choice,
    AssessmentOverride? existingOverride,
    required DateTime nowUtc,
  }) => ReconciliationResolution.resolveConflict(
    assessment: assessment,
    evidence: evidence,
    choice: choice,
    existingOverride: existingOverride,
    nowUtc: nowUtc,
  );

  SplitEvidenceResult splitEvidence({
    required Assessment assessment,
    required List<AssessmentEvidence> evidence,
    required String targetEvidenceId,
    required DateTime nowUtc,
  }) => ReconciliationResolution.splitEvidence(
    assessment: assessment,
    evidence: evidence,
    targetEvidenceId: targetEvidenceId,
    nowUtc: nowUtc,
  );

  List<OverrideFieldDiff> previewOverrideReset({
    required Assessment assessment,
    required AssessmentOverride override,
    required List<AssessmentEvidence> evidence,
  }) => ReconciliationResolution.previewOverrideReset(
    assessment: assessment,
    override: override,
    evidence: evidence,
  );

  static List<String> _disagreeingFields(Assessment existing, AssessmentEvidence incoming) {
    final diffs = <String>[];
    if (existing.dateIso != null && incoming.extractedDateIso != null && existing.dateIso != incoming.extractedDateIso) {
      diffs.add('dateIso');
    }
    if (existing.startTime != null && incoming.extractedTime != null && existing.startTime != incoming.extractedTime) {
      diffs.add('startTime');
    }
    if (existing.room != null && incoming.extractedRoom != null &&
        existing.room!.trim().toUpperCase() != incoming.extractedRoom!.trim().toUpperCase()) {
      diffs.add('room');
    }
    return diffs;
  }

  static bool _isNewerThan(String incomingIso, String existingIso) {
    final a = DateTime.tryParse(incomingIso);
    final b = DateTime.tryParse(existingIso);
    return a == null || b == null || a.toUtc().isAfter(b.toUtc());
  }

  static String _sourceConflictSummary(Assessment cur, AssessmentEvidence inc, String field) {
    final (label, aVal, bVal) = _fieldSummaryValues(cur, inc, field);
    if (cur.source == inc.source) {
      return 'A newer ${humanSourceLabel(inc.source)} says $label is $bVal (previously $aVal).';
    }
    return 'Sources disagree on $label: ${humanSourceLabel(cur.source)} says $aVal, ${humanSourceLabel(inc.source)} says $bVal.';
  }

  static String _overrideConflictSummary(Assessment cur, AssessmentEvidence inc, String field) {
    final (label, curVal, incVal) = _fieldSummaryValues(cur, inc, field);
    return 'Newer ${humanSourceLabel(inc.source)} update ($incVal) differs from your edited $label ($curVal).';
  }

  static (String, String, String) _fieldSummaryValues(Assessment cur, AssessmentEvidence inc, String field) =>
      switch (field) {
        'dateIso' => ('date', _fmtDate(cur.dateIso), _fmtDate(inc.extractedDateIso)),
        'startTime' => ('time', cur.startTime ?? kUnknownDisplay, inc.extractedTime ?? kUnknownDisplay),
        _ => ('room', cur.room ?? kUnknownDisplay, inc.extractedRoom ?? kUnknownDisplay),
      };

  static String _fmtDate(String? iso) {
    if (iso == null || iso.isEmpty) return kUnknownDisplay;
    final dt = DateTime.tryParse(iso);
    if (dt == null) return iso;
    const wds = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const mos = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${wds[dt.weekday - 1]} ${mos[dt.month - 1]} ${dt.day}';
  }
}
