import 'dart:convert';

import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../models/models.dart';
import 'course_ops_dao.dart';

/// SQLite DAO for `Course`, `ScheduleSlot`, and `ScheduleException` CRUD.
class CourseDao {
  const CourseDao(this._db);

  final Database _db;

  Future<List<Course>> loadCourses({String? semesterId}) async {
    final rows = semesterId == null
        ? await _db.query('courses', orderBy: 'id ASC')
        : await _db.query('courses', where: 'semester_id = ?', whereArgs: [semesterId], orderBy: 'id ASC');
    return rows.map((r) => Course.fromJson(jsonDecode(r['json'] as String) as Map<String, dynamic>)).toList();
  }

  Future<void> saveCourse(Course course) => _db.insert(
    'courses',
    {'id': course.id, 'semester_id': course.semesterId, 'json': jsonEncode(course.toJson())},
    conflictAlgorithm: ConflictAlgorithm.replace,
  );

  Future<void> saveCourses(List<Course> courses) async {
    if (courses.isEmpty) return;
    final batch = _db.batch();
    for (final c in courses) {
      batch.insert(
        'courses',
        {'id': c.id, 'semester_id': c.semesterId, 'json': jsonEncode(c.toJson())},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  Future<CourseDeletePreview> previewDeleteCourse(String courseId) =>
      buildCourseDeletePreview(_db, courseId);

  Future<CascadeOperationResult> deleteCourseCascade(
    String courseId, {
    bool suppressMoodleResync = false,
  }) => runCourseDeleteCascade(
    _db,
    courseId,
    suppressMoodleResync: suppressMoodleResync,
  );

  Future<CourseMergePreview> previewMergeCourses({
    required String primaryCourseId,
    required String duplicateCourseId,
  }) => buildCourseMergePreview(
    _db,
    primaryCourseId: primaryCourseId,
    duplicateCourseId: duplicateCourseId,
  );

  Future<Course> mergeCourses({
    required String primaryCourseId,
    required String duplicateCourseId,
  }) => runCourseMerge(
    _db,
    primaryCourseId: primaryCourseId,
    duplicateCourseId: duplicateCourseId,
  );

  Future<List<ScheduleSlot>> loadSlots({String? semesterId}) async {
    final rows = semesterId == null
        ? await _db.query('slots')
        : await _db.rawQuery(
            'SELECT s.json FROM slots s INNER JOIN courses c ON s.course_id = c.id WHERE c.semester_id = ?',
            [semesterId],
          );
    return rows.map((r) => ScheduleSlot.fromJson(jsonDecode(r['json'] as String) as Map<String, dynamic>)).toList();
  }

  Future<void> saveSlot(ScheduleSlot slot) => _db.insert(
    'slots',
    {'id': slot.id, 'course_id': slot.courseId, 'day_index': slot.dayIndex, 'json': jsonEncode(slot.toJson())},
    conflictAlgorithm: ConflictAlgorithm.replace,
  );

  Future<void> saveSlots(List<ScheduleSlot> slots) async {
    if (slots.isEmpty) return;
    final batch = _db.batch();
    for (final s in slots) {
      batch.insert(
        'slots',
        {'id': s.id, 'course_id': s.courseId, 'day_index': s.dayIndex, 'json': jsonEncode(s.toJson())},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  Future<void> replaceAllSlots(List<ScheduleSlot> slots, {String? semesterId}) async {
    await _db.transaction((txn) async {
      if (semesterId == null) {
        await txn.delete('schedule_exceptions');
        await txn.delete('slots');
      } else {
        await txn.rawDelete(
          'DELETE FROM schedule_exceptions WHERE slot_id IN '
          '(SELECT id FROM slots WHERE course_id IN (SELECT id FROM courses WHERE semester_id = ?))',
          [semesterId],
        );
        await txn.rawDelete(
          'DELETE FROM slots WHERE course_id IN (SELECT id FROM courses WHERE semester_id = ?)',
          [semesterId],
        );
      }
      if (slots.isNotEmpty) {
        final batch = txn.batch();
        for (final s in slots) {
          batch.insert(
            'slots',
            {'id': s.id, 'course_id': s.courseId, 'day_index': s.dayIndex, 'json': jsonEncode(s.toJson())},
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
        await batch.commit(noResult: true);
      }
    });
  }

  Future<void> deleteSlot(String id) => _db.transaction((txn) async {
    await txn.delete('schedule_exceptions', where: 'slot_id = ?', whereArgs: [id]);
    await txn.delete('slots', where: 'id = ?', whereArgs: [id]);
  });

  Future<List<ScheduleException>> loadScheduleExceptions({
    String? slotId,
    String? semesterId,
  }) async {
    final List<Map<String, Object?>> rows;
    if (semesterId != null) {
      final slotClause = slotId != null ? ' AND e.slot_id = ?' : '';
      rows = await _db.rawQuery(
        'SELECT e.json FROM schedule_exceptions e '
        'WHERE (e.slot_id IN (SELECT s.id FROM slots s INNER JOIN courses c ON s.course_id = c.id WHERE c.semester_id = ?) '
        "OR (e.kind = 'extraSession' AND ("
        "e.slot_id IN (SELECT 'extra:' || id FROM courses WHERE semester_id = ?) "
        'OR e.slot_id IN (SELECT id FROM courses WHERE semester_id = ?))))'
        '$slotClause',
        [semesterId, semesterId, semesterId, if (slotId != null) slotId],
      );
    } else if (slotId != null) {
      rows = await _db.query(
        'schedule_exceptions',
        where: 'slot_id = ?',
        whereArgs: [slotId],
      );
    } else {
      rows = await _db.query('schedule_exceptions');
    }
    return rows.map((r) => ScheduleException.fromJson(jsonDecode(r['json'] as String) as Map<String, dynamic>)).toList();
  }

  Future<void> saveScheduleException(ScheduleException ex) => _db.insert(
    'schedule_exceptions',
    {'id': ex.id, 'slot_id': ex.slotId, 'date_iso': ex.dateIso, 'kind': ex.kind.name, 'json': jsonEncode(ex.toJson())},
    conflictAlgorithm: ConflictAlgorithm.replace,
  );

  Future<void> deleteScheduleException(String id) =>
      _db.delete('schedule_exceptions', where: 'id = ?', whereArgs: [id]);
}
