import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/db/app_store.dart';
import '../core/models/models.dart';
import '../core/plan/planner.dart';
import '../core/reconcile/reconciliation_engine.dart';
import '../platform/notifications.dart';
import 'providers.dart';
import 'radar_actions.dart';
import 'radar_state.dart';
import 'semester_notifier.dart';

export '../core/reconcile/reconciliation_engine.dart';
export 'radar_state.dart';

final radarNotifierProvider =
    AsyncNotifierProvider<RadarNotifier, RadarState>(RadarNotifier.new);

class RadarNotifier extends AsyncNotifier<RadarState> {
  bool _disposed = false;

  AppStore get _db => ref.read(localStoreProvider);
  NotificationService get _notifications => ref.read(notificationServiceProvider);
  RadarActions get _actions => RadarActions(_db);

  @override
  Future<RadarState> build() async {
    _disposed = false;
    ref.onDispose(() => _disposed = true);
    final scope = await ref.watch(
      semesterNotifierProvider.selectAsync((s) => (s.viewingSemesterId, s.isViewingArchived)),
    );
    return _loadForSemester(scope.$1);
  }

  Future<RadarState> _loadForSemester(String semesterId) async {
    final (
      (courses, assessments, grades, posts, allEvidence),
      (allOverrides, allChecklist, allChanges, completedTopics, customEvents),
    ) = await (
      (_db.loadCourses(semesterId: semesterId), _db.loadAssessments(semesterId: semesterId), _db.loadGradeItems(semesterId: semesterId), _db.loadForumPosts(semesterId: semesterId), _db.loadEvidence()).wait,
      (_db.loadOverrides(), _db.loadChecklistItems(), _db.loadChangeEvents(), _db.loadCompletedTopics(), _db.loadCustomEvents()).wait,
    ).wait;
    final cIds = {for (final c in courses) c.id};
    final aIds = {for (final a in assessments) a.id};
    final entityIds = {...aIds, for (final g in grades) g.id, for (final p in posts) p.id};
    final scopedChanges = allChanges.where((ch) {
      if (ch.courseId != null) return cIds.contains(ch.courseId);
      if (ch.entityId != null && !ch.entityId!.startsWith('auth:')) {
        return entityIds.contains(ch.entityId);
      }
      return true;
    }).toList();
    return RadarState(
      semesterId: semesterId,
      assessments: assessments,
      evidence: allEvidence.where((e) => aIds.contains(e.assessmentId)).toList(),
      overrides: {for (final e in allOverrides.entries) if (aIds.contains(e.key)) e.key: e.value},
      checklistItems: allChecklist.where((c) => c.assessmentId.isEmpty || aIds.contains(c.assessmentId)).toList(),
      grades: grades,
      forumPosts: posts,
      changes: scopedChanges,
      completedTopics: completedTopics,
      customEvents: customEvents,
    );
  }

  void _guardWritable() {
    if (ref.read(semesterNotifierProvider).valueOrNull?.isViewingArchived ?? false) {
      throw const ReadOnlyArchivedTermError();
    }
  }

  Future<RadarState> _currentState() async => state.valueOrNull ?? await future;

  Future<void> reload() async {
    final semId = (await _currentState()).semesterId;
    final next = await _loadForSemester(semId);
    if (!_disposed) state = AsyncData(next);
  }

  Future<void> toggleTopic(String assessmentId, String topicText) async {
    _guardWritable();
    final cur = await _currentState();
    final key = topicKeyFor(assessmentId, topicText);
    final next = Set<String>.from(cur.completedTopics);
    final done = !next.contains(key);
    done ? next.add(key) : next.remove(key);
    await _db.setTopicDone(key, done);
    await _db.upsertChecklistItem(
      ChecklistItem(id: 'ck_$key', assessmentId: assessmentId, topicKey: key, text: topicText, isDone: done),
    );
    final aIds = {for (final a in cur.assessments) a.id};
    final items = (await _db.loadChecklistItems())
        .where((c) => c.assessmentId.isEmpty || aIds.contains(c.assessmentId))
        .toList();
    if (!_disposed) state = AsyncData(cur.copyWith(completedTopics: next, checklistItems: items));
  }

  Future<void> addCustomChecklistItem(String assessmentId, String text) async {
    _guardWritable();
    final cur = await _currentState();
    await _actions.addCustomChecklistItem(
      assessmentId: assessmentId,
      text: text,
      sortOrder: cur.checklistItems.where((c) => c.assessmentId == assessmentId).length,
    );
    await reload();
  }

  Future<void> saveNotes(String assessmentId, String? notes) async {
    _guardWritable();
    final cur = await _currentState();
    await _actions.saveNotes(assessmentId: assessmentId, notes: notes, previous: cur.overrides[assessmentId]);
    await reload();
  }

  Future<void> markAllChangesSeen() async {
    _guardWritable();
    final cur = await _currentState();
    await _db.markAllChangesSeen();
    await _notifications.cancelMorningDigest();
    if (!_disposed) {
      state = AsyncData(cur.copyWith(changes: cur.changes.map((c) => c.copyWith(seen: true)).toList()));
    }
  }

  Future<void> upsertManualAssessment(Assessment assessment, {required bool examRemindersEnabled}) async {
    _guardWritable();
    final cur = await _currentState();
    await _db.upsertAssessments([assessment.copyWith(semesterId: cur.semesterId)]);
    await reload();
    await _resyncActiveReminders(examRemindersEnabled);
  }

  Future<Assessment> createManualAssessment({
    required String title, required AssessmentType type,
    String? courseId, String? courseName, String? dateIso,
    String? startTime, String? endTime, String? room,
    double? weightPercent, List<String> topics = const [], String? notes,
  }) async {
    _guardWritable();
    final cur = await _currentState();
    final created = await _actions.addManualAssessment(
      semesterId: cur.semesterId, title: title, type: type,
      courseId: courseId, courseName: courseName, dateIso: dateIso,
      startTime: startTime, endTime: endTime, room: room,
      weightPercent: weightPercent, topics: topics, notes: notes,
    );
    await reload();
    await _resyncActiveRemindersFromConfig();
    return created;
  }

  Future<Assessment> editAssessment({
    required String assessmentId, String? title, AssessmentType? type,
    String? dateIso, bool clearDateIso = false,
    String? startTime, bool clearStartTime = false,
    String? endTime, bool clearEndTime = false,
    String? room, bool clearRoom = false, double? weightPercent,
  }) async {
    _guardWritable();
    final cur = await _currentState();
    final updated = await _actions.editAssessment(
      current: cur.assessments.firstWhere((a) => a.id == assessmentId),
      existingOverride: cur.overrides[assessmentId],
      title: title, type: type, dateIso: dateIso, clearDateIso: clearDateIso,
      startTime: startTime, clearStartTime: clearStartTime,
      endTime: endTime, clearEndTime: clearEndTime,
      room: room, clearRoom: clearRoom, weightPercent: weightPercent,
    );
    await reload();
    await _resyncActiveRemindersFromConfig();
    return updated;
  }

  Future<Assessment> resetOverrides(String assessmentId, {bool clearNotes = false}) async {
    _guardWritable();
    final cur = await _currentState();
    final override = cur.overrides[assessmentId];
    final current = cur.assessments.firstWhere((a) => a.id == assessmentId);
    if (override == null) return current;
    final restored = await _actions.resetOverrides(
      current: current,
      override: override,
      evidence: cur.evidence.where((e) => e.assessmentId == assessmentId).toList(),
      clearNotes: clearNotes,
    );
    await reload();
    await _resyncActiveRemindersFromConfig();
    return restored;
  }

  Future<AssessmentUndoSnapshot> markSubmitted(String assessmentId, {bool submitted = true}) async {
    _guardWritable();
    final cur = await _currentState();
    final target = cur.assessments.firstWhere((a) => a.id == assessmentId);
    final nextState = submitted
        ? AssessmentLifecycleState.submitted
        : (target.dateIso == null ? AssessmentLifecycleState.undated : AssessmentLifecycleState.scheduled);
    final nextSub = submitted
        ? SubmissionStatus.submitted
        : (target.submissionStatus == SubmissionStatus.submitted
              ? SubmissionStatus.notSubmitted
              : target.submissionStatus);
    await _db.upsertAssessments([
      target.copyWith(lifecycleState: nextState, submissionStatus: nextSub),
    ]);
    if (submitted) await _notifications.cancelForAssessments([assessmentId]);
    await reload();
    await _resyncActiveRemindersFromConfig();
    return AssessmentUndoSnapshot(previousAssessment: target, previousOverride: cur.overrides[assessmentId]);
  }

  Future<AssessmentUndoSnapshot> dismissAssessment(String assessmentId) async {
    _guardWritable();
    final cur = await _currentState();
    final target = cur.assessments.firstWhere((a) => a.id == assessmentId);
    await _db.upsertAssessments([target.copyWith(lifecycleState: AssessmentLifecycleState.dismissed)]);
    await _notifications.cancelForAssessments([assessmentId]);
    await reload();
    await _resyncActiveRemindersFromConfig();
    return AssessmentUndoSnapshot(previousAssessment: target, previousOverride: cur.overrides[assessmentId]);
  }

  Future<void> restoreAssessment(AssessmentUndoSnapshot snapshot) async {
    _guardWritable();
    await _db.upsertAssessments([snapshot.previousAssessment]);
    if (snapshot.previousOverride != null) await _db.saveOverride(snapshot.previousOverride!);
    await reload();
    await _resyncActiveRemindersFromConfig();
  }

  Future<void> togglePin(String assessmentId) async {
    _guardWritable();
    final cur = await _currentState();
    final target = cur.assessments.firstWhere((a) => a.id == assessmentId);
    await _db.upsertAssessments([target.copyWith(isPinned: !target.isPinned)]);
    await reload();
  }

  Future<ResolutionResult> resolveConflict(String assessmentId, ConflictResolutionChoice choice) async {
    _guardWritable();
    final cur = await _currentState();
    final res = await _actions.resolveConflict(
      assessment: cur.assessments.firstWhere((a) => a.id == assessmentId),
      evidence: cur.evidence.where((e) => e.assessmentId == assessmentId).toList(),
      choice: choice,
      existingOverride: cur.overrides[assessmentId],
    );
    await reload();
    await _resyncActiveRemindersFromConfig();
    return res;
  }

  Future<SplitEvidenceResult> splitEvidence(String assessmentId, String targetEvidenceId) async {
    _guardWritable();
    final cur = await _currentState();
    final res = await _actions.splitEvidence(
      assessment: cur.assessments.firstWhere((a) => a.id == assessmentId),
      evidence: cur.evidence.where((e) => e.assessmentId == assessmentId).toList(),
      targetEvidenceId: targetEvidenceId,
    );
    await reload();
    await _resyncActiveRemindersFromConfig();
    return res;
  }

  Future<void> deleteAssessment(String id, {required bool examRemindersEnabled}) async {
    _guardWritable();
    await _db.deleteAssessment(id);
    await _notifications.cancelForAssessments([id]);
    await reload();
    await _resyncActiveReminders(examRemindersEnabled);
  }

  Future<void> deleteChecklistItem(String id) async { _guardWritable(); await _db.deleteChecklistItem(id); await reload(); }
  Future<void> saveOverride(AssessmentOverride override) async { _guardWritable(); await _db.saveOverride(override); await reload(); }
  Future<void> saveCustomEvent(CustomCalendarEvent event) async { _guardWritable(); await _db.saveCustomEvent(event); await reload(); }
  Future<void> deleteCustomEvent(String id) async { _guardWritable(); await _db.deleteCustomEvent(id); await reload(); }

  Future<void> _resyncActiveRemindersFromConfig() async =>
      _resyncActiveReminders((await _db.getConfig('notify_exam_reminders')) != '0');

  Future<void> _resyncActiveReminders(bool examRemindersEnabled) async {
    if (_disposed) return;
    final activeSem = ref.read(semesterNotifierProvider).valueOrNull?.activeSemester;
    if (activeSem == null) return;
    final enabled = examRemindersEnabled && !activeSem.isArchived;
    final (list, courses, quietRaw) = await (
      enabled ? _db.loadAssessments(semesterId: activeSem.id) : Future.value(const <Assessment>[]),
      enabled ? _db.loadCourses(semesterId: activeSem.id) : Future.value(const <Course>[]),
      _db.getConfig('quiet_hours_json'),
    ).wait;
    final quiet = QuietHoursConfig.decodeOrDefault(quietRaw);
    if (_disposed) return;
    await _notifications.syncExamReminders(list, enabled: enabled, config: quiet, courses: courses);
  }
}
