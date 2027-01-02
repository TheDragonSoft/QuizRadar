import 'dart:convert';

import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../models/models.dart';

/// SQLite DAO for `Assessment`, `AssessmentEvidence`, `AssessmentOverride`,
/// `ChecklistItem`, `GradeItem`, `ForumPost`, and `CustomCalendarEvent`.
class AssessmentDao {
  const AssessmentDao(this._db);

  final Database _db;

  Future<List<Assessment>> loadAssessments({String? semesterId}) async {
    final rows = semesterId == null
        ? await _db.query('assessments')
        : await _db.query('assessments', where: 'semester_id = ?', whereArgs: [semesterId]);
    return rows.map((r) => Assessment.fromJson(_decodeRow(r))).toList();
  }

  static Map<String, dynamic> _decodeRow(Map<String, Object?> r) =>
      jsonDecode(r['json'] as String) as Map<String, dynamic>;

  Future<void> upsertAssessments(List<Assessment> list) async {
    if (list.isEmpty) return;
    final batch = _db.batch();
    for (final a in list) {
      batch.insert(
        'assessments',
        {
          'id': a.id,
          'semester_id': a.semesterId,
          'source': a.source.name,
          'course_id': a.courseId,
          'date_iso': a.dateIso,
          'json': jsonEncode(a.toJson()),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  Future<void> deleteAssessment(String id) => _db.transaction((txn) async {
    await txn.delete(
      'assessment_evidence',
      where: 'assessment_id = ?',
      whereArgs: [id],
    );
    await txn.delete(
      'assessment_overrides',
      where: 'assessment_id = ?',
      whereArgs: [id],
    );
    await txn.delete(
      'checklist_items',
      where: 'assessment_id = ?',
      whereArgs: [id],
    );
    await txn.delete('assessments', where: 'id = ?', whereArgs: [id]);
  });

  // --- Evidence ---
  Future<List<AssessmentEvidence>> loadEvidence({
    String? assessmentId,
    String? semesterId,
  }) async {
    final List<Map<String, Object?>> rows;
    if (semesterId != null && assessmentId != null) {
      rows = await _db.rawQuery(
        'SELECT e.json FROM assessment_evidence e '
        'INNER JOIN assessments a ON e.assessment_id = a.id '
        'WHERE e.assessment_id = ? AND a.semester_id = ?',
        [assessmentId, semesterId],
      );
    } else if (semesterId != null) {
      rows = await _db.rawQuery(
        'SELECT e.json FROM assessment_evidence e '
        'INNER JOIN assessments a ON e.assessment_id = a.id '
        'WHERE a.semester_id = ?',
        [semesterId],
      );
    } else if (assessmentId != null) {
      rows = await _db.query(
        'assessment_evidence',
        where: 'assessment_id = ?',
        whereArgs: [assessmentId],
      );
    } else {
      rows = await _db.query('assessment_evidence');
    }
    return rows.map((r) => AssessmentEvidence.fromJson(_decodeRow(r))).toList();
  }

  Future<void> upsertEvidence(List<AssessmentEvidence> items) async {
    if (items.isEmpty) return;
    final batch = _db.batch();
    for (final e in items) {
      batch.insert(
        'assessment_evidence',
        {
          'id': e.id,
          'assessment_id': e.assessmentId,
          'source': e.source.name,
          'observed_at_iso': e.observedAtIso,
          'is_conflicting': e.isConflicting ? 1 : 0,
          'json': jsonEncode(e.toJson()),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  // --- User Overrides ---
  Future<Map<String, AssessmentOverride>> loadOverrides({
    String? semesterId,
  }) async {
    final rows = semesterId == null
        ? await _db.query('assessment_overrides')
        : await _db.rawQuery(
            'SELECT o.assessment_id, o.json FROM assessment_overrides o '
            'INNER JOIN assessments a ON o.assessment_id = a.id '
            'WHERE a.semester_id = ?',
            [semesterId],
          );
    return {
      for (final r in rows)
        r['assessment_id'] as String: AssessmentOverride.fromJson(
          jsonDecode(r['json'] as String) as Map<String, dynamic>,
        ),
    };
  }

  Future<void> saveOverride(AssessmentOverride override) => _db.insert(
    'assessment_overrides',
    {
      'assessment_id': override.assessmentId,
      'updated_at_iso': override.updatedAtIso,
      'json': jsonEncode(override.toJson()),
    },
    conflictAlgorithm: ConflictAlgorithm.replace,
  );

  Future<void> deleteOverride(String assessmentId) => _db.delete(
    'assessment_overrides',
    where: 'assessment_id = ?',
    whereArgs: [assessmentId],
  );

  // --- Checklist Items ---
  Future<List<ChecklistItem>> loadChecklistItems({
    String? assessmentId,
    String? semesterId,
  }) async {
    final List<Map<String, Object?>> rows;
    if (semesterId != null && assessmentId != null) {
      rows = await _db.rawQuery(
        'SELECT ci.json FROM checklist_items ci '
        'LEFT JOIN assessments a ON ci.assessment_id = a.id '
        "WHERE ci.assessment_id = ? AND (ci.assessment_id = '' OR a.semester_id = ?) "
        'ORDER BY ci.sort_order ASC',
        [assessmentId, semesterId],
      );
    } else if (semesterId != null) {
      rows = await _db.rawQuery(
        'SELECT ci.json FROM checklist_items ci '
        'LEFT JOIN assessments a ON ci.assessment_id = a.id '
        "WHERE ci.assessment_id = '' OR a.semester_id = ? "
        'ORDER BY ci.sort_order ASC',
        [semesterId],
      );
    } else if (assessmentId != null) {
      rows = await _db.query(
        'checklist_items',
        where: 'assessment_id = ?',
        whereArgs: [assessmentId],
        orderBy: 'sort_order ASC',
      );
    } else {
      rows = await _db.query('checklist_items', orderBy: 'sort_order ASC');
    }
    return rows.map((r) => ChecklistItem.fromJson(_decodeRow(r))).toList();
  }

  Future<void> upsertChecklistItem(ChecklistItem item) => _db.insert(
    'checklist_items',
    {
      'id': item.id,
      'assessment_id': item.assessmentId,
      'topic_key': item.topicKey,
      'is_done': item.isDone ? 1 : 0,
      'sort_order': item.sortOrder,
      'json': jsonEncode(item.toJson()),
    },
    conflictAlgorithm: ConflictAlgorithm.replace,
  );

  Future<void> deleteChecklistItem(String id) =>
      _db.delete('checklist_items', where: 'id = ?', whereArgs: [id]);

  // --- Grade Items & Forum Posts ---
  Future<List<GradeItem>> loadGradeItems({String? semesterId}) async {
    final rows = semesterId == null
        ? await _db.query('grade_items')
        : await _db.rawQuery(
            'SELECT g.json FROM grade_items g INNER JOIN courses c ON g.course_id = c.id WHERE c.semester_id = ?',
            [semesterId],
          );
    return rows.map((r) => GradeItem.fromJson(_decodeRow(r))).toList();
  }

  Future<void> upsertGradeItems(List<GradeItem> items) async {
    if (items.isEmpty) return;
    final batch = _db.batch();
    for (final g in items) {
      batch.insert(
        'grade_items',
        {'id': g.id, 'course_id': g.courseId, 'json': jsonEncode(g.toJson())},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  Future<List<ForumPost>> loadForumPosts({String? semesterId}) async {
    final rows = semesterId == null
        ? await _db.query('forum_posts', orderBy: 'modified_epoch DESC')
        : await _db.rawQuery(
            'SELECT f.json FROM forum_posts f INNER JOIN courses c ON f.course_id = c.id WHERE c.semester_id = ? ORDER BY f.modified_epoch DESC',
            [semesterId],
          );
    return rows.map((r) => ForumPost.fromJson(_decodeRow(r))).toList();
  }

  Future<void> upsertForumPosts(List<ForumPost> posts) async {
    if (posts.isEmpty) return;
    final batch = _db.batch();
    for (final p in posts) {
      batch.insert(
        'forum_posts',
        {
          'id': p.id,
          'course_id': p.courseId,
          'modified_epoch': p.modifiedEpoch,
          'json': jsonEncode(p.toJson()),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  // --- Custom Calendar Events ---
  Future<List<CustomCalendarEvent>> loadCustomEvents() async {
    final rows = await _db.query('custom_events');
    return rows.map((r) => CustomCalendarEvent.fromJson(_decodeRow(r))).toList();
  }

  Future<void> saveCustomEvent(CustomCalendarEvent event) => _db.insert(
    'custom_events',
    {'id': event.id, 'json': jsonEncode(event.toJson())},
    conflictAlgorithm: ConflictAlgorithm.replace,
  );

  Future<void> deleteCustomEvent(String id) =>
      _db.delete('custom_events', where: 'id = ?', whereArgs: [id]);
}
