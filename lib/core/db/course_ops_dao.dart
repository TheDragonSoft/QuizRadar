import 'dart:convert';

import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../models/models.dart';
import 'semester_cascade_ops.dart';

/// Atomic course cascade delete (`UC-02.3`) and course merge (`UC-02.4`) SQLite ops.
Future<CourseDeletePreview> buildCourseDeletePreview(
  Database db,
  String courseId,
) async {
  final course = await _requireCourse(db, courseId);
  final sIds = (await db.query('slots', columns: ['id'], where: 'course_id = ?', whereArgs: [courseId]))
      .map((r) => r['id'] as String)
      .toList();
  var exCount = 0;
  if (sIds.isNotEmpty) {
    final ph = List.filled(sIds.length, '?').join(',');
    exCount = sqlCount(await db.rawQuery('SELECT COUNT(*) FROM schedule_exceptions WHERE slot_id IN ($ph)', sIds));
  }
  final changes = await db.query('change_events');
  final chCount = changes.where((r) => (jsonDecode(r['json'] as String) as Map)['courseId'] == courseId).length;
  return CourseDeletePreview(
    course: course,
    slotCount: sIds.length,
    exceptionCount: exCount,
    assessmentCount: sqlCount(await db.rawQuery('SELECT COUNT(*) FROM assessments WHERE course_id = ?', [courseId])),
    gradeCount: sqlCount(await db.rawQuery('SELECT COUNT(*) FROM grade_items WHERE course_id = ?', [courseId])),
    forumPostCount: sqlCount(await db.rawQuery('SELECT COUNT(*) FROM forum_posts WHERE course_id = ?', [courseId])),
    changeEventCount: chCount,
  );
}

Future<CascadeOperationResult> runCourseDeleteCascade(
  Database db,
  String courseId, {
  bool suppressMoodleResync = false,
}) {
  return db.transaction((txn) async {
    final cRows = await txn.query('courses', where: 'id = ?', whereArgs: [courseId]);
    final course = cRows.isEmpty ? null : Course.fromJson(jsonDecode(cRows.first['json'] as String) as Map<String, dynamic>);

    final sIds = (await txn.query('slots', columns: ['id'], where: 'course_id = ?', whereArgs: [courseId]))
        .map((r) => r['id'] as String)
        .toList();
    if (sIds.isNotEmpty) {
      final ph = List.filled(sIds.length, '?').join(',');
      await txn.rawDelete('DELETE FROM schedule_exceptions WHERE slot_id IN ($ph)', sIds);
    }

    final aIds = (await txn.query('assessments', columns: ['id'], where: 'course_id = ?', whereArgs: [courseId]))
        .map((r) => r['id'] as String)
        .toList();
    if (aIds.isNotEmpty) {
      final ph = List.filled(aIds.length, '?').join(',');
      await txn.rawDelete('DELETE FROM assessment_evidence WHERE assessment_id IN ($ph)', aIds);
      await txn.rawDelete('DELETE FROM assessment_overrides WHERE assessment_id IN ($ph)', aIds);
      await txn.rawDelete('DELETE FROM checklist_items WHERE assessment_id IN ($ph)', aIds);
      await txn.rawDelete('DELETE FROM assessments WHERE id IN ($ph)', aIds);
    }

    await txn.delete('slots', where: 'course_id = ?', whereArgs: [courseId]);
    await txn.delete('grade_items', where: 'course_id = ?', whereArgs: [courseId]);
    await txn.delete('forum_posts', where: 'course_id = ?', whereArgs: [courseId]);
    for (final r in await txn.query('change_events')) {
      if ((jsonDecode(r['json'] as String) as Map)['courseId'] == courseId) {
        await txn.delete('change_events', where: 'id = ?', whereArgs: [r['id']]);
      }
    }
    await txn.delete('courses', where: 'id = ?', whereArgs: [courseId]);

    if (suppressMoodleResync && course?.moodleId != null) {
      final kv = await txn.query('kv', where: 'k = ?', whereArgs: ['ignored_moodle_courses']);
      final ids = kv.isEmpty
          ? <int>{}
          : (jsonDecode(kv.first['v'] as String) as List).map((e) => (e as num).toInt()).toSet();
      ids.add(course!.moodleId!);
      await txn.insert(
        'kv',
        {'k': 'ignored_moodle_courses', 'v': jsonEncode(ids.toList()..sort())},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    return CascadeOperationResult(affectedAssessmentIds: aIds);
  });
}

Future<CourseMergePreview> buildCourseMergePreview(
  Database db, {
  required String primaryCourseId,
  required String duplicateCourseId,
}) async {
  if (primaryCourseId == duplicateCourseId) {
    throw ArgumentError('Cannot merge a course with itself.');
  }
  final p = await _requireCourse(db, primaryCourseId);
  final d = await _requireCourse(db, duplicateCourseId);
  if (p.semesterId != d.semesterId) {
    throw StateError('Cannot merge courses from different semesters.');
  }
  final pSlots = await _slotsFor(db, p.id);
  final dSlots = await _slotsFor(db, d.id);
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
    assessmentCount: sqlCount(await db.rawQuery('SELECT COUNT(*) FROM assessments WHERE course_id IN (?, ?)', [p.id, d.id])),
    gradeCount: sqlCount(await db.rawQuery('SELECT COUNT(*) FROM grade_items WHERE course_id IN (?, ?)', [p.id, d.id])),
    forumPostCount: sqlCount(await db.rawQuery('SELECT COUNT(*) FROM forum_posts WHERE course_id IN (?, ?)', [p.id, d.id])),
  );
}

Future<Course> runCourseMerge(
  Database db, {
  required String primaryCourseId,
  required String duplicateCourseId,
}) async {
  if (primaryCourseId == duplicateCourseId) {
    throw ArgumentError('Cannot merge a course with itself.');
  }
  return db.transaction((txn) async {
    final p = await _requireCourse(txn, primaryCourseId);
    final d = await _requireCourse(txn, duplicateCourseId);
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
    await txn.update('courses', {'semester_id': merged.semesterId, 'json': jsonEncode(merged.toJson())}, where: 'id = ?', whereArgs: [p.id]);

    final pSlots = await _slotsFor(txn, p.id);
    final dSlots = await _slotsFor(txn, d.id);
    final sigToSurvivingId = {for (final s in pSlots) s.dedupeSignature: s.id};
    for (final s in dSlots) {
      final survivingId = sigToSurvivingId[s.dedupeSignature];
      if (survivingId != null) {
        for (final r in await txn.query('schedule_exceptions', where: 'slot_id = ?', whereArgs: [s.id])) {
          final ex = ScheduleException.fromJson(jsonDecode(r['json'] as String) as Map<String, dynamic>);
          final reparented = ex.copyWith(slotId: survivingId);
          await txn.update('schedule_exceptions', {'slot_id': survivingId, 'json': jsonEncode(reparented.toJson())}, where: 'id = ?', whereArgs: [ex.id]);
        }
        await txn.delete('slots', where: 'id = ?', whereArgs: [s.id]);
      } else {
        sigToSurvivingId[s.dedupeSignature] = s.id;
        final moved = s.copyWith(courseId: p.id);
        await txn.update('slots', {'course_id': p.id, 'day_index': moved.dayIndex, 'json': jsonEncode(moved.toJson())}, where: 'id = ?', whereArgs: [s.id]);
      }
    }

    for (final r in await txn.query('assessments', where: 'course_id = ?', whereArgs: [d.id])) {
      final a = Assessment.fromJson(jsonDecode(r['json'] as String) as Map<String, dynamic>).copyWith(courseId: p.id, courseName: merged.displayName);
      await txn.update('assessments', {'course_id': p.id, 'json': jsonEncode(a.toJson())}, where: 'id = ?', whereArgs: [a.id]);
    }
    for (final r in await txn.query('grade_items', where: 'course_id = ?', whereArgs: [d.id])) {
      final g = GradeItem.fromJson(jsonDecode(r['json'] as String) as Map<String, dynamic>).copyWith(courseId: p.id);
      await txn.update('grade_items', {'course_id': p.id, 'json': jsonEncode(g.toJson())}, where: 'id = ?', whereArgs: [g.id]);
    }
    for (final r in await txn.query('forum_posts', where: 'course_id = ?', whereArgs: [d.id])) {
      final f = ForumPost.fromJson(jsonDecode(r['json'] as String) as Map<String, dynamic>).copyWith(courseId: p.id);
      await txn.update('forum_posts', {'course_id': p.id, 'json': jsonEncode(f.toJson())}, where: 'id = ?', whereArgs: [f.id]);
    }
    for (final r in await txn.query('change_events')) {
      final ch = ChangeEvent.fromJson(jsonDecode(r['json'] as String) as Map<String, dynamic>, seenOverride: (r['seen'] as int) == 1);
      if (ch.courseId == d.id) {
        await txn.update('change_events', {'json': jsonEncode(ch.copyWith(courseId: p.id).toJson())}, where: 'id = ?', whereArgs: [ch.id]);
      }
    }
    await txn.delete('courses', where: 'id = ?', whereArgs: [d.id]);
    return merged;
  });
}

List<String> combineCourseAliases(Course p, Course d) {
  final out = <String>[];
  final seen = <String>{Course.normalizeCourseCode(p.id)};
  void add(String v) {
    final t = v.trim();
    if (t.isNotEmpty && seen.add(Course.normalizeCourseCode(t))) out.add(t);
  }
  for (final a in p.aliases) { add(a); }
  for (final a in d.aliases) { add(a); }
  if (d.hasDisplayableCode) add(d.id);
  if (d.name.trim().toLowerCase() != p.name.trim().toLowerCase()) add(d.name);
  return out;
}

Future<Course> _requireCourse(DatabaseExecutor db, String id) async {
  final rows = await db.query('courses', where: 'id = ?', whereArgs: [id]);
  if (rows.isEmpty) throw StateError('Course not found: $id');
  return Course.fromJson(jsonDecode(rows.first['json'] as String) as Map<String, dynamic>);
}

Future<List<ScheduleSlot>> _slotsFor(DatabaseExecutor db, String courseId) async {
  final rows = await db.query('slots', where: 'course_id = ?', whereArgs: [courseId]);
  return rows.map((r) => ScheduleSlot.fromJson(jsonDecode(r['json'] as String) as Map<String, dynamic>)).toList();
}
