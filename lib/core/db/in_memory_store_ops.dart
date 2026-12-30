import 'dart:convert';

import '../backup/backup_payload.dart';
import '../models/models.dart';
import 'course_ops_dao.dart';

/// Shared backing state & cascade/merge operations for `InMemoryStore`.
class InMemoryStoreTables {
  final kv = <String, String>{};
  final semesters = <String, Semester>{
    kDefaultSemesterId: const Semester(
      id: kDefaultSemesterId,
      name: kDefaultSemesterName,
      isActive: true,
    ),
  };
  final courses = <String, Course>{};
  final slots = <String, ScheduleSlot>{};
  final exceptions = <String, ScheduleException>{};
  final assessments = <String, Assessment>{};
  final evidence = <String, AssessmentEvidence>{};
  final overrides = <String, AssessmentOverride>{};
  final checklist = <String, ChecklistItem>{};
  final grades = <String, GradeItem>{};
  final posts = <String, ForumPost>{};
  final changes = <String, ChangeEvent>{};
  final syncRuns = <SyncRun>[];
  final ignoredMoodleIds = <int>{};
  final topics = <String>{};
  final events = <String, CustomCalendarEvent>{};

  Semester requireSemester(String id) {
    final s = semesters[id];
    if (s == null) throw StateError('Semester not found: $id');
    return s;
  }

  Course requireCourse(String id) {
    final c = courses[id];
    if (c == null) throw StateError('Course not found: $id');
    return c;
  }

  SemesterDeletePreview previewDeleteSemester(String semesterId) {
    final sem = requireSemester(semesterId);
    final cIds = courses.values.where((c) => c.semesterId == semesterId).map((c) => c.id).toSet();
    return SemesterDeletePreview(
      semesterId: semesterId,
      semesterName: sem.name,
      courseCount: cIds.length,
      slotCount: slots.values.where((s) => cIds.contains(s.courseId)).length,
      assessmentCount: assessments.values.where((a) => a.semesterId == semesterId || cIds.contains(a.courseId)).length,
      gradeCount: grades.values.where((g) => cIds.contains(g.courseId)).length,
      forumPostCount: posts.values.where((p) => cIds.contains(p.courseId)).length,
    );
  }

  CourseDeletePreview previewDeleteCourse(String courseId) {
    final course = requireCourse(courseId);
    final sIds = slots.values.where((s) => s.courseId == courseId).map((s) => s.id).toSet();
    return CourseDeletePreview(
      course: course,
      slotCount: sIds.length,
      exceptionCount: exceptions.values.where((e) => sIds.contains(e.slotId)).length,
      assessmentCount: assessments.values.where((a) => a.courseId == courseId).length,
      gradeCount: grades.values.where((g) => g.courseId == courseId).length,
      forumPostCount: posts.values.where((p) => p.courseId == courseId).length,
      changeEventCount: changes.values.where((ch) => ch.courseId == courseId).length,
    );
  }

  CascadeOperationResult archiveSemester(String semesterId) {
    final sem = requireSemester(semesterId);
    String? replacementId;
    var keepActive = sem.isActive;
    if (sem.isActive) {
      final others = semesters.values
          .where((s) => s.id != semesterId && !s.isArchived)
          .toList();
      if (others.isNotEmpty) {
        keepActive = false;
        replacementId = others.first.id;
        semesters[replacementId] = others.first.copyWith(isActive: true);
      }
    }
    semesters[semesterId] = sem.copyWith(isArchived: true, isActive: keepActive);
    final affected = <String>[];
    for (final k in assessments.keys.toList()) {
      final a = assessments[k]!;
      if (a.semesterId != semesterId) continue;
      final st = a.effectiveLifecycleState;
      if (st == AssessmentLifecycleState.dismissed) continue;
      affected.add(a.id);
      assessments[k] = a.copyWith(preArchiveState: st, lifecycleState: AssessmentLifecycleState.archived);
    }
    return CascadeOperationResult(
      affectedAssessmentIds: affected,
      replacementActiveSemesterId: replacementId,
    );
  }

  void unarchiveSemester(String semesterId) {
    semesters[semesterId] = requireSemester(semesterId).copyWith(isArchived: false);
    for (final k in assessments.keys.toList()) {
      final a = assessments[k]!;
      if (a.semesterId != semesterId || a.lifecycleState != AssessmentLifecycleState.archived) continue;
      final restored = a.preArchiveState ??
          (a.dateIso == null ? AssessmentLifecycleState.undated : AssessmentLifecycleState.scheduled);
      assessments[k] = a.copyWith(lifecycleState: restored, clearPreArchiveState: true);
    }
  }

  CascadeOperationResult deleteSemesterCascade(String semesterId) {
    final target = requireSemester(semesterId);
    final cIds = courses.values.where((c) => c.semesterId == semesterId).map((c) => c.id).toSet();
    final sIds = slots.values.where((s) => cIds.contains(s.courseId)).map((s) => s.id).toSet();
    final aIds = assessments.values
        .where((a) => a.semesterId == semesterId || cIds.contains(a.courseId))
        .map((a) => a.id)
        .toList();
    final aSet = aIds.toSet();
    exceptions.removeWhere((_, e) => sIds.contains(e.slotId));
    slots.removeWhere((_, s) => cIds.contains(s.courseId));
    evidence.removeWhere((_, e) => aSet.contains(e.assessmentId));
    overrides.removeWhere((id, _) => aSet.contains(id));
    checklist.removeWhere((_, c) => aSet.contains(c.assessmentId));
    assessments.removeWhere((id, _) => aSet.contains(id));
    grades.removeWhere((_, g) => cIds.contains(g.courseId));
    posts.removeWhere((_, p) => cIds.contains(p.courseId));
    changes.removeWhere((_, ch) => cIds.contains(ch.courseId));
    courses.removeWhere((id, _) => cIds.contains(id));
    semesters.remove(semesterId);
    final wasActive = target.isActive;
    String? replacementId;
    if (semesters.isEmpty) {
      replacementId = 'sem_${DateTime.now().microsecondsSinceEpoch}';
      semesters[replacementId] = Semester(id: replacementId, name: kDefaultSemesterName, isActive: true);
    } else if (wasActive) {
      final pick = semesters.values.firstWhere((s) => !s.isArchived, orElse: () => semesters.values.first);
      replacementId = pick.id;
      for (final k in semesters.keys.toList()) {
        semesters[k] = semesters[k]!.copyWith(isActive: k == pick.id);
      }
    }
    return CascadeOperationResult(affectedAssessmentIds: aIds, replacementActiveSemesterId: replacementId);
  }

  CascadeOperationResult deleteCourseCascade(String courseId, {bool suppressMoodleResync = false}) {
    final course = courses.remove(courseId);
    final sIds = slots.values.where((s) => s.courseId == courseId).map((s) => s.id).toSet();
    final aIds = assessments.values.where((a) => a.courseId == courseId).map((a) => a.id).toList();
    final aSet = aIds.toSet();
    exceptions.removeWhere((_, e) => sIds.contains(e.slotId));
    slots.removeWhere((_, s) => s.courseId == courseId);
    evidence.removeWhere((_, e) => aSet.contains(e.assessmentId));
    overrides.removeWhere((id, _) => aSet.contains(id));
    checklist.removeWhere((_, c) => aSet.contains(c.assessmentId));
    assessments.removeWhere((id, _) => aSet.contains(id));
    grades.removeWhere((_, g) => g.courseId == courseId);
    posts.removeWhere((_, p) => p.courseId == courseId);
    changes.removeWhere((_, ch) => ch.courseId == courseId);
    if (suppressMoodleResync && course?.moodleId != null) ignoredMoodleIds.add(course!.moodleId!);
    return CascadeOperationResult(affectedAssessmentIds: aIds);
  }

  CourseMergePreview previewMerge(String primaryId, String duplicateId) {
    if (primaryId == duplicateId) {
      throw ArgumentError('Cannot merge a course with itself.');
    }
    final p = requireCourse(primaryId);
    final d = requireCourse(duplicateId);
    if (p.semesterId != d.semesterId) {
      throw StateError('Cannot merge courses from different semesters.');
    }
    final pSlots = slots.values.where((s) => s.courseId == p.id).toList();
    final dSlots = slots.values.where((s) => s.courseId == d.id).toList();
    final sigs = {for (final s in pSlots) s.dedupeSignature};
    var dupes = 0;
    for (final s in dSlots) {
      if (!sigs.add(s.dedupeSignature)) dupes++;
    }
    return CourseMergePreview(
      primary: p,
      duplicate: d,
      mergedAliases: combineCourseAliases(p, d),
      retainedMoodleId: p.moodleId ?? d.moodleId,
      retainedSection: p.studentSection ?? d.studentSection,
      totalSlotsAfterDedupe: pSlots.length + dSlots.length - dupes,
      deduplicatedSlotCount: dupes,
      assessmentCount: assessments.values.where((a) => a.courseId == p.id || a.courseId == d.id).length,
      gradeCount: grades.values.where((g) => g.courseId == p.id || g.courseId == d.id).length,
      forumPostCount: posts.values.where((f) => f.courseId == p.id || f.courseId == d.id).length,
    );
  }

  Course mergeCourses(String primaryId, String duplicateId) {
    if (primaryId == duplicateId) {
      throw ArgumentError('Cannot merge a course with itself.');
    }
    final p = requireCourse(primaryId);
    final d = requireCourse(duplicateId);
    if (p.semesterId != d.semesterId) {
      throw StateError('Cannot merge courses from different semesters.');
    }
    final merged = p.copyWith(
      moodleId: p.moodleId ?? d.moodleId,
      aliases: combineCourseAliases(p, d),
      studentSection: p.studentSection ?? d.studentSection,
      credits: p.credits ?? d.credits,
      instructorName: p.instructorName ?? d.instructorName,
      instructorEmail: p.instructorEmail ?? d.instructorEmail,
      syllabusWeights: p.syllabusWeights.isNotEmpty ? p.syllabusWeights : d.syllabusWeights,
    );
    courses[p.id] = merged;
    final sigToId = {for (final s in slots.values) if (s.courseId == p.id) s.dedupeSignature: s.id};
    for (final k in slots.keys.toList()) {
      final s = slots[k]!;
      if (s.courseId != d.id) continue;
      final survivingId = sigToId[s.dedupeSignature];
      if (survivingId != null) {
        slots.remove(k);
        for (final exK in exceptions.keys.toList()) {
          final ex = exceptions[exK]!;
          if (ex.slotId == k) exceptions[exK] = ex.copyWith(slotId: survivingId);
        }
      } else {
        sigToId[s.dedupeSignature] = k;
        slots[k] = s.copyWith(courseId: p.id);
      }
    }
    for (final k in assessments.keys.toList()) {
      if (assessments[k]!.courseId == d.id) assessments[k] = assessments[k]!.copyWith(courseId: p.id, courseName: merged.displayName);
    }
    for (final k in grades.keys.toList()) {
      if (grades[k]!.courseId == d.id) grades[k] = grades[k]!.copyWith(courseId: p.id);
    }
    for (final k in posts.keys.toList()) {
      if (posts[k]!.courseId == d.id) posts[k] = posts[k]!.copyWith(courseId: p.id);
    }
    for (final k in changes.keys.toList()) {
      if (changes[k]!.courseId == d.id) changes[k] = changes[k]!.copyWith(courseId: p.id);
    }
    courses.remove(d.id);
    return merged;
  }

  void applyBackupRestoreAtomic(
    BackupPayloadV2 payload, {
    required bool replace,
  }) {
    if (replace) {
      semesters.clear(); courses.clear(); slots.clear();
      exceptions.clear(); assessments.clear(); evidence.clear();
      overrides.clear(); checklist.clear(); events.clear();
      topics.clear(); grades.clear(); posts.clear();
      changes.clear(); syncRuns.clear();
    }
    final sems = payload.semesters.isNotEmpty
        ? payload.semesters
        : const [Semester(id: kDefaultSemesterId, name: kDefaultSemesterName, isActive: true)];
    final activeSem = sems.firstWhere(
      (s) => s.isActive && !s.isArchived,
      orElse: () => sems.firstWhere((s) => !s.isArchived, orElse: () => sems.first),
    );
    for (final k in semesters.keys.toList()) {
      semesters[k] = semesters[k]!.copyWith(isActive: false);
    }
    for (final sem in sems) {
      final isAct = sem.id == activeSem.id;
      semesters[sem.id] = sem.copyWith(isActive: isAct, isArchived: isAct ? false : sem.isArchived);
    }
    for (final c in payload.courses) { courses[c.id] = c; }
    for (final s in payload.slots) { slots[s.id] = s; }
    for (final ex in payload.exceptions) { exceptions[ex.id] = ex; }
    for (final a in payload.assessments) { assessments[a.id] = a; }
    for (final ov in payload.overrides) { overrides[ov.assessmentId] = ov; }
    for (final item in payload.checklistItems) { checklist[item.id] = item; }
    for (final key in payload.completedTopicKeys) { topics.add(key); }
    for (final ev in payload.customEvents) { events[ev.id] = ev; }
    kv['theme_mode'] = payload.themeMode.name;
    kv['quiet_hours_json'] = jsonEncode(payload.quietHours.toJson());
    kv['onboarding_done'] = '1';
  }
}
