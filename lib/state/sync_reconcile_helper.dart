import 'dart:convert';

import '../core/db/app_store.dart';
import '../core/models/models.dart';
import '../core/reconcile/reconciliation_engine.dart';

/// Bridges incoming connector assessments into [ReconciliationEngine] and
/// implements safe source-only cleanup on disconnect (`UC-05.2`, `UC-06.2`, `UC-08.3`).
class SyncReconcileHelper {
  const SyncReconcileHelper({ReconciliationEngine? engine})
    : _engine = engine ?? const ReconciliationEngine();

  final ReconciliationEngine _engine;

  /// Reconciles incoming assessments against existing semester assessments,
  /// preserving `AssessmentOverride` (`INV-04`), never resurrecting `dismissed`,
  /// skipping semantically unchanged DB writes, and applying `cancelledExternalIds`.
  Future<({int upsertedCount, List<ChangeEvent> conflictChanges})>
  reconcileAndPersist({
    required AppStore db,
    required String semesterId,
    required List<Assessment> incoming,
    required DateTime nowUtc,
    List<String> cancelledExternalIds = const [],
  }) async {
    final existingAssessments = await db.loadAssessments(
      semesterId: semesterId,
    );
    final existingEvidence = await db.loadEvidence();
    final overrides = await db.loadOverrides();
    final splitExclusions = await _loadSplitExclusions(db);

    final baselineAssessments = {
      for (final a in existingAssessments) a.id: a,
    };
    final baselineEvidence = {for (final e in existingEvidence) e.id: e};
    final index = ReconciliationIndex(
      assessments: existingAssessments,
      evidence: existingEvidence,
    );
    final assessmentsToSave = <String, Assessment>{};
    final evidenceToSave = <String, AssessmentEvidence>{};
    final conflictChanges = <ChangeEvent>[];
    final nowIso = nowUtc.toUtc().toIso8601String();

    for (final raw in incoming) {
      final candidate = raw.copyWith(semesterId: semesterId);
      final incomingEv = AssessmentEvidence(
        id: 'ev:${candidate.source.name}:${candidate.id}',
        assessmentId: candidate.id,
        source: candidate.source,
        externalId: candidate.id,
        extractedDateIso: candidate.dateIso,
        extractedTime: candidate.startTime,
        extractedRoom: candidate.room,
        sourceUrl: candidate.sourceUrl,
        snippet: candidate.sourceSnippet,
        observedAtIso: nowIso,
      );

      final result = _engine.reconcile(
        candidate: candidate,
        incomingEvidence: incomingEv,
        existingAssessments: existingAssessments,
        existingEvidence: existingEvidence,
        overrides: overrides,
        splitExclusions: splitExclusions,
        nowUtc: nowUtc,
        index: index,
      );

      final savedAssessment = result.assessment.copyWith(
        semesterId: semesterId,
      );
      final baseAssessment = baselineAssessments[savedAssessment.id];
      if (baseAssessment == null ||
          !_assessmentsSemanticallyEqual(baseAssessment, savedAssessment)) {
        assessmentsToSave[savedAssessment.id] = savedAssessment;
        index.upsertAssessment(savedAssessment);
      } else if (assessmentsToSave.remove(savedAssessment.id) != null) {
        index.upsertAssessment(baseAssessment);
      }

      for (final ev in result.evidenceToUpsert) {
        final baseEv = baselineEvidence[ev.id];
        if (baseEv == null || !_evidenceSemanticallyEqual(baseEv, ev)) {
          evidenceToSave[ev.id] = ev;
          index.upsertEvidence(ev);
        } else if (evidenceToSave.remove(ev.id) != null) {
          index.upsertEvidence(baseEv);
        }
      }
      if (result.changeEvent != null) {
        conflictChanges.add(result.changeEvent!);
      }
    }

    // Apply external cancellations (e.g. ICS `STATUS:CANCELLED`) unless user overrode date
    if (cancelledExternalIds.isNotEmpty) {
      for (final cancelId in cancelledExternalIds.toSet()) {
        final a = index.assessmentById(cancelId);
        if (a == null) continue;
        final override = overrides[a.id];
        if (override != null && override.hasOverride('dateIso')) continue;
        if (a.effectiveLifecycleState == AssessmentLifecycleState.dismissed) {
          continue;
        }
        final cancelled = a.copyWith(
          lifecycleState: AssessmentLifecycleState.dismissed,
          provenanceNote: 'Cancelled in calendar feed (.ics).',
          updatedAtIso: nowIso,
        );
        assessmentsToSave[a.id] = cancelled;
        index.upsertAssessment(cancelled);
      }
    }

    if (assessmentsToSave.isNotEmpty) {
      await db.upsertAssessments(assessmentsToSave.values.toList());
    }
    if (evidenceToSave.isNotEmpty) {
      await db.upsertEvidence(evidenceToSave.values.toList());
    }
    return (
      upsertedCount: assessmentsToSave.length,
      conflictChanges: conflictChanges,
    );
  }

  /// Removes only single-source assessments owned by [source] that have NO
  /// user [AssessmentOverride] and NO corroborating evidence from another source.
  /// Never removes manual items or `ScheduleSlot`s (`UC-05.2`, `UC-06.2`).
  Future<int> removeSourceOnlyAssessments({
    required AppStore db,
    required AssessmentSource source,
  }) async {
    final archivedSemIds = {
      for (final s in await db.loadSemesters())
        if (s.isArchived) s.id,
    };
    final assessments = await db.loadAssessments();
    final overrides = await db.loadOverrides();
    final allEvidence = await db.loadEvidence();

    final evidenceByAssessment = <String, List<AssessmentEvidence>>{};
    for (final ev in allEvidence) {
      (evidenceByAssessment[ev.assessmentId] ??= []).add(ev);
    }

    var removed = 0;
    for (final a in assessments) {
      if (a.source != source) continue;
      if (archivedSemIds.contains(a.semesterId)) continue;
      if (overrides.containsKey(a.id)) continue;
      final evs = evidenceByAssessment[a.id] ?? const [];
      final hasOtherSource = evs.any((e) => e.source != source);
      if (hasOtherSource) continue;
      await db.deleteAssessment(a.id);
      removed++;
    }
    return removed;
  }

  static Course preserveCourseOverrides(Course incoming, Course? existing) {
    if (existing == null) return incoming;
    return incoming.copyWith(
      name: existing.nameOverridden ? existing.name : incoming.name,
      nameOverridden: existing.nameOverridden,
      studentSection: existing.studentSection ?? incoming.studentSection,
      attendanceTargetPercent: existing.attendanceTargetPercent,
      syllabusWeights: existing.syllabusWeights,
      colorHex: existing.colorHex != kDefaultCourseColorHex
          ? existing.colorHex
          : incoming.colorHex,
    );
  }

  static List<String> safeStringList(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      final d = jsonDecode(raw);
      if (d is List) return d.map((e) => e.toString()).toList();
    } catch (_) {}
    return const [];
  }

  static Future<Set<String>> _loadSplitExclusions(AppStore db) async {
    final out = <String>{};
    for (final key in const [
      kSplitExclusionsConfigKey,
      kLegacySplitExclusionsConfigKey,
    ]) {
      final raw = await db.getConfig(key);
      if (raw == null || raw.isEmpty) continue;
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) out.addAll(decoded.map((e) => e.toString()));
      } catch (_) {}
    }
    return out;
  }

  static bool _assessmentsSemanticallyEqual(Assessment a, Assessment b) =>
      a.id == b.id &&
      a.semesterId == b.semesterId &&
      a.canonicalKey == b.canonicalKey &&
      a.effectiveLifecycleState == b.effectiveLifecycleState &&
      a.effectiveConfidence == b.effectiveConfidence &&
      a.isPinned == b.isPinned &&
      a.preArchiveState == b.preArchiveState &&
      a.courseId == b.courseId &&
      a.courseName == b.courseName &&
      a.title == b.title &&
      a.type == b.type &&
      a.source == b.source &&
      a.dateIso == b.dateIso &&
      a.cutoffIso == b.cutoffIso &&
      a.startTime == b.startTime &&
      a.endTime == b.endTime &&
      a.room == b.room &&
      a.group == b.group &&
      a.instructor == b.instructor &&
      a.provenanceNote == b.provenanceNote &&
      a.sourceUrl == b.sourceUrl &&
      a.sourceSnippet == b.sourceSnippet &&
      a.moodleAssignId == b.moodleAssignId &&
      a.moodleCmid == b.moodleCmid &&
      a.submissionStatus == b.submissionStatus &&
      a.gradingStatus == b.gradingStatus &&
      a.rawScore == b.rawScore &&
      a.maxScore == b.maxScore &&
      a.weightPercent == b.weightPercent &&
      a.feedback == b.feedback &&
      a.estimatedHours == b.estimatedHours &&
      _stringListEquals(a.topics, b.topics) &&
      _stringListEquals(a.warnings, b.warnings);

  static bool _evidenceSemanticallyEqual(
    AssessmentEvidence a,
    AssessmentEvidence b,
  ) =>
      a.id == b.id &&
      a.assessmentId == b.assessmentId &&
      a.source == b.source &&
      a.externalId == b.externalId &&
      a.extractedDateIso == b.extractedDateIso &&
      a.extractedTime == b.extractedTime &&
      a.extractedRoom == b.extractedRoom &&
      a.sourceUrl == b.sourceUrl &&
      a.snippet == b.snippet &&
      a.isConflicting == b.isConflicting;

  static bool _stringListEquals(List<String> a, List<String> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
