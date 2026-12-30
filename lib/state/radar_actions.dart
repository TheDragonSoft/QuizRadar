import 'dart:convert';

import '../core/db/app_store.dart';
import '../core/models/models.dart';
import '../core/plan/planner.dart';
import '../core/reconcile/reconciliation_engine.dart';
import '../core/reconcile/reconciliation_resolution.dart';

/// Pure validation & persistence helpers for `RadarNotifier` (`UC-04.3`–`04.9`,
/// `UC-08.4`–`08.5`) kept in a separate module so `radar_notifier.dart` stays `<= 300 LOC`.
class RadarActions {
  const RadarActions(this._db);

  final AppStore _db;
  static const _engine = ReconciliationEngine();

  /// Validates manual/edited assessment inputs (`UC-04.3`, `UC-04.4`).
  static void validateManualAssessment({
    required String title,
    String? dateIso,
    String? startTime,
    String? endTime,
    double? weightPercent,
  }) {
    final errors = <String, String>{};
    final t = title.trim();
    if (t.length < 2) {
      errors['title'] = 'Enter an assessment title (at least 2 characters).';
    } else if (t.length > 120) {
      errors['title'] = 'Keep the title to 120 characters or fewer.';
    }
    final cleanDate = dateIso?.trim() ?? '';
    final cleanStart = startTime?.trim() ?? '';
    final cleanEnd = endTime?.trim() ?? '';
    if (cleanStart.isNotEmpty && cleanDate.isEmpty) {
      errors['dateIso'] = 'Pick a date before setting a start time.';
    }
    if (cleanStart.isNotEmpty && cleanEnd.isNotEmpty && cleanEnd.compareTo(cleanStart) <= 0) {
      errors['endTime'] = 'End time must be after the start time.';
    }
    if (weightPercent != null && (weightPercent < 0 || weightPercent > 100)) {
      errors['weightPercent'] = 'Weight must be between 0% and 100%.';
    }
    if (errors.isNotEmpty) throw FieldValidationException(errors);
  }

  Future<Assessment> addManualAssessment({
    required String semesterId,
    required String title,
    required AssessmentType type,
    String? courseId,
    String? courseName,
    String? dateIso,
    String? startTime,
    String? endTime,
    String? room,
    String? group,
    String? instructor,
    double? weightPercent,
    List<String> topics = const [],
    String? notes,
  }) async {
    validateManualAssessment(
      title: title, dateIso: dateIso, startTime: startTime,
      endTime: endTime, weightPercent: weightPercent,
    );
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final id = 'manual_${DateTime.now().microsecondsSinceEpoch}';
    final cleanDate = _opt(dateIso);
    final cleanTopics = topics.map((e) => e.trim()).where((e) => e.isNotEmpty).toList();

    final a = Assessment(
      id: id, semesterId: semesterId, courseId: _opt(courseId), courseName: _opt(courseName),
      title: title.trim(), type: type, source: AssessmentSource.manual, confidence: ConfidenceTier.manual,
      lifecycleState: cleanDate == null ? AssessmentLifecycleState.undated : AssessmentLifecycleState.scheduled,
      dateIso: cleanDate, startTime: _opt(startTime), endTime: _opt(endTime),
      room: _opt(room), group: _opt(group), instructor: _opt(instructor),
      weightPercent: weightPercent, topics: cleanTopics,
      provenanceNote: 'Added manually by you.', updatedAtIso: nowIso,
    );
    await _db.upsertAssessments([a]);
    await _db.upsertEvidence([
      AssessmentEvidence(
        id: 'ev_$id', assessmentId: id, source: AssessmentSource.manual,
        extractedDateIso: a.dateIso, extractedTime: a.startTime,
        extractedRoom: a.room, observedAtIso: nowIso,
      ),
    ]);
    if (_opt(notes) != null) {
      await _db.saveOverride(AssessmentOverride(assessmentId: id, userNotes: notes!.trim(), updatedAtIso: nowIso));
    }
    for (var i = 0; i < cleanTopics.length; i++) {
      final key = topicKeyFor(id, cleanTopics[i]);
      await _db.upsertChecklistItem(ChecklistItem(id: 'ck_$key', assessmentId: id, topicKey: key, text: cleanTopics[i], sortOrder: i));
    }
    return a;
  }

  /// Applies validated field-level edit (`UC-04.4`) & clears `conflicted` state.
  Future<({Assessment assessment, AssessmentOverride? override})> editAssessment({
    required Assessment current,
    AssessmentOverride? existingOverride,
    String? title,
    AssessmentType? type,
    String? dateIso,
    bool clearDateIso = false,
    String? startTime,
    bool clearStartTime = false,
    String? endTime,
    bool clearEndTime = false,
    String? room,
    bool clearRoom = false,
    double? weightPercent,
  }) async {
    final effTitle = (title ?? current.title).trim();
    final effDate = clearDateIso ? null : (_opt(dateIso) ?? current.dateIso);
    final effStart = clearStartTime ? null : (_opt(startTime) ?? current.startTime);
    final effEnd = clearEndTime ? null : (_opt(endTime) ?? current.endTime);
    final effRoom = clearRoom ? null : (_opt(room) ?? current.room);
    final effWeight = weightPercent ?? current.weightPercent;

    validateManualAssessment(
      title: effTitle, dateIso: effDate, startTime: effStart,
      endTime: effEnd, weightPercent: effWeight,
    );

    final nowIso = DateTime.now().toUtc().toIso8601String();
    final curState = current.effectiveLifecycleState;
    final nextState = effDate == null
        ? AssessmentLifecycleState.undated
        : ((curState == AssessmentLifecycleState.undated || curState == AssessmentLifecycleState.conflicted)
              ? AssessmentLifecycleState.scheduled
              : curState);

    final updated = current.copyWith(
      title: effTitle, type: type ?? current.type,
      dateIso: effDate, clearDateIso: effDate == null,
      startTime: effStart, clearStartTime: effStart == null,
      endTime: effEnd, clearEndTime: effEnd == null,
      room: effRoom, clearRoom: effRoom == null,
      weightPercent: effWeight, lifecycleState: nextState,
      confidence: curState == AssessmentLifecycleState.conflicted ? ConfidenceTier.manual : current.confidence,
      updatedAtIso: nowIso,
    );
    await _db.upsertAssessments([updated]);

    AssessmentOverride? savedOverride;
    if (current.source != AssessmentSource.manual) {
      final fields = Map<String, dynamic>.from(existingOverride?.overriddenFields ?? const {});
      if (updated.dateIso != current.dateIso) fields['dateIso'] = updated.dateIso;
      if (updated.startTime != current.startTime) fields['startTime'] = updated.startTime;
      if (updated.room != current.room) fields['room'] = updated.room;
      savedOverride = AssessmentOverride(
        assessmentId: current.id,
        overriddenFields: fields,
        userNotes: existingOverride?.userNotes,
        updatedAtIso: nowIso,
      );
      await _db.saveOverride(savedOverride);
    }
    return (assessment: updated, override: savedOverride);
  }

  /// Resets evidence-backed field overrides back to source truth (`UC-04.5`),
  /// properly clearing `null` fields and recomputing lifecycle & confidence.
  Future<({Assessment assessment, AssessmentOverride? override})> resetOverrides({
    required Assessment current,
    required AssessmentOverride override,
    required List<AssessmentEvidence> evidence,
    bool clearNotes = false,
  }) async {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final src = primarySourceEvidence(current.source, evidence);
    final nextDate = override.hasOverride('dateIso') ? src?.extractedDateIso : current.dateIso;
    final nextStart = override.hasOverride('startTime') ? src?.extractedTime : current.startTime;
    final nextRoom = override.hasOverride('room') ? src?.extractedRoom : current.room;

    final hasConflict = ReconciliationResolution.evidenceDisagrees(evidence);
    final distinctSources = {
      for (final e in evidence)
        if (e.extractedDateIso != null && e.extractedDateIso == nextDate) e.source,
    };
    final nextState = hasConflict
        ? AssessmentLifecycleState.conflicted
        : (nextDate == null ? AssessmentLifecycleState.undated : AssessmentLifecycleState.scheduled);
    final nextConf = hasConflict
        ? ConfidenceTier.conflicted
        : (distinctSources.length >= 2
              ? ConfidenceTier.corroborated
              : ConfidenceTier.defaultForSource(current.source));

    final restored = current.copyWith(
      dateIso: nextDate,
      clearDateIso: nextDate == null,
      startTime: nextStart,
      clearStartTime: nextStart == null,
      room: nextRoom,
      clearRoom: nextRoom == null,
      lifecycleState: nextState,
      confidence: nextConf,
      provenanceNote: 'Restored from ${humanSourceLabel(current.source)}.',
      updatedAtIso: nowIso,
    );
    await _db.upsertAssessments([restored]);
    AssessmentOverride? remainingOverride;
    if (clearNotes || override.userNotes == null) {
      await _db.deleteOverride(current.id);
    } else {
      remainingOverride = AssessmentOverride(
        assessmentId: current.id,
        overriddenFields: const {},
        userNotes: override.userNotes,
        updatedAtIso: nowIso,
      );
      await _db.saveOverride(remainingOverride);
    }
    return (assessment: restored, override: remainingOverride);
  }

  Future<ResolutionResult> resolveConflict({
    required Assessment assessment,
    required List<AssessmentEvidence> evidence,
    required ConflictResolutionChoice choice,
    AssessmentOverride? existingOverride,
  }) async {
    final res = _engine.resolveConflict(
      assessment: assessment,
      evidence: evidence,
      choice: choice,
      existingOverride: existingOverride,
      nowUtc: DateTime.now().toUtc(),
    );
    await _db.upsertAssessments([res.assessment]);
    await _db.saveOverride(res.override);
    await _db.upsertEvidence(res.updatedEvidence);
    return res;
  }

  Future<SplitEvidenceResult> splitEvidence({
    required Assessment assessment,
    required List<AssessmentEvidence> evidence,
    required String targetEvidenceId,
  }) async {
    final res = _engine.splitEvidence(
      assessment: assessment,
      evidence: evidence,
      targetEvidenceId: targetEvidenceId,
      nowUtc: DateTime.now().toUtc(),
    );
    await _db.upsertAssessments([res.remainingAssessment, res.splitAssessment]);
    await _db.upsertEvidence(res.updatedEvidence);
    final mergedExcl = {...await loadSplitExclusions(), ...res.newExclusionPairKeys};
    await _db.setConfig(kSplitExclusionsConfigKey, jsonEncode(mergedExcl.toList()..sort()));
    return res;
  }

  Future<Set<String>> loadSplitExclusions() async {
    final raw = await _db.getConfig(kSplitExclusionsConfigKey) ??
        await _db.getConfig(kLegacySplitExclusionsConfigKey);
    if (raw == null || raw.isEmpty) return {};
    try {
      return (jsonDecode(raw) as List).map((e) => e.toString()).toSet();
    } catch (_) {
      return {};
    }
  }

  Future<ChecklistItem> addCustomChecklistItem({required String assessmentId, required String text, required int sortOrder}) async {
    final clean = text.trim();
    if (clean.isEmpty || clean.length > 140) {
      throw const FieldValidationException({'text': 'Enter a prep item (1–140 characters).'});
    }
    final key = topicKeyFor(assessmentId, clean);
    final item = ChecklistItem(id: 'ck_$key', assessmentId: assessmentId, topicKey: key, text: clean, sortOrder: sortOrder);
    await _db.upsertChecklistItem(item);
    return item;
  }

  Future<AssessmentOverride> saveNotes({required String assessmentId, required String? notes, AssessmentOverride? previous}) async {
    final clean = notes?.trim();
    final saved = AssessmentOverride(
      assessmentId: assessmentId,
      overriddenFields: previous?.overriddenFields ?? const {},
      userNotes: (clean == null || clean.isEmpty) ? null : clean,
      updatedAtIso: DateTime.now().toUtc().toIso8601String(),
    );
    await _db.saveOverride(saved);
    return saved;
  }

  static String? _opt(String? v) => (v == null || v.trim().isEmpty) ? null : v.trim();
}
