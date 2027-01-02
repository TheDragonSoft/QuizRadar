import '../models/models.dart';
import 'reconciliation_index.dart';
import 'reconciliation_matcher.dart';
import 'reconciliation_models.dart';
import 'reconciliation_resolution.dart';

export 'reconciliation_index.dart';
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
    ReconciliationIndex? index,
  }) {
    final matched = _matcher.findMatch(
      incoming: candidate,
      incomingEvidence: incomingEvidence,
      existingAssessments: existingAssessments,
      existingEvidence: existingEvidence,
      splitExclusions: splitExclusions,
      index: index,
    );

    if (matched == null) {
      final ev = incomingEvidence.copyWith(assessmentId: candidate.id, isConflicting: false);
      return ReconciliationResult(assessment: candidate, evidenceToUpsert: [ev], isNew: true);
    }

    final currentEvs = index != null
        ? index.evidenceFor(matched.id)
        : existingEvidence.where((e) => e.assessmentId == matched.id).toList();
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
    final hasOtherDisagreeingSource = currentEvs.any(
      (e) => e.id != attachedEv.id && e.source != attachedEv.source &&
          ReconciliationResolution.evidenceDisagrees([e, attachedEv]),
    );
    final anyDiffOverridden = override != null && diffFields.any((f) => override.hasOverride(f));
    final isSameSourceUpdate = attachedEv.source == matched.source && !anyDiffOverridden && !hasOtherDisagreeingSource;

    if (diffFields.isNotEmpty && !isSameSourceUpdate) {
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

    // Agreement, enrichment, or authoritative same-source update (strictly honoring INV-04)
    final wasUndated = matched.dateIso == null;
    final incDate = normalizeReconcileDate(attachedEv.extractedDateIso ?? candidate.dateIso);
    final incStart = normalizeReconcileTime(attachedEv.extractedTime ?? candidate.startTime);
    final incEnd = normalizeReconcileTime(candidate.endTime);
    final incRoom = (attachedEv.extractedRoom ?? candidate.room)?.trim();
    final cleanIncRoom = (incRoom == null || incRoom.isEmpty) ? null : incRoom;

    final nextDate = (override?.hasOverride('dateIso') ?? false)
        ? matched.dateIso
        : (isSameSourceUpdate ? (incDate ?? matched.dateIso) : (matched.dateIso ?? incDate));
    final nextStart = (override?.hasOverride('startTime') ?? false)
        ? matched.startTime
        : (isSameSourceUpdate ? (incStart ?? matched.startTime) : (matched.startTime ?? incStart));
    final nextEnd = (override?.hasOverride('endTime') ?? false)
        ? matched.endTime
        : (isSameSourceUpdate ? (incEnd ?? matched.endTime) : (matched.endTime ?? incEnd));
    final nextRoom = (override?.hasOverride('room') ?? false)
        ? matched.room
        : (isSameSourceUpdate ? (cleanIncRoom ?? matched.room) : (matched.room ?? cleanIncRoom));
    final mergedTopics = {...matched.topics, ...candidate.topics}.toList();

    final nextSub = candidate.submissionStatus != SubmissionStatus.unknown
        ? candidate.submissionStatus
        : matched.submissionStatus;
    final nextGrading = candidate.gradingStatus ?? matched.gradingStatus;
    final clearCutoff = isSameSourceUpdate && candidate.cutoffIso == null;
    final nextCutoff = isSameSourceUpdate ? candidate.cutoffIso : (candidate.cutoffIso ?? matched.cutoffIso);
    final nextRawScore = isSameSourceUpdate ? (candidate.rawScore ?? matched.rawScore) : (matched.rawScore ?? candidate.rawScore);
    final nextMaxScore = isSameSourceUpdate ? (candidate.maxScore ?? matched.maxScore) : (matched.maxScore ?? candidate.maxScore);
    final nextFeedback = isSameSourceUpdate ? (candidate.feedback ?? matched.feedback) : (matched.feedback ?? candidate.feedback);
    final nextAssignId = matched.moodleAssignId ?? candidate.moodleAssignId;
    final nextCmid = matched.moodleCmid ?? candidate.moodleCmid;
    final nextUrl = (attachedEv.source == matched.source ? candidate.sourceUrl : null) ??
        matched.sourceUrl ?? candidate.sourceUrl;
    final nextSnippet = (attachedEv.source == matched.source ? candidate.sourceSnippet : null) ??
        matched.sourceSnippet ?? candidate.sourceSnippet;
    final nextCourseName = (attachedEv.source == matched.source && candidate.courseName != null)
        ? candidate.courseName : (matched.courseName ?? candidate.courseName);

    final mergedEvs = [for (final e in currentEvs) if (e.id != attachedEv.id) e, attachedEv.copyWith(isConflicting: false)];
    final stillConflicting = ReconciliationResolution.evidenceDisagrees(mergedEvs);
    final normNextDate = normalizeReconcileDate(nextDate);
    final datedSources = {
      for (final e in mergedEvs)
        if (normalizeReconcileDate(e.extractedDateIso) != null &&
            normalizeReconcileDate(e.extractedDateIso) == normNextDate)
          e.source,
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
        nextState = nextDate == null ? AssessmentLifecycleState.undated : AssessmentLifecycleState.scheduled;
        nextConf = ConfidenceTier.defaultForSource(matched.source);
      }
      if (datedSources.length >= 2) {
        nextConf = ConfidenceTier.corroborated;
        final labels = datedSources.map(humanSourceLabel).toList()..sort();
        nextProvenance = labels.length == 2
            ? 'Confirmed by ${labels[0]} and ${labels[1]}.'
            : 'Confirmed by ${labels.length} sources (${labels.join(', ')}).';
      } else if (isSameSourceUpdate && (candidate.provenanceNote?.trim().isNotEmpty ?? false)) {
        nextProvenance = candidate.provenanceNote;
      }
    }
    if (!stillConflicting && nextState != AssessmentLifecycleState.archived) {
      if (nextSub == SubmissionStatus.graded) {
        nextState = AssessmentLifecycleState.graded;
      } else if (nextSub == SubmissionStatus.submitted && nextState != AssessmentLifecycleState.graded) {
        nextState = AssessmentLifecycleState.submitted;
      }
    }

    final evsOut = stillConflicting
        ? [attachedEv.copyWith(isConflicting: false)]
        : [for (final e in mergedEvs) e.copyWith(isConflicting: false)];

    return ReconciliationResult(
      assessment: matched.copyWith(
        courseName: nextCourseName, dateIso: nextDate,
        cutoffIso: nextCutoff, clearCutoffIso: clearCutoff,
        startTime: nextStart, endTime: nextEnd, room: nextRoom,
        topics: mergedTopics, sourceUrl: nextUrl, sourceSnippet: nextSnippet,
        moodleAssignId: nextAssignId, moodleCmid: nextCmid,
        submissionStatus: nextSub, gradingStatus: nextGrading,
        rawScore: nextRawScore, maxScore: nextMaxScore, feedback: nextFeedback,
        lifecycleState: nextState, confidence: nextConf,
        provenanceNote: nextProvenance, updatedAtIso: nowUtc.toIso8601String(),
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
    final exDate = normalizeReconcileDate(existing.dateIso);
    final inDate = normalizeReconcileDate(incoming.extractedDateIso);
    if (exDate != null && inDate != null && exDate != inDate) diffs.add('dateIso');
    final exTime = normalizeReconcileTime(existing.startTime);
    final inTime = normalizeReconcileTime(incoming.extractedTime);
    if (exTime != null && inTime != null && exTime != inTime) diffs.add('startTime');
    final exRoom = normalizeReconcileRoom(existing.room);
    final inRoom = normalizeReconcileRoom(incoming.extractedRoom);
    if (exRoom != null && inRoom != null && exRoom != inRoom) diffs.add('room');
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
