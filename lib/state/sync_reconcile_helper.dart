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
  /// and applying `cancelledExternalIds` cleanly.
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

    final workingAssessments = List<Assessment>.from(existingAssessments);
    final workingEvidence = List<AssessmentEvidence>.from(existingEvidence);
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
        existingAssessments: workingAssessments,
        existingEvidence: workingEvidence,
        overrides: overrides,
        splitExclusions: splitExclusions,
        nowUtc: nowUtc,
      );

      final savedAssessment = result.assessment.copyWith(
        semesterId: semesterId,
      );
      assessmentsToSave[savedAssessment.id] = savedAssessment;
      _replaceOrAddAssessment(workingAssessments, savedAssessment);

      for (final ev in result.evidenceToUpsert) {
        evidenceToSave[ev.id] = ev;
        _replaceOrAddEvidence(workingEvidence, ev);
      }
      if (result.changeEvent != null) {
        conflictChanges.add(result.changeEvent!);
      }
    }

    // Apply external cancellations (e.g. ICS `STATUS:CANCELLED`) unless user overrode date
    if (cancelledExternalIds.isNotEmpty) {
      final cancelSet = cancelledExternalIds.toSet();
      for (final a in workingAssessments) {
        if (!cancelSet.contains(a.id)) continue;
        final override = overrides[a.id];
        if (override != null && override.hasOverride('dateIso')) continue;
        if (a.effectiveLifecycleState == AssessmentLifecycleState.dismissed) {
          continue;
        }
        assessmentsToSave[a.id] = a.copyWith(
          lifecycleState: AssessmentLifecycleState.dismissed,
          provenanceNote: 'Cancelled in calendar feed (.ics).',
          updatedAtIso: nowIso,
        );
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
    for (final key in const [kSplitExclusionsConfigKey, kLegacySplitExclusionsConfigKey]) {
      final raw = await db.getConfig(key);
      if (raw == null || raw.isEmpty) continue;
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) out.addAll(decoded.map((e) => e.toString()));
      } catch (_) {}
    }
    return out;
  }

  static void _replaceOrAddAssessment(List<Assessment> list, Assessment item) {
    final idx = list.indexWhere((a) => a.id == item.id);
    if (idx >= 0) {
      list[idx] = item;
    } else {
      list.add(item);
    }
  }

  static void _replaceOrAddEvidence(
    List<AssessmentEvidence> list,
    AssessmentEvidence item,
  ) {
    final idx = list.indexWhere((e) => e.id == item.id);
    if (idx >= 0) {
      list[idx] = item;
    } else {
      list.add(item);
    }
  }
}
