import 'dart:convert';

import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../models/models.dart';
import '../plan/planner.dart';
import 'schema_v2.dart';

/// Lossless, idempotent v1 → v2 migration safe on Android API 26+ (SQLite 3.19).
/// Runs inside sqflite's single `onUpgrade` transaction (`UC-01.2`).
Future<void> migrateV1ToV2(Database db) async {
  await createTablesV2(db);

  await _addColumnIfMissing(
    db,
    table: 'courses',
    column: 'semester_id',
    ddl: "ALTER TABLE courses ADD COLUMN semester_id TEXT NOT NULL DEFAULT '$kDefaultSemesterId';",
  );
  await _addColumnIfMissing(
    db,
    table: 'assessments',
    column: 'semester_id',
    ddl: "ALTER TABLE assessments ADD COLUMN semester_id TEXT NOT NULL DEFAULT '$kDefaultSemesterId';",
  );
  await _addColumnIfMissing(
    db,
    table: 'slots',
    column: 'day_index',
    ddl: 'ALTER TABLE slots ADD COLUMN day_index INTEGER NOT NULL DEFAULT 0;',
  );

  // Backfill slots.day_index before creating idx_slots_course_day
  for (final r in await db.query('slots')) {
    final map = jsonDecode(r['json'] as String) as Map<String, dynamic>;
    final dayIndex = (map['dayIndex'] ?? map['day_index'] ?? 0) as int;
    await db.update('slots', {'day_index': dayIndex}, where: 'id = ?', whereArgs: [r['id']]);
  }

  await createIndexesV2(db);
  await ensureDefaultSemester(db);

  final courseRows = await db.query('courses');
  for (final r in courseRows) {
    final map = jsonDecode(r['json'] as String) as Map<String, dynamic>;
    map['semesterId'] ??= kDefaultSemesterId;
    await db.update(
      'courses',
      {'semester_id': map['semesterId'], 'json': jsonEncode(map)},
      where: 'id = ?',
      whereArgs: [r['id']],
    );
  }

  final nowIso = DateTime.now().toUtc().toIso8601String();
  final topicLookup = <String, ({String assessmentId, String text, int order})>{};
  final assessRows = await db.query('assessments');
  for (final r in assessRows) {
    final map = jsonDecode(r['json'] as String) as Map<String, dynamic>;
    map['semesterId'] ??= kDefaultSemesterId;
    var a = Assessment.fromJson(map);
    if (a.effectiveConfidence == ConfidenceTier.inferred &&
        (a.provenanceNote == null || a.provenanceNote!.trim().isEmpty)) {
      a = a.copyWith(
        provenanceNote: 'Estimated from earlier ${a.source.label} import',
      );
    }
    await db.update(
      'assessments',
      {'semester_id': a.semesterId, 'json': jsonEncode(a.toJson())},
      where: 'id = ?',
      whereArgs: [a.id],
    );

    final ev = AssessmentEvidence(
      id: 'ev_v1_${a.id}',
      assessmentId: a.id,
      source: a.source,
      extractedDateIso: a.dateIso,
      extractedTime: a.startTime,
      extractedRoom: a.room,
      sourceUrl: a.sourceUrl,
      snippet: a.sourceSnippet,
      observedAtIso: a.updatedAtIso ?? nowIso,
    );
    await db.insert(
      'assessment_evidence',
      {
        'id': ev.id,
        'assessment_id': ev.assessmentId,
        'source': ev.source.name,
        'observed_at_iso': ev.observedAtIso,
        'is_conflicting': 0,
        'json': jsonEncode(ev.toJson()),
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );

    for (var i = 0; i < a.topics.length; i++) {
      final t = a.topics[i];
      topicLookup[topicKeyFor(a.id, t)] = (assessmentId: a.id, text: t, order: i);
    }
  }

  for (final r in await db.query('completed_topics')) {
    final key = r['topic_key'] as String;
    final match = topicLookup[key];
    final item = ChecklistItem(
      id: 'ck_v1_$key',
      assessmentId: match?.assessmentId ?? '',
      topicKey: key,
      text: match?.text ?? '',
      isDone: true,
      sortOrder: match?.order ?? 0,
    );
    await db.insert(
      'checklist_items',
      {
        'id': item.id,
        'assessment_id': item.assessmentId,
        'topic_key': item.topicKey,
        'is_done': 1,
        'sort_order': item.sortOrder,
        'json': jsonEncode(item.toJson()),
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  await db.insert(
    'kv',
    {'k': 'upgradedFromV6', 'v': 'true'},
    conflictAlgorithm: ConflictAlgorithm.replace,
  );
  if (courseRows.isNotEmpty || assessRows.isNotEmpty) {
    await db.insert(
      'kv',
      {'k': 'onboarding_done', 'v': '1'},
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }
}

Future<void> _addColumnIfMissing(
  Database db, {
  required String table,
  required String column,
  required String ddl,
}) async {
  final info = await db.rawQuery('PRAGMA table_info($table);');
  if (!info.any((r) => (r['name'] as String?) == column)) {
    await db.execute(ddl);
  }
}
