import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../models/models.dart';

export 'migration_v1_to_v2.dart';
export 'migration_v2_to_v3.dart';

const int kSchemaVersion = 3;

/// Peeks SQLite header `user_version` (bytes 60..63, big-endian) before opening
/// the DB. If an existing v1 disk database is detected and no backup exists yet,
/// atomically copies `quizradar_v6.db` → `quizradar_v6.bak.db` (`UC-01.2`).
Future<void> backupV1DatabaseIfNeeded(String dbPath) async {
  final file = File(dbPath);
  if (!await file.exists()) return;
  if (await file.length() < 100) return;

  final raf = await file.open();
  try {
    await raf.setPosition(60);
    final bytes = await raf.read(4);
    if (bytes.length < 4) return;
    final userVersion =
        (bytes[0] << 24) | (bytes[1] << 16) | (bytes[2] << 8) | bytes[3];
    if (userVersion != 1) return;
  } finally {
    await raf.close();
  }

  final bakPath = p.join(p.dirname(dbPath), 'quizradar_v6.bak.db');
  if (!await File(bakPath).exists()) {
    final tmpPath = '$bakPath.tmp';
    final tmpFile = await file.copy(tmpPath);
    await tmpFile.rename(bakPath);
  }
}

/// Fresh v3 schema creation (used on brand-new installations and in-memory tests).
Future<void> createSchemaV2(Database db) async {
  await createTablesV2(db);
  await createIndexesV2(db);
  await createIndexesV3(db);
  await ensureDefaultSemester(db);
}

Future<void> createTablesV2(DatabaseExecutor db) async {
  await db.execute('CREATE TABLE IF NOT EXISTS kv (k TEXT PRIMARY KEY, v TEXT NOT NULL);');
  await db.execute('''
    CREATE TABLE IF NOT EXISTS semesters (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      start_date_iso TEXT,
      end_date_iso TEXT,
      week_a_anchor_iso TEXT,
      is_active INTEGER NOT NULL DEFAULT 0,
      is_archived INTEGER NOT NULL DEFAULT 0,
      created_at_iso TEXT,
      json TEXT NOT NULL
    );
  ''');
  await db.execute('''
    CREATE TABLE IF NOT EXISTS courses (
      id TEXT PRIMARY KEY,
      semester_id TEXT NOT NULL DEFAULT '$kDefaultSemesterId',
      json TEXT NOT NULL
    );
  ''');
  await db.execute('''
    CREATE TABLE IF NOT EXISTS slots (
      id TEXT PRIMARY KEY,
      course_id TEXT NOT NULL,
      day_index INTEGER NOT NULL DEFAULT 0,
      json TEXT NOT NULL
    );
  ''');
  await db.execute('''
    CREATE TABLE IF NOT EXISTS schedule_exceptions (
      id TEXT PRIMARY KEY,
      slot_id TEXT NOT NULL,
      date_iso TEXT NOT NULL,
      kind TEXT NOT NULL,
      json TEXT NOT NULL
    );
  ''');
  await db.execute('''
    CREATE TABLE IF NOT EXISTS assessments (
      id TEXT PRIMARY KEY,
      semester_id TEXT NOT NULL DEFAULT '$kDefaultSemesterId',
      source TEXT NOT NULL,
      course_id TEXT,
      date_iso TEXT,
      json TEXT NOT NULL
    );
  ''');
  await db.execute('''
    CREATE TABLE IF NOT EXISTS assessment_evidence (
      id TEXT PRIMARY KEY,
      assessment_id TEXT NOT NULL,
      source TEXT NOT NULL,
      observed_at_iso TEXT NOT NULL,
      is_conflicting INTEGER NOT NULL DEFAULT 0,
      json TEXT NOT NULL
    );
  ''');
  await db.execute('''
    CREATE TABLE IF NOT EXISTS assessment_overrides (
      assessment_id TEXT PRIMARY KEY,
      updated_at_iso TEXT NOT NULL,
      json TEXT NOT NULL
    );
  ''');
  await db.execute('''
    CREATE TABLE IF NOT EXISTS checklist_items (
      id TEXT PRIMARY KEY,
      assessment_id TEXT NOT NULL,
      topic_key TEXT NOT NULL,
      is_done INTEGER NOT NULL DEFAULT 0,
      sort_order INTEGER NOT NULL DEFAULT 0,
      json TEXT NOT NULL
    );
  ''');
  await db.execute('CREATE TABLE IF NOT EXISTS grade_items (id TEXT PRIMARY KEY, course_id TEXT NOT NULL, json TEXT NOT NULL);');
  await db.execute('CREATE TABLE IF NOT EXISTS forum_posts (id TEXT PRIMARY KEY, course_id TEXT NOT NULL, modified_epoch INTEGER NOT NULL, json TEXT NOT NULL);');
  await db.execute('CREATE TABLE IF NOT EXISTS change_events (id TEXT PRIMARY KEY, detected_at TEXT NOT NULL, seen INTEGER NOT NULL DEFAULT 0, course_id TEXT, json TEXT NOT NULL);');
  await db.execute('CREATE TABLE IF NOT EXISTS sync_runs (id TEXT PRIMARY KEY, source TEXT NOT NULL, status TEXT NOT NULL, started_at_iso TEXT NOT NULL, json TEXT NOT NULL);');
  await db.execute('CREATE TABLE IF NOT EXISTS completed_topics (topic_key TEXT PRIMARY KEY);');
  await db.execute('CREATE TABLE IF NOT EXISTS custom_events (id TEXT PRIMARY KEY, json TEXT NOT NULL);');
}

Future<void> createIndexesV2(DatabaseExecutor db) async {
  await db.execute('CREATE INDEX IF NOT EXISTS idx_assessments_semester_date ON assessments(semester_id, date_iso);');
  await db.execute('CREATE INDEX IF NOT EXISTS idx_evidence_assessment ON assessment_evidence(assessment_id);');
  await db.execute('CREATE INDEX IF NOT EXISTS idx_slots_course_day ON slots(course_id, day_index);');
  await db.execute('CREATE INDEX IF NOT EXISTS idx_exceptions_slot_date ON schedule_exceptions(slot_id, date_iso);');
  await db.execute('CREATE INDEX IF NOT EXISTS idx_changes_seen_detected ON change_events(seen, detected_at DESC);');
  await db.execute('CREATE INDEX IF NOT EXISTS idx_sync_runs_source_started ON sync_runs(source, started_at_iso DESC);');
}

Future<void> createIndexesV3(DatabaseExecutor db) async {
  await db.execute('CREATE INDEX IF NOT EXISTS idx_courses_semester ON courses(semester_id);');
  await db.execute('CREATE INDEX IF NOT EXISTS idx_assessments_course ON assessments(course_id);');
  await db.execute('CREATE INDEX IF NOT EXISTS idx_grade_items_course ON grade_items(course_id);');
  await db.execute('CREATE INDEX IF NOT EXISTS idx_forum_posts_course_mod ON forum_posts(course_id, modified_epoch DESC);');
  await db.execute('CREATE INDEX IF NOT EXISTS idx_checklist_assessment_order ON checklist_items(assessment_id, sort_order);');
  await db.execute('CREATE INDEX IF NOT EXISTS idx_checklist_topic ON checklist_items(topic_key);');
  await db.execute('CREATE INDEX IF NOT EXISTS idx_checklist_done ON checklist_items(is_done);');
  await db.execute('CREATE INDEX IF NOT EXISTS idx_changes_detected ON change_events(detected_at DESC);');
  await db.execute('CREATE INDEX IF NOT EXISTS idx_changes_course ON change_events(course_id);');
}

Future<void> ensureDefaultSemester(DatabaseExecutor db) async {
  final existing = await db.query('semesters', limit: 1);
  if (existing.isNotEmpty) return;

  final kvSem = await db.query('kv', where: 'k = ?', whereArgs: ['semester']);
  final rawName = kvSem.isNotEmpty ? (kvSem.first['v'] as String).trim() : '';
  final semName = rawName.isNotEmpty ? rawName : kDefaultSemesterName;
  final nowIso = DateTime.now().toUtc().toIso8601String();
  final sem = Semester(
    id: kDefaultSemesterId,
    name: semName,
    isActive: true,
    createdAtIso: nowIso,
  );
  await db.insert(
    'semesters',
    {
      'id': sem.id,
      'name': sem.name,
      'start_date_iso': sem.startDateIso,
      'end_date_iso': sem.endDateIso,
      'week_a_anchor_iso': sem.weekAAnchorIso,
      'is_active': 1,
      'is_archived': 0,
      'created_at_iso': nowIso,
      'json': jsonEncode(sem.toJson()),
    },
    conflictAlgorithm: ConflictAlgorithm.ignore,
  );
}
