import '../backup/backup_payload.dart';
import '../models/models.dart';
import 'app_store.dart';
import 'in_memory_store_ops.dart';

class InMemoryStore implements AppStore {
  final _t = InMemoryStoreTables();

  @override
  Future<void> close() async {}
  @override
  Future<String?> getConfig(String key) async => _t.kv[key];
  @override
  Future<Map<String, String>> getConfigs(List<String> keys) async => {
    for (final k in keys)
      if (_t.kv.containsKey(k)) k: _t.kv[k]!,
  };
  @override
  Future<void> setConfig(String key, String value) async => _t.kv[key] = value;
  @override
  Future<void> deleteConfig(String key) async => _t.kv.remove(key);

  @override
  Future<List<Semester>> loadSemesters() async =>
      _t.semesters.values.toList()..sort((a, b) => (a.createdAtIso ?? a.id).compareTo(b.createdAtIso ?? b.id));
  @override
  Future<void> saveSemester(Semester semester) async => _t.semesters[semester.id] = semester;
  @override
  Future<void> switchActiveSemester(String semesterId) async {
    final target = _t.requireSemester(semesterId);
    if (target.isArchived) throw const ReadOnlyArchivedTermError();
    for (final k in _t.semesters.keys.toList()) {
      _t.semesters[k] = _t.semesters[k]!.copyWith(isActive: k == semesterId);
    }
  }
  @override
  Future<SemesterArchivePreview> previewArchiveSemester(String semesterId) async => SemesterArchivePreview(
    semesterId: semesterId,
    semesterName: _t.requireSemester(semesterId).name,
    courseCount: _t.courses.values.where((c) => c.semesterId == semesterId).length,
    assessmentCount: _t.assessments.values.where((a) => a.semesterId == semesterId).length,
  );
  @override
  Future<CascadeOperationResult> archiveSemester(String semesterId) async => _t.archiveSemester(semesterId);
  @override
  Future<void> unarchiveSemester(String semesterId) async => _t.unarchiveSemester(semesterId);
  @override
  Future<SemesterDeletePreview> previewDeleteSemester(String semesterId) async =>
      _t.previewDeleteSemester(semesterId);
  @override
  Future<CascadeOperationResult> deleteSemesterCascade(String semesterId) async => _t.deleteSemesterCascade(semesterId);

  @override
  Future<List<Course>> loadCourses({String? semesterId}) async =>
      (semesterId == null ? _t.courses.values.toList() : _t.courses.values.where((c) => c.semesterId == semesterId).toList())
        ..sort((a, b) => a.id.compareTo(b.id));
  @override
  Future<void> saveCourse(Course course) async => _t.courses[course.id] = course;
  @override
  Future<void> saveCourses(List<Course> courses) async {
    for (final c in courses) { _t.courses[c.id] = c; }
  }
  @override
  Future<void> deleteCourse(String id) async { _t.deleteCourseCascade(id); }
  @override
  Future<CourseDeletePreview> previewDeleteCourse(String courseId) async =>
      _t.previewDeleteCourse(courseId);
  @override
  Future<CascadeOperationResult> deleteCourseCascade(String courseId, {bool suppressMoodleResync = false}) async =>
      _t.deleteCourseCascade(courseId, suppressMoodleResync: suppressMoodleResync);
  @override
  Future<CourseMergePreview> previewMergeCourses({required String primaryCourseId, required String duplicateCourseId}) async =>
      _t.previewMerge(primaryCourseId, duplicateCourseId);
  @override
  Future<Course> mergeCourses({required String primaryCourseId, required String duplicateCourseId}) async =>
      _t.mergeCourses(primaryCourseId, duplicateCourseId);

  @override
  Future<List<ScheduleSlot>> loadSlots({String? semesterId}) async {
    if (semesterId == null) return _t.slots.values.toList();
    final cIds = _t.courses.values.where((c) => c.semesterId == semesterId).map((c) => c.id).toSet();
    return _t.slots.values.where((s) => cIds.contains(s.courseId)).toList();
  }
  @override
  Future<void> saveSlot(ScheduleSlot slot) async => _t.slots[slot.id] = slot;
  @override
  Future<void> saveSlots(List<ScheduleSlot> slots) async {
    for (final s in slots) { _t.slots[s.id] = s; }
  }
  @override
  Future<void> replaceAllSlots(List<ScheduleSlot> slots, {String? semesterId}) async {
    if (semesterId == null) {
      _t.exceptions.clear();
      _t.slots..clear()..addEntries(slots.map((s) => MapEntry(s.id, s)));
    } else {
      final cIds = _t.courses.values.where((c) => c.semesterId == semesterId).map((c) => c.id).toSet();
      final dropSlotIds = _t.slots.values.where((s) => cIds.contains(s.courseId)).map((s) => s.id).toSet();
      _t.exceptions.removeWhere((_, e) => dropSlotIds.contains(e.slotId));
      _t.slots.removeWhere((_, s) => cIds.contains(s.courseId));
      for (final s in slots) { _t.slots[s.id] = s; }
    }
  }
  @override
  Future<void> deleteSlot(String id) async {
    _t.slots.remove(id);
    _t.exceptions.removeWhere((_, e) => e.slotId == id);
  }
  @override
  Future<List<ScheduleException>> loadScheduleExceptions({
    String? slotId,
    String? semesterId,
  }) async {
    Iterable<ScheduleException> list = _t.exceptions.values;
    if (slotId != null) list = list.where((e) => e.slotId == slotId);
    if (semesterId != null) {
      final cIds = _t.courses.values.where((c) => c.semesterId == semesterId).map((c) => c.id).toSet();
      final sIds = _t.slots.values.where((s) => cIds.contains(s.courseId)).map((s) => s.id).toSet();
      list = list.where((e) {
        if (sIds.contains(e.slotId)) return true;
        if (e.kind == ScheduleExceptionKind.extraSession) {
          final cid = e.slotId.startsWith('extra:') ? e.slotId.substring(6) : e.slotId;
          return cIds.contains(cid);
        }
        return false;
      });
    }
    return list.toList();
  }
  @override
  Future<void> saveScheduleException(ScheduleException ex) async => _t.exceptions[ex.id] = ex;
  @override
  Future<void> deleteScheduleException(String id) async => _t.exceptions.remove(id);

  @override
  Future<List<Assessment>> loadAssessments({String? semesterId}) async =>
      semesterId == null ? _t.assessments.values.toList() : _t.assessments.values.where((a) => a.semesterId == semesterId).toList();
  @override
  Future<void> upsertAssessments(List<Assessment> list) async {
    for (final a in list) { _t.assessments[a.id] = a; }
  }
  @override
  Future<void> deleteAssessment(String id) async {
    _t.assessments.remove(id);
    _t.evidence.removeWhere((_, e) => e.assessmentId == id);
    _t.overrides.remove(id);
    _t.checklist.removeWhere((_, c) => c.assessmentId == id);
  }
  @override
  Future<List<AssessmentEvidence>> loadEvidence({
    String? assessmentId,
    String? semesterId,
  }) async {
    Iterable<AssessmentEvidence> list = _t.evidence.values;
    if (assessmentId != null) list = list.where((e) => e.assessmentId == assessmentId);
    if (semesterId != null) {
      list = list.where((e) => _t.assessments[e.assessmentId]?.semesterId == semesterId);
    }
    return list.toList();
  }
  @override
  Future<void> upsertEvidence(List<AssessmentEvidence> items) async {
    for (final e in items) { _t.evidence[e.id] = e; }
  }
  @override
  Future<Map<String, AssessmentOverride>> loadOverrides({String? semesterId}) async {
    if (semesterId == null) return Map.from(_t.overrides);
    return {
      for (final e in _t.overrides.entries)
        if (_t.assessments[e.key]?.semesterId == semesterId) e.key: e.value,
    };
  }
  @override
  Future<void> saveOverride(AssessmentOverride o) async => _t.overrides[o.assessmentId] = o;
  @override
  Future<void> deleteOverride(String id) async => _t.overrides.remove(id);
  @override
  Future<List<ChecklistItem>> loadChecklistItems({
    String? assessmentId,
    String? semesterId,
  }) async {
    Iterable<ChecklistItem> list = _t.checklist.values;
    if (assessmentId != null) list = list.where((c) => c.assessmentId == assessmentId);
    if (semesterId != null) {
      list = list.where(
        (c) => c.assessmentId.isEmpty || _t.assessments[c.assessmentId]?.semesterId == semesterId,
      );
    }
    return list.toList()..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
  }
  @override
  Future<void> upsertChecklistItem(ChecklistItem item) async => _t.checklist[item.id] = item;
  @override
  Future<void> deleteChecklistItem(String id) async => _t.checklist.remove(id);
  @override
  Future<List<GradeItem>> loadGradeItems({String? semesterId}) async {
    if (semesterId == null) return _t.grades.values.toList();
    final cIds = _t.courses.values.where((c) => c.semesterId == semesterId).map((c) => c.id).toSet();
    return _t.grades.values.where((g) => cIds.contains(g.courseId)).toList();
  }
  @override
  Future<void> upsertGradeItems(List<GradeItem> items) async {
    for (final g in items) { _t.grades[g.id] = g; }
  }
  @override
  Future<List<ForumPost>> loadForumPosts({String? semesterId}) async {
    final list = semesterId == null
        ? _t.posts.values.toList()
        : _t.posts.values.where((p) => _t.courses[p.courseId]?.semesterId == semesterId).toList();
    return list..sort((a, b) => b.modifiedEpoch.compareTo(a.modifiedEpoch));
  }
  @override
  Future<void> upsertForumPosts(List<ForumPost> posts) async {
    for (final p in posts) { _t.posts[p.id] = p; }
  }
  @override
  Future<List<ChangeEvent>> loadChangeEvents({int limit = 60}) async =>
      (_t.changes.values.toList()..sort((a, b) => b.detectedAtIso.compareTo(a.detectedAtIso))).take(limit).toList();
  @override
  Future<void> addChangeEvents(List<ChangeEvent> events) async {
    for (final e in events) { _t.changes[e.id] = e; }
  }
  @override
  Future<void> markAllChangesSeen() async {
    for (final k in _t.changes.keys.toList()) { _t.changes[k] = _t.changes[k]!.copyWith(seen: true); }
  }
  @override
  Future<void> markChangeSeen(String id) async {
    if (_t.changes.containsKey(id)) _t.changes[id] = _t.changes[id]!.copyWith(seen: true);
  }
  @override
  Future<List<SyncRun>> loadSyncRuns({String? source, int limit = 50}) async {
    final list = source == null ? _t.syncRuns.toList() : _t.syncRuns.where((r) => r.source == source).toList();
    list.sort((a, b) => b.startedAtIso.compareTo(a.startedAtIso));
    return list.take(limit).toList();
  }
  @override
  Future<void> recordSyncRun(SyncRun run) async {
    _t.syncRuns.removeWhere((r) => r.id == run.id);
    _t.syncRuns.add(run);
    final forSource = _t.syncRuns.where((r) => r.source == run.source).toList()
      ..sort((a, b) => b.startedAtIso.compareTo(a.startedAtIso));
    if (forSource.length > 50) {
      final keep = forSource.take(50).map((r) => r.id).toSet();
      _t.syncRuns.removeWhere((r) => r.source == run.source && !keep.contains(r.id));
    }
  }
  @override
  Future<Set<int>> loadIgnoredMoodleCourseIds() async => Set.from(_t.ignoredMoodleIds);
  @override
  Future<void> setIgnoredMoodleCourseIds(Set<int> ids) async {
    _t.ignoredMoodleIds..clear()..addAll(ids);
  }
  @override
  Future<Set<String>> loadCompletedTopics() async => {
    ..._t.topics,
    for (final c in _t.checklist.values) if (c.isDone) c.topicKey,
  };
  @override
  Future<void> setTopicDone(String key, bool done) async {
    if (done) {
      _t.topics.add(key);
    } else {
      _t.topics.remove(key);
    }
    for (final id in _t.checklist.keys.toList()) {
      final item = _t.checklist[id]!;
      if (item.topicKey == key) {
        _t.checklist[id] = item.copyWith(isDone: done);
      }
    }
  }
  @override
  Future<List<CustomCalendarEvent>> loadCustomEvents() async => _t.events.values.toList();
  @override
  Future<void> saveCustomEvent(CustomCalendarEvent event) async => _t.events[event.id] = event;
  @override
  Future<void> deleteCustomEvent(String id) async => _t.events.remove(id);

  @override
  Future<void> applyBackupRestoreAtomic(
    BackupPayloadV2 payload, {
    required bool replace,
  }) async => _t.applyBackupRestoreAtomic(payload, replace: replace);
}
