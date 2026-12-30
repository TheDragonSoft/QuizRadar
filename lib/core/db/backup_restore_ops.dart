import 'dart:convert';

import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../backup/backup_payload.dart';
import '../models/models.dart';

/// Executes a full personal backup restore atomically inside a single SQLite
/// transaction (`UC-11.4`). In Replace mode, all personal tables are cleared
/// first so surviving semesters never retain stale rows and no orphan fallback
/// semester is created.
Future<void> applyBackupRestoreSqlite(
  Database db,
  BackupPayloadV2 payload, {
  required bool replace,
}) async {
  await db.transaction((txn) async {
    final semesters = payload.semesters.isNotEmpty
        ? payload.semesters
        : const [Semester(id: kDefaultSemesterId, name: kDefaultSemesterName, isActive: true)];
    final activeSem = semesters.firstWhere(
      (s) => s.isActive && !s.isArchived,
      orElse: () => semesters.firstWhere(
        (s) => !s.isArchived,
        orElse: () => semesters.first,
      ),
    );

    final otherRows = replace
        ? const <Map<String, Object?>>[]
        : await txn.query('semesters', where: 'id != ?', whereArgs: [activeSem.id]);

    final batch = txn.batch();
    if (replace) {
      for (final table in const [
        'completed_topics',
        'custom_events',
        'checklist_items',
        'assessment_overrides',
        'assessment_evidence',
        'assessments',
        'grade_items',
        'forum_posts',
        'change_events',
        'sync_runs',
        'schedule_exceptions',
        'slots',
        'courses',
        'semesters',
      ]) {
        batch.delete(table);
      }
    } else {
      for (final r in otherRows) {
        final existing = Semester.fromJson(jsonDecode(r['json'] as String) as Map<String, dynamic>);
        if (!existing.isActive && (r['is_active'] as int? ?? 0) == 0) continue;
        final deactivated = existing.copyWith(isActive: false);
        batch.update(
          'semesters',
          {'is_active': 0, 'json': jsonEncode(deactivated.toJson())},
          where: 'id = ?',
          whereArgs: [existing.id],
        );
      }
    }

    for (final sem in semesters) {
      final isAct = sem.id == activeSem.id;
      final normalized = sem.copyWith(
        isActive: isAct,
        isArchived: isAct ? false : sem.isArchived,
      );
      batch.insert(
        'semesters',
        {
          'id': normalized.id,
          'name': normalized.name,
          'start_date_iso': normalized.startDateIso,
          'end_date_iso': normalized.endDateIso,
          'week_a_anchor_iso': normalized.weekAAnchorIso,
          'is_active': isAct ? 1 : 0,
          'is_archived': normalized.isArchived ? 1 : 0,
          'created_at_iso': normalized.createdAtIso,
          'json': jsonEncode(normalized.toJson()),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    for (final c in payload.courses) {
      batch.insert(
        'courses',
        {'id': c.id, 'semester_id': c.semesterId, 'json': jsonEncode(c.toJson())},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    for (final s in payload.slots) {
      batch.insert(
        'slots',
        {'id': s.id, 'course_id': s.courseId, 'day_index': s.dayIndex, 'json': jsonEncode(s.toJson())},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    for (final ex in payload.exceptions) {
      batch.insert(
        'schedule_exceptions',
        {'id': ex.id, 'slot_id': ex.slotId, 'date_iso': ex.dateIso, 'kind': ex.kind.name, 'json': jsonEncode(ex.toJson())},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    for (final a in payload.assessments) {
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

    for (final ov in payload.overrides) {
      batch.insert(
        'assessment_overrides',
        {'assessment_id': ov.assessmentId, 'updated_at_iso': ov.updatedAtIso, 'json': jsonEncode(ov.toJson())},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    for (final item in payload.checklistItems) {
      batch.insert(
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
    }

    for (final key in payload.completedTopicKeys) {
      batch.insert(
        'completed_topics',
        {'topic_key': key},
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    }

    for (final ev in payload.customEvents) {
      batch.insert(
        'custom_events',
        {'id': ev.id, 'json': jsonEncode(ev.toJson())},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    for (final entry in {
      'theme_mode': payload.themeMode.name,
      'quiet_hours_json': jsonEncode(payload.quietHours.toJson()),
      'onboarding_done': '1',
    }.entries) {
      batch.insert(
        'kv',
        {'k': entry.key, 'v': entry.value},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    await batch.commit(noResult: true);
  });
}
