import '../models/models.dart';
import 'reconciliation_matcher.dart';
import 'reconciliation_models.dart';

/// Pure user-driven conflict resolution (`UC-08.4`), evidence splitting (`UC-08.5`),
/// and override-reset preview (`UC-04.5`) helpers for `ReconciliationEngine`.
class ReconciliationResolution {
  /// Returns true if any two evidence rows in [list] disagree on date, time, or room.
  static bool evidenceDisagrees(List<AssessmentEvidence> list) {
    if (list.length < 2) return false;
    String? firstDate;
    String? firstTime;
    String? firstRoom;
    for (final e in list) {
      final d = normalizeReconcileDate(e.extractedDateIso);
      if (d != null) {
        if (firstDate == null) {
          firstDate = d;
        } else if (firstDate != d) {
          return true;
        }
      }
      final t = normalizeReconcileTime(e.extractedTime);
      if (t != null) {
        if (firstTime == null) {
          firstTime = t;
        } else if (firstTime != t) {
          return true;
        }
      }
      final r = normalizeReconcileRoom(e.extractedRoom);
      if (r != null) {
        if (firstRoom == null) {
          firstRoom = r;
        } else if (firstRoom != r) {
          return true;
        }
      }
    }
    return false;
  }

  static ResolutionResult resolveConflict({
    required Assessment assessment,
    required List<AssessmentEvidence> evidence,
    required ConflictResolutionChoice choice,
    AssessmentOverride? existingOverride,
    required DateTime nowUtc,
  }) {
    final nowIso = nowUtc.toIso8601String();
    final fields = Map<String, dynamic>.from(existingOverride?.overriddenFields ?? const {});
    String? nextDate = assessment.dateIso;
    String? nextStart = assessment.startTime;
    String? nextEnd = assessment.endTime;
    String? nextRoom = assessment.room;
    String provenance;

    switch (choice) {
      case UseEvidenceChoice(:final evidenceId):
        final win = evidence.firstWhere((e) => e.id == evidenceId);
        // Only record fields the winning evidence actually provided (avoid locking untouched nulls)
        if (win.extractedDateIso != null) {
          nextDate = win.extractedDateIso;
          fields['dateIso'] = nextDate;
        }
        if (win.extractedTime != null) {
          nextStart = win.extractedTime;
          fields['startTime'] = nextStart;
        }
        if (win.extractedRoom != null) {
          nextRoom = win.extractedRoom;
          fields['room'] = nextRoom;
        }
        provenance = 'Resolved by you using ${humanSourceLabel(win.source)}.';
      case CustomValueChoice(:final dateIso, :final startTime, :final endTime, :final room):
        if (dateIso != null) {
          nextDate = dateIso;
          fields['dateIso'] = dateIso;
        }
        if (startTime != null) {
          nextStart = startTime;
          fields['startTime'] = startTime;
        }
        if (endTime != null) {
          nextEnd = endTime;
          fields['endTime'] = endTime;
        }
        if (room != null) {
          nextRoom = room;
          fields['room'] = room;
        }
        provenance = 'Resolved by you with a custom value.';
    }

    final resolved = assessment.copyWith(
      dateIso: nextDate,
      startTime: nextStart,
      endTime: nextEnd,
      room: nextRoom,
      lifecycleState: nextDate == null
          ? AssessmentLifecycleState.undated
          : AssessmentLifecycleState.scheduled,
      confidence: ConfidenceTier.manual,
      provenanceNote: provenance,
      updatedAtIso: nowIso,
    );
    final override = AssessmentOverride(
      assessmentId: assessment.id,
      overriddenFields: fields,
      userNotes: existingOverride?.userNotes,
      updatedAtIso: nowIso,
    );
    final clearedEvs = [for (final e in evidence) e.copyWith(isConflicting: false)];
    return ResolutionResult(
      assessment: resolved,
      override: override,
      updatedEvidence: clearedEvs,
    );
  }

  static SplitEvidenceResult splitEvidence({
    required Assessment assessment,
    required List<AssessmentEvidence> evidence,
    required String targetEvidenceId,
    required DateTime nowUtc,
  }) {
    if (evidence.length < 2) {
      throw StateError('At least two evidence sources are required to split.');
    }
    final target = evidence.firstWhere((e) => e.id == targetEvidenceId);
    final others = evidence.where((e) => e.id != targetEvidenceId).toList();
    final nowIso = nowUtc.toIso8601String();
    final splitId = '${assessment.id}_split_${nowUtc.microsecondsSinceEpoch}';

    final splitAssessment = Assessment(
      id: splitId,
      semesterId: assessment.semesterId,
      courseId: assessment.courseId,
      courseName: assessment.courseName,
      title: assessment.title,
      type: assessment.type,
      source: target.source,
      confidence: ConfidenceTier.defaultForSource(target.source),
      lifecycleState: target.extractedDateIso == null
          ? AssessmentLifecycleState.undated
          : AssessmentLifecycleState.scheduled,
      dateIso: target.extractedDateIso,
      startTime: target.extractedTime,
      room: target.extractedRoom,
      sourceUrl: target.sourceUrl,
      sourceSnippet: target.snippet,
      provenanceNote: 'Split into a separate item from ${humanSourceLabel(target.source)}.',
      updatedAtIso: nowIso,
    );

    final primaryEv = others.first;
    final remConflict = evidenceDisagrees(others);
    final distinctRemSources = {
      for (final o in others)
        if (o.extractedDateIso != null) o.source,
    };
    final remDate = primaryEv.extractedDateIso ?? assessment.dateIso;
    final remaining = assessment.copyWith(
      dateIso: remDate,
      startTime: primaryEv.extractedTime,
      clearStartTime: primaryEv.extractedTime == null,
      room: primaryEv.extractedRoom,
      clearRoom: primaryEv.extractedRoom == null,
      lifecycleState: remConflict
          ? AssessmentLifecycleState.conflicted
          : (remDate == null
                ? AssessmentLifecycleState.undated
                : AssessmentLifecycleState.scheduled),
      confidence: remConflict
          ? ConfidenceTier.conflicted
          : (distinctRemSources.length >= 2
                ? ConfidenceTier.corroborated
                : ConfidenceTier.defaultForSource(primaryEv.source)),
      updatedAtIso: nowIso,
    );

    final targetKey = ReconciliationMatcher.evidenceIdentityKey(target);
    final pairs = {
      for (final o in others)
        canonicalSplitPairKey(targetKey, ReconciliationMatcher.evidenceIdentityKey(o)),
    };

    return SplitEvidenceResult(
      remainingAssessment: remaining,
      splitAssessment: splitAssessment,
      updatedEvidence: [
        for (final o in others) o.copyWith(isConflicting: remConflict),
        target.copyWith(assessmentId: splitId, isConflicting: false),
      ],
      newExclusionPairKeys: pairs,
    );
  }

  /// Builds field-level reset preview strictly aligned with evidence-backed
  /// fields reverted by `RadarActions.resetOverrides` (`UC-04.5`).
  static List<OverrideFieldDiff> previewOverrideReset({
    required Assessment assessment,
    required AssessmentOverride override,
    required List<AssessmentEvidence> evidence,
  }) {
    final src = primarySourceEvidence(assessment.source, evidence);
    final diffs = <OverrideFieldDiff>[];
    void check(String key, String label, String? curVal, String? srcVal) {
      if (!override.hasOverride(key)) return;
      diffs.add(OverrideFieldDiff(
        fieldKey: key,
        fieldLabel: label,
        currentValue: curVal ?? kUnknownDisplay,
        sourceValue: srcVal ?? kUnknownDisplay,
      ));
    }
    check('dateIso', 'Date', assessment.dateIso, src?.extractedDateIso);
    check('startTime', 'Start time', assessment.startTime, src?.extractedTime);
    check('room', 'Room', assessment.room, src?.extractedRoom);
    return diffs;
  }
}
