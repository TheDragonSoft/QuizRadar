import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/db/app_store.dart';
import '../core/models/models.dart';
import '../core/plan/planner.dart';
import '../core/reconcile/reconciliation_engine.dart';
import '../platform/notifications.dart';
import 'courses_notifier.dart';
import 'providers.dart';
import 'radar_actions.dart';
import 'radar_state.dart';
import 'semester_notifier.dart';
import 'settings_notifier.dart';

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

  Future<List<Course>> _coursesForSemester(String semesterId) async {
    final loaded = ref.read(coursesNotifierProvider).valueOrNull;
    if (loaded != null && loaded.semesterId == semesterId) return loaded.courses;
    final cs = await ref.read(coursesNotifierProvider.future);
    return cs.semesterId == semesterId ? cs.courses : _db.loadCourses(semesterId: semesterId);
  }

  Future<RadarState> _loadForSemester(String semesterId) async {
    final l = await Future.wait<Object>([
      _coursesForSemester(semesterId), _db.loadAssessments(semesterId: semesterId),
      _db.loadGradeItems(semesterId: semesterId), _db.loadForumPosts(semesterId: semesterId),
      _db.loadEvidence(), _db.loadOverrides(), _db.loadChecklistItems(),
      _db.loadChangeEvents(), _db.loadCompletedTopics(), _db.loadCustomEvents(),
    ]);
    final courses = l[0] as List<Course>, assessments = l[1] as List<Assessment>;
    final grades = l[2] as List<GradeItem>, posts = l[3] as List<ForumPost>;
    final allEvidence = l[4] as List<AssessmentEvidence>, allOverrides = l[5] as Map<String, AssessmentOverride>;
    final allChecklist = l[6] as List<ChecklistItem>, allChanges = l[7] as List<ChangeEvent>;
    final completedTopics = l[8] as Set<String>, customEvents = l[9] as List<CustomCalendarEvent>;

    final cIds = {for (final c in courses) c.id}, aIds = {for (final a in assessments) a.id};
    final entityIds = {...aIds, for (final g in grades) g.id, for (final p in posts) p.id};
    final scopedChanges = allChanges.where((ch) {
      if (ch.courseId != null) return cIds.contains(ch.courseId);
      if (ch.entityId != null && !ch.entityId!.startsWith('auth:')) return entityIds.contains(ch.entityId);
      return true;
    }).toList();
    return RadarState(
      semesterId: semesterId, assessments: assessments,
      evidence: allEvidence.where((e) => aIds.contains(e.assessmentId)).toList(),
      overrides: {for (final e in allOverrides.entries) if (aIds.contains(e.key)) e.key: e.value},
      checklistItems: allChecklist.where((c) => c.assessmentId.isEmpty || aIds.contains(c.assessmentId)).toList(),
      grades: grades, forumPosts: posts, changes: scopedChanges,
      completedTopics: completedTopics, customEvents: customEvents,
    );
  }

  void _emit(RadarState next) { if (!_disposed) state = AsyncData(next); }

  Future<RadarState> _writableState() async {
    if (ref.read(semesterNotifierProvider).valueOrNull?.isViewingArchived ?? false) {
      throw const ReadOnlyArchivedTermError();
    }
    return state.valueOrNull ?? await future;
  }

  Future<void> reload() async => _emit(await _loadForSemester((state.valueOrNull ?? await future).semesterId));

  Future<void> toggleTopic(String assessmentId, String topicText) async {
    final cur = await _writableState();
    final key = topicKeyFor(assessmentId, topicText);
    final next = Set<String>.from(cur.completedTopics);
    final done = !next.contains(key);
    done ? next.add(key) : next.remove(key);
    final item = ChecklistItem(id: 'ck_$key', assessmentId: assessmentId, topicKey: key, text: topicText, isDone: done);
    await _db.setTopicDone(key, done);
    await _db.upsertChecklistItem(item);
    final synced = [for (final c in cur.checklistItems) c.topicKey == key ? c.copyWith(isDone: done) : c];
    _emit(cur.copyWith(completedTopics: next, checklistItems: _upsertChecklist(synced, item)));
  }

  Future<void> addCustomChecklistItem(String assessmentId, String text) async {
    final cur = await _writableState();
    final item = await _actions.addCustomChecklistItem(assessmentId: assessmentId, text: text, sortOrder: cur.checklistItems.where((c) => c.assessmentId == assessmentId).length);
    _emit(cur.copyWith(checklistItems: _upsertChecklist(cur.checklistItems, item)));
  }

  Future<void> saveNotes(String assessmentId, String? notes) async {
    final cur = await _writableState();
    final saved = await _actions.saveNotes(assessmentId: assessmentId, notes: notes, previous: cur.overrides[assessmentId]);
    _emit(cur.copyWith(overrides: {...cur.overrides, assessmentId: saved}));
  }

  Future<void> markAllChangesSeen() async {
    final cur = await _writableState();
    await _db.markAllChangesSeen();
    await _notifications.cancelMorningDigest();
    _emit(cur.copyWith(changes: cur.changes.map((c) => c.copyWith(seen: true)).toList()));
  }

  Future<void> upsertManualAssessment(Assessment assessment, {required bool examRemindersEnabled}) async {
    final cur = await _writableState();
    final scoped = assessment.copyWith(semesterId: cur.semesterId);
    await _db.upsertAssessments([scoped]);
    _emit(cur.copyWith(assessments: _upsertById(cur.assessments, scoped, (a) => a.id)));
    await _resyncActiveReminders(examRemindersEnabled);
  }

  Future<Assessment> createManualAssessment({
    required String title, required AssessmentType type, String? courseId, String? courseName,
    String? dateIso, String? startTime, String? endTime, String? room,
    double? weightPercent, List<String> topics = const [], String? notes,
  }) async {
    final cur = await _writableState();
    final created = await _actions.addManualAssessment(
      semesterId: cur.semesterId, title: title, type: type, courseId: courseId, courseName: courseName,
      dateIso: dateIso, startTime: startTime, endTime: endTime, room: room, weightPercent: weightPercent, topics: topics, notes: notes,
    );
    await reload();
    await _resyncActiveRemindersFromState();
    return created;
  }

  Future<Assessment> editAssessment({
    required String assessmentId, String? title, AssessmentType? type, String? dateIso, bool clearDateIso = false,
    String? startTime, bool clearStartTime = false, String? endTime, bool clearEndTime = false,
    String? room, bool clearRoom = false, double? weightPercent,
  }) async {
    final cur = await _writableState();
    final res = await _actions.editAssessment(
      current: cur.assessments.firstWhere((a) => a.id == assessmentId), existingOverride: cur.overrides[assessmentId],
      title: title, type: type, dateIso: dateIso, clearDateIso: clearDateIso, startTime: startTime, clearStartTime: clearStartTime,
      endTime: endTime, clearEndTime: clearEndTime, room: room, clearRoom: clearRoom, weightPercent: weightPercent,
    );
    _emit(cur.copyWith(assessments: _upsertById(cur.assessments, res.assessment, (a) => a.id), overrides: res.override != null ? {...cur.overrides, assessmentId: res.override!} : cur.overrides));
    await _resyncActiveRemindersFromState();
    return res.assessment;
  }

  Future<Assessment> resetOverrides(String assessmentId, {bool clearNotes = false}) async {
    final cur = await _writableState();
    final override = cur.overrides[assessmentId], current = cur.assessments.firstWhere((a) => a.id == assessmentId);
    if (override == null) return current;
    final res = await _actions.resetOverrides(current: current, override: override, clearNotes: clearNotes, evidence: cur.evidence.where((e) => e.assessmentId == assessmentId).toList());
    final nextOv = Map<String, AssessmentOverride>.from(cur.overrides);
    res.override == null ? nextOv.remove(assessmentId) : nextOv[assessmentId] = res.override!;
    _emit(cur.copyWith(assessments: _upsertById(cur.assessments, res.assessment, (a) => a.id), overrides: nextOv));
    await _resyncActiveRemindersFromState();
    return res.assessment;
  }

  Future<AssessmentUndoSnapshot> markSubmitted(String assessmentId, {bool submitted = true}) async {
    final cur = await _writableState();
    final target = cur.assessments.firstWhere((a) => a.id == assessmentId);
    final nextState = submitted ? AssessmentLifecycleState.submitted : (target.dateIso == null ? AssessmentLifecycleState.undated : AssessmentLifecycleState.scheduled);
    final nextSub = submitted ? SubmissionStatus.submitted : (target.submissionStatus == SubmissionStatus.submitted ? SubmissionStatus.notSubmitted : target.submissionStatus);
    final updated = target.copyWith(lifecycleState: nextState, submissionStatus: nextSub);
    await _db.upsertAssessments([updated]);
    if (submitted) await _notifications.cancelForAssessments([assessmentId]);
    _emit(cur.copyWith(assessments: _upsertById(cur.assessments, updated, (a) => a.id)));
    await _resyncActiveRemindersFromState();
    return AssessmentUndoSnapshot(previousAssessment: target, previousOverride: cur.overrides[assessmentId]);
  }

  Future<AssessmentUndoSnapshot> dismissAssessment(String assessmentId) async {
    final cur = await _writableState();
    final target = cur.assessments.firstWhere((a) => a.id == assessmentId);
    final updated = target.copyWith(lifecycleState: AssessmentLifecycleState.dismissed);
    await _db.upsertAssessments([updated]);
    await _notifications.cancelForAssessments([assessmentId]);
    _emit(cur.copyWith(assessments: _upsertById(cur.assessments, updated, (a) => a.id)));
    await _resyncActiveRemindersFromState();
    return AssessmentUndoSnapshot(previousAssessment: target, previousOverride: cur.overrides[assessmentId]);
  }

  Future<void> restoreAssessment(AssessmentUndoSnapshot snapshot) async {
    final cur = await _writableState();
    await _db.upsertAssessments([snapshot.previousAssessment]);
    if (snapshot.previousOverride != null) await _db.saveOverride(snapshot.previousOverride!);
    _emit(cur.copyWith(
      assessments: _upsertById(cur.assessments, snapshot.previousAssessment, (a) => a.id),
      overrides: snapshot.previousOverride != null ? {...cur.overrides, snapshot.previousAssessment.id: snapshot.previousOverride!} : cur.overrides,
    ));
    await _resyncActiveRemindersFromState();
  }

  Future<void> togglePin(String assessmentId) async {
    final cur = await _writableState();
    final target = cur.assessments.firstWhere((a) => a.id == assessmentId);
    final next = target.copyWith(isPinned: !target.isPinned);
    await _db.upsertAssessments([next]);
    _emit(cur.copyWith(assessments: _upsertById(cur.assessments, next, (a) => a.id)));
  }

  Future<ResolutionResult> resolveConflict(String assessmentId, ConflictResolutionChoice choice) async {
    final cur = await _writableState();
    final res = await _actions.resolveConflict(
      assessment: cur.assessments.firstWhere((a) => a.id == assessmentId),
      evidence: cur.evidence.where((e) => e.assessmentId == assessmentId).toList(),
      choice: choice, existingOverride: cur.overrides[assessmentId],
    );
    var nextEv = cur.evidence;
    for (final ev in res.updatedEvidence) { nextEv = _upsertById(nextEv, ev, (e) => e.id); }
    _emit(cur.copyWith(assessments: _upsertById(cur.assessments, res.assessment, (a) => a.id), overrides: {...cur.overrides, assessmentId: res.override}, evidence: nextEv));
    await _resyncActiveRemindersFromState();
    return res;
  }

  Future<SplitEvidenceResult> splitEvidence(String assessmentId, String targetEvidenceId) async {
    final cur = await _writableState();
    final res = await _actions.splitEvidence(assessment: cur.assessments.firstWhere((a) => a.id == assessmentId), evidence: cur.evidence.where((e) => e.assessmentId == assessmentId).toList(), targetEvidenceId: targetEvidenceId);
    await reload();
    await _resyncActiveRemindersFromState();
    return res;
  }

  Future<void> deleteAssessment(String id, {required bool examRemindersEnabled}) async {
    final cur = await _writableState();
    await _db.deleteAssessment(id);
    await _notifications.cancelForAssessments([id]);
    _emit(cur.copyWith(
      assessments: [for (final a in cur.assessments) if (a.id != id) a],
      evidence: [for (final e in cur.evidence) if (e.assessmentId != id) e],
      overrides: Map<String, AssessmentOverride>.from(cur.overrides)..remove(id),
      checklistItems: [for (final c in cur.checklistItems) if (c.assessmentId != id) c],
    ));
    await _resyncActiveReminders(examRemindersEnabled);
  }

  Future<void> deleteChecklistItem(String id) async {
    final cur = await _writableState();
    await _db.deleteChecklistItem(id);
    _emit(cur.copyWith(checklistItems: [for (final c in cur.checklistItems) if (c.id != id) c]));
  }

  Future<void> saveOverride(AssessmentOverride override) async {
    final cur = await _writableState();
    await _db.saveOverride(override);
    if (cur.assessments.any((a) => a.id == override.assessmentId)) _emit(cur.copyWith(overrides: {...cur.overrides, override.assessmentId: override}));
  }

  Future<void> saveCustomEvent(CustomCalendarEvent event) async {
    final cur = await _writableState();
    await _db.saveCustomEvent(event);
    _emit(cur.copyWith(customEvents: _upsertById(cur.customEvents, event, (e) => e.id)));
  }

  Future<void> deleteCustomEvent(String id) async {
    final cur = await _writableState();
    await _db.deleteCustomEvent(id);
    _emit(cur.copyWith(customEvents: [for (final e in cur.customEvents) if (e.id != id) e]));
  }

  Future<void> _resyncActiveRemindersFromState() async {
    final s = ref.read(settingsNotifierProvider).valueOrNull;
    await _resyncActiveReminders(s != null ? s.examRemindersEnabled : (await _db.getConfig('notify_exam_reminders')) != '0');
  }

  Future<void> _resyncActiveReminders(bool examRemindersEnabled) async {
    if (_disposed) return;
    final activeSem = ref.read(semesterNotifierProvider).valueOrNull?.activeSemester;
    if (activeSem == null) return;
    final enabled = examRemindersEnabled && !activeSem.isArchived;
    final radar = state.valueOrNull, cVal = ref.read(coursesNotifierProvider).valueOrNull, s = ref.read(settingsNotifierProvider).valueOrNull;
    final list = !enabled ? const <Assessment>[] : (radar != null && radar.semesterId == activeSem.id ? radar.assessments : await _db.loadAssessments(semesterId: activeSem.id));
    final courses = !enabled ? const <Course>[] : (cVal != null && cVal.semesterId == activeSem.id ? cVal.courses : await _db.loadCourses(semesterId: activeSem.id));
    final quiet = s != null ? s.quietHours : QuietHoursConfig.decodeOrDefault(await _db.getConfig('quiet_hours_json'));
    if (_disposed) return;
    await _notifications.syncExamReminders(list, enabled: enabled, config: quiet, courses: courses);
  }

  static List<ChecklistItem> _upsertChecklist(List<ChecklistItem> list, ChecklistItem item) => _upsertById(list, item, (c) => c.id)..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

  static List<T> _upsertById<T>(List<T> list, T item, String Function(T) idOf) {
    final id = idOf(item);
    final idx = list.indexWhere((e) => idOf(e) == id);
    final out = List<T>.of(list);
    if (idx >= 0) { out[idx] = item; } else { out.add(item); }
    return out;
  }
}
