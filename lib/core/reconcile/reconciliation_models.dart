import '../models/models.dart';

/// Human-friendly source label for provenance & conflict copy.
String humanSourceLabel(AssessmentSource source) => switch (source) {
  AssessmentSource.moodle => 'Moodle',
  AssessmentSource.gmail => 'Professor Email',
  AssessmentSource.ics => 'Calendar Feed',
  AssessmentSource.manual => 'Manual',
  AssessmentSource.syllabusAi => 'Syllabus',
};

/// Shared `kv` config key for persisted split-exclusion pairs (`UC-08.5`).
const String kSplitExclusionsConfigKey = 'split_exclusions_v1';

/// Legacy `kv` key read alongside [kSplitExclusionsConfigKey] for upgrades.
const String kLegacySplitExclusionsConfigKey = 'split_exclusions';

String? normalizeReconcileDate(String? raw) {
  final t = raw?.trim();
  return (t == null || t.isEmpty) ? null : t;
}

final _reconcileTimeRe = RegExp(r'^(\d{1,2}):(\d{2})$');
final _reconcileRoomPrefixRe = RegExp(r'^room\s+', caseSensitive: false);

String? normalizeReconcileTime(String? raw) {
  final t = raw?.trim();
  if (t == null || t.isEmpty) return null;
  final m = _reconcileTimeRe.firstMatch(t);
  if (m == null) return t;
  return '${m.group(1)!.padLeft(2, '0')}:${m.group(2)!}';
}

String? normalizeReconcileRoom(String? raw) {
  var t = raw?.trim();
  if (t == null || t.isEmpty) return null;
  t = t.replaceFirst(_reconcileRoomPrefixRe, '').trim();
  return t.isEmpty ? null : t.toUpperCase();
}

/// Picks the most recent evidence matching [preferredSource] (or newest overall).
AssessmentEvidence? primarySourceEvidence(
  AssessmentSource preferredSource,
  List<AssessmentEvidence> evidence,
) {
  if (evidence.isEmpty) return null;
  final matching = evidence.where((e) => e.source == preferredSource).toList();
  final pool = matching.isNotEmpty ? matching : List<AssessmentEvidence>.from(evidence);
  pool.sort((a, b) => b.observedAtIso.compareTo(a.observedAtIso));
  return pool.first;
}

/// Canonical split-exclusion key preventing two detached external items from
/// ever re-merging (`UC-08.5`).
String canonicalSplitPairKey(String keyA, String keyB) =>
    keyA.compareTo(keyB) <= 0 ? '$keyA||$keyB' : '$keyB||$keyA';

/// Sealed conflict resolution choice (`UC-08.4`).
sealed class ConflictResolutionChoice {
  const ConflictResolutionChoice();
}

final class UseEvidenceChoice extends ConflictResolutionChoice {
  const UseEvidenceChoice(this.evidenceId);
  final String evidenceId;
}

final class CustomValueChoice extends ConflictResolutionChoice {
  const CustomValueChoice({
    this.dateIso,
    this.startTime,
    this.endTime,
    this.room,
  });

  final String? dateIso;
  final String? startTime;
  final String? endTime;
  final String? room;
}

/// Output of resolving a conflicted assessment (`UC-08.4`).
class ResolutionResult {
  const ResolutionResult({
    required this.assessment,
    required this.override,
    required this.updatedEvidence,
  });

  final Assessment assessment;
  final AssessmentOverride override;
  final List<AssessmentEvidence> updatedEvidence;
}

/// Output of splitting falsely merged evidence into two standalone items (`UC-08.5`).
class SplitEvidenceResult {
  const SplitEvidenceResult({
    required this.remainingAssessment,
    required this.splitAssessment,
    required this.updatedEvidence,
    required this.newExclusionPairKeys,
  });

  final Assessment remainingAssessment;
  final Assessment splitAssessment;
  final List<AssessmentEvidence> updatedEvidence;
  final Set<String> newExclusionPairKeys;
}

/// Field-level diff preview before resetting user overrides back to source truth (`UC-04.5`).
class OverrideFieldDiff {
  const OverrideFieldDiff({
    required this.fieldKey,
    required this.fieldLabel,
    required this.currentValue,
    required this.sourceValue,
  });

  final String fieldKey;
  final String fieldLabel;
  final String currentValue;
  final String sourceValue;

  String get displayLine => '$fieldLabel: $currentValue → $sourceValue';
}

/// Lightweight undo snapshot returned by `markSubmitted` / `dismissAssessment`
/// (`UC-04.6`, `UC-04.8`) to power 5-second Undo snackbars.
class AssessmentUndoSnapshot {
  const AssessmentUndoSnapshot({
    required this.previousAssessment,
    this.previousOverride,
  });

  final Assessment previousAssessment;
  final AssessmentOverride? previousOverride;
}

/// Output of reconciling an incoming candidate assessment + evidence against
/// existing active-semester state (`UC-08.3`).
class ReconciliationResult {
  const ReconciliationResult({
    required this.assessment,
    required this.evidenceToUpsert,
    this.isNew = false,
    this.conflictDetected = false,
    this.changeEvent,
  });

  final Assessment assessment;
  final List<AssessmentEvidence> evidenceToUpsert;
  final bool isNew;
  final bool conflictDetected;
  final ChangeEvent? changeEvent;
}
