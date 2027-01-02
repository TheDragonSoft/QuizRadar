import 'dart:convert';

import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../models/models.dart';
import 'semester_cascade_ops.dart';

/// SQLite DAO for `Semester` CRUD, switching, archiving, and cascading deletes (`UC-01.3`–`01.7`).
class SemesterDao {
  const SemesterDao(this._db);

  final Database _db;

  Future<List<Semester>> loadSemesters() async {
    final rows = await _db.query('semesters', orderBy: 'created_at_iso ASC, id ASC');
    return rows
        .map((r) => Semester.fromJson(jsonDecode(r['json'] as String) as Map<String, dynamic>))
        .toList();
  }

  Future<void> saveSemester(Semester semester) async {
    final withTs = semester.createdAtIso == null
        ? semester.copyWith(createdAtIso: DateTime.now().toUtc().toIso8601String())
        : semester;
    await _db.insert('semesters', semesterToRow(withTs), conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> switchActiveSemester(String semesterId) async {
    await _db.transaction((txn) async {
      final rows = await txn.query('semesters');
      final targetRow = rows.where((r) => r['id'] == semesterId).toList();
      if (targetRow.isEmpty) {
        throw StateError('Semester not found: $semesterId');
      }
      final target = Semester.fromJson(
        jsonDecode(targetRow.first['json'] as String) as Map<String, dynamic>,
      );
      if (target.isArchived) {
        throw const ReadOnlyArchivedTermError();
      }
      final batch = txn.batch();
      for (final r in rows) {
        final sem = Semester.fromJson(jsonDecode(r['json'] as String) as Map<String, dynamic>);
        batch.update(
          'semesters',
          semesterToRow(sem.copyWith(isActive: sem.id == semesterId)),
          where: 'id = ?',
          whereArgs: [sem.id],
        );
      }
      await batch.commit(noResult: true);
    });
  }

  Future<SemesterArchivePreview> previewArchiveSemester(String semesterId) async {
    final sem = await requireSemesterRow(_db, semesterId);
    final cCount = sqlCount(await _db.rawQuery('SELECT COUNT(*) FROM courses WHERE semester_id = ?', [semesterId]));
    final aCount = sqlCount(await _db.rawQuery('SELECT COUNT(*) FROM assessments WHERE semester_id = ?', [semesterId]));
    return SemesterArchivePreview(
      semesterId: semesterId,
      semesterName: sem.name,
      courseCount: cCount,
      assessmentCount: aCount,
    );
  }

  Future<CascadeOperationResult> archiveSemester(String semesterId) {
    return _db.transaction((txn) async {
      final sem = await requireSemesterRow(txn, semesterId);
      String? replacementId;
      var keepActive = sem.isActive;
      if (sem.isActive) {
        final allRows = await txn.query('semesters', orderBy: 'created_at_iso ASC, id ASC');
        final others = allRows
            .map((r) => Semester.fromJson(jsonDecode(r['json'] as String) as Map<String, dynamic>))
            .where((s) => s.id != semesterId && !s.isArchived)
            .toList();
        if (others.isNotEmpty) {
          keepActive = false;
          replacementId = others.first.id;
          await txn.update(
            'semesters',
            semesterToRow(others.first.copyWith(isActive: true)),
            where: 'id = ?',
            whereArgs: [others.first.id],
          );
        }
      }
      await txn.update(
        'semesters',
        semesterToRow(sem.copyWith(isArchived: true, isActive: keepActive)),
        where: 'id = ?',
        whereArgs: [semesterId],
      );
      final rows = await txn.query('assessments', where: 'semester_id = ?', whereArgs: [semesterId]);
      final affected = <String>[];
      final batch = txn.batch();
      for (final r in rows) {
        final a = Assessment.fromJson(jsonDecode(r['json'] as String) as Map<String, dynamic>);
        final st = a.effectiveLifecycleState;
        if (st == AssessmentLifecycleState.dismissed) continue;
        affected.add(a.id);
        final updated = a.copyWith(preArchiveState: st, lifecycleState: AssessmentLifecycleState.archived);
        batch.update('assessments', {'json': jsonEncode(updated.toJson())}, where: 'id = ?', whereArgs: [a.id]);
      }
      if (affected.isNotEmpty) {
        await batch.commit(noResult: true);
      }
      return CascadeOperationResult(
        affectedAssessmentIds: affected,
        replacementActiveSemesterId: replacementId,
      );
    });
  }

  Future<void> unarchiveSemester(String semesterId) async {
    await _db.transaction((txn) async {
      final sem = await requireSemesterRow(txn, semesterId);
      await txn.update('semesters', semesterToRow(sem.copyWith(isArchived: false)), where: 'id = ?', whereArgs: [semesterId]);
      final rows = await txn.query('assessments', where: 'semester_id = ?', whereArgs: [semesterId]);
      final batch = txn.batch();
      var pending = 0;
      for (final r in rows) {
        final a = Assessment.fromJson(jsonDecode(r['json'] as String) as Map<String, dynamic>);
        if (a.lifecycleState != AssessmentLifecycleState.archived) continue;
        final prev = a.preArchiveState ??
            (a.dateIso == null ? AssessmentLifecycleState.undated : AssessmentLifecycleState.scheduled);
        final restored = a.copyWith(lifecycleState: prev, clearPreArchiveState: true);
        batch.update('assessments', {'json': jsonEncode(restored.toJson())}, where: 'id = ?', whereArgs: [a.id]);
        pending++;
      }
      if (pending > 0) {
        await batch.commit(noResult: true);
      }
    });
  }

  Future<SemesterDeletePreview> previewDeleteSemester(String semesterId) =>
      buildSemesterDeletePreview(_db, semesterId);

  Future<CascadeOperationResult> deleteSemesterCascade(String semesterId) =>
      runSemesterDeleteCascade(_db, semesterId);
}
