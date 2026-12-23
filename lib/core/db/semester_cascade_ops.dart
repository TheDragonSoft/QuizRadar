import 'dart:convert';

import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../models/models.dart';

/// Shared SQLite row helpers used across DAOs.
int sqlCount(List<Map<String, Object?>> rows) {
  if (rows.isEmpty || rows.first.values.isEmpty) return 0;
  final v = rows.first.values.first;
  return v is int ? v : (v is num ? v.toInt() : 0);
}

Map<String, Object?> semesterToRow(Semester s) => {
  'id': s.id,
  'name': s.name,
  'start_date_iso': s.startDateIso,
  'end_date_iso': s.endDateIso,
  'week_a_anchor_iso': s.weekAAnchorIso,
  'is_active': s.isActive ? 1 : 0,
  'is_archived': s.isArchived ? 1 : 0,
  'created_at_iso': s.createdAtIso,
  'json': jsonEncode(s.toJson()),
};

Future<Semester> requireSemesterRow(DatabaseExecutor db, String id) async {
  final rows = await db.query('semesters', where: 'id = ?', whereArgs: [id]);
  if (rows.isEmpty) throw StateError('Semester not found: $id');
  return Semester.fromJson(jsonDecode(rows.first['json'] as String) as Map<String, dynamic>);
}

Future<SemesterDeletePreview> buildSemesterDeletePreview(
  Database db,
  String semesterId,
) async {
  final sem = await requireSemesterRow(db, semesterId);
  final cIds = (await db.query('courses', columns: ['id'], where: 'semester_id = ?', whereArgs: [semesterId]))
      .map((r) => r['id'] as String)
      .toList();
  final aCount = sqlCount(await db.rawQuery('SELECT COUNT(*) FROM assessments WHERE semester_id = ?', [semesterId]));
  if (cIds.isEmpty) {
    return SemesterDeletePreview(
      semesterId: semesterId,
      semesterName: sem.name,
      courseCount: 0,
      slotCount: 0,
      assessmentCount: aCount,
      gradeCount: 0,
      forumPostCount: 0,
    );
  }
  final ph = List.filled(cIds.length, '?').join(',');
  return SemesterDeletePreview(
    semesterId: semesterId,
    semesterName: sem.name,
    courseCount: cIds.length,
    slotCount: sqlCount(await db.rawQuery('SELECT COUNT(*) FROM slots WHERE course_id IN ($ph)', cIds)),
    assessmentCount: aCount,
    gradeCount: sqlCount(await db.rawQuery('SELECT COUNT(*) FROM grade_items WHERE course_id IN ($ph)', cIds)),
    forumPostCount: sqlCount(await db.rawQuery('SELECT COUNT(*) FROM forum_posts WHERE course_id IN ($ph)', cIds)),
  );
}

Future<CascadeOperationResult> runSemesterDeleteCascade(
  Database db,
  String semesterId,
) {
  return db.transaction((txn) async {
    final sem = await requireSemesterRow(txn, semesterId);
    final cIds = (await txn.query('courses', columns: ['id'], where: 'semester_id = ?', whereArgs: [semesterId]))
        .map((r) => r['id'] as String)
        .toList();
    final aIds = (await txn.query('assessments', columns: ['id'], where: 'semester_id = ?', whereArgs: [semesterId]))
        .map((r) => r['id'] as String)
        .toList();

    if (cIds.isNotEmpty) {
      final cPh = List.filled(cIds.length, '?').join(',');
      final sIds = (await txn.rawQuery('SELECT id FROM slots WHERE course_id IN ($cPh)', cIds))
          .map((r) => r['id'] as String)
          .toList();
      if (sIds.isNotEmpty) {
        final sPh = List.filled(sIds.length, '?').join(',');
        await txn.rawDelete('DELETE FROM schedule_exceptions WHERE slot_id IN ($sPh)', sIds);
      }
      await txn.rawDelete('DELETE FROM slots WHERE course_id IN ($cPh)', cIds);
      await txn.rawDelete('DELETE FROM grade_items WHERE course_id IN ($cPh)', cIds);
      await txn.rawDelete('DELETE FROM forum_posts WHERE course_id IN ($cPh)', cIds);
      final cSet = cIds.toSet();
      for (final r in await txn.query('change_events')) {
        if (cSet.contains((jsonDecode(r['json'] as String) as Map)['courseId'])) {
          await txn.delete('change_events', where: 'id = ?', whereArgs: [r['id']]);
        }
      }
      await txn.rawDelete('DELETE FROM courses WHERE id IN ($cPh)', cIds);
    }

    if (aIds.isNotEmpty) {
      final aPh = List.filled(aIds.length, '?').join(',');
      await txn.rawDelete('DELETE FROM assessment_evidence WHERE assessment_id IN ($aPh)', aIds);
      await txn.rawDelete('DELETE FROM assessment_overrides WHERE assessment_id IN ($aPh)', aIds);
      await txn.rawDelete('DELETE FROM checklist_items WHERE assessment_id IN ($aPh)', aIds);
      await txn.rawDelete('DELETE FROM assessments WHERE id IN ($aPh)', aIds);
    }

    await txn.delete('semesters', where: 'id = ?', whereArgs: [semesterId]);

    final remainingRows = await txn.query('semesters', orderBy: 'created_at_iso ASC, id ASC');
    String? replacementId;
    if (remainingRows.isEmpty) {
      final nowIso = DateTime.now().toUtc().toIso8601String();
      replacementId = 'sem_${DateTime.now().microsecondsSinceEpoch}';
      final fallback = Semester(
        id: replacementId,
        name: kDefaultSemesterName,
        isActive: true,
        createdAtIso: nowIso,
      );
      await txn.insert('semesters', semesterToRow(fallback));
    } else if (sem.isActive) {
      final remaining = remainingRows
          .map((r) => Semester.fromJson(jsonDecode(r['json'] as String) as Map<String, dynamic>))
          .toList();
      final pick = remaining.firstWhere((s) => !s.isArchived, orElse: () => remaining.first);
      replacementId = pick.id;
      await txn.update('semesters', semesterToRow(pick.copyWith(isActive: true)), where: 'id = ?', whereArgs: [pick.id]);
    }
    return CascadeOperationResult(
      affectedAssessmentIds: aIds,
      replacementActiveSemesterId: replacementId,
    );
  });
}
