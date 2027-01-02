import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:quizradar/core/backup/backup_payload.dart';
import 'package:quizradar/core/db/app_store.dart';
import 'package:quizradar/core/db/local_store.dart';
import 'package:quizradar/core/db/schema_v2.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _kV3Indexes = [
  'idx_courses_semester',
  'idx_assessments_course',
  'idx_grade_items_course',
  'idx_forum_posts_course_mod',
  'idx_checklist_assessment_order',
  'idx_checklist_topic',
  'idx_checklist_done',
  'idx_changes_detected',
  'idx_changes_course',
];

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  Future<Directory> createTmpDir(String prefix) async {
    final dir = await Directory.systemTemp.createTemp(prefix);
    addTearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    return dir;
  }

  test('1. Disk DB configures WAL + performance PRAGMAs; inMemory stays MEMORY', () async {
    final dir = await createTmpDir('qr_pragma_');
    final dbPath = p.join(dir.path, 'disk.db');
    final store = await LocalStore.open(dbPathOverride: dbPath);
    try {
      await store.setConfig('k', 'v');
      final live = store.rawDatabase;
      expect(((await live.rawQuery('PRAGMA journal_mode;')).first.values.first as String).toLowerCase(), 'wal');
      expect((await live.rawQuery('PRAGMA user_version;')).first.values.first, 3);
      expect((await live.rawQuery('PRAGMA synchronous;')).first.values.first, 1);
      expect((await live.rawQuery('PRAGMA foreign_keys;')).first.values.first, 1);
      expect((await live.rawQuery('PRAGMA busy_timeout;')).first.values.first, 5000);
      expect((await live.rawQuery('PRAGMA temp_store;')).first.values.first, 2);
      expect((await live.rawQuery('PRAGMA cache_size;')).first.values.first, -16000);
    } finally {
      await store.close();
    }

    // Verify LocalStore.open() persisted WAL mode and schema v3 on disk across reopen.
    final raw = await databaseFactory.openDatabase(dbPath);
    try {
      expect(((await raw.rawQuery('PRAGMA journal_mode;')).first.values.first as String).toLowerCase(), 'wal');
      expect((await raw.rawQuery('PRAGMA user_version;')).first.values.first, 3);
    } finally {
      await raw.close();
    }

    // In-memory store opens cleanly without attempting WAL while applying session PRAGMAs.
    final mem = await LocalStore.open(inMemory: true);
    try {
      await mem.setConfig('ping', 'pong');
      expect(await mem.getConfig('ping'), 'pong');
      final memRaw = mem.rawDatabase;
      expect(((await memRaw.rawQuery('PRAGMA journal_mode;')).first.values.first as String).toLowerCase(), 'memory');
      expect((await memRaw.rawQuery('PRAGMA foreign_keys;')).first.values.first, 1);
      expect((await memRaw.rawQuery('PRAGMA synchronous;')).first.values.first, 1);
    } finally {
      await mem.close();
    }
  });

  test('2. Lossless v2 -> v3 and v1 -> v2 -> v3 migrations backfill change_events.course_id and indexes', () async {
    final dir = await createTmpDir('qr_mig_v3_');

    // (a) Synthetic v2 database without change_events.course_id or v3 indexes.
    final v2Path = p.join(dir.path, 'v2.db');
    final rawV2 = await databaseFactory.openDatabase(
      v2Path,
      options: OpenDatabaseOptions(
        version: 2,
        onCreate: (db, _) async {
          await createTablesV2(db);
          await db.execute('DROP TABLE change_events;');
          await db.execute(
            'CREATE TABLE change_events (id TEXT PRIMARY KEY, detected_at TEXT NOT NULL, seen INTEGER NOT NULL DEFAULT 0, json TEXT NOT NULL);',
          );
          await createIndexesV2(db);
          await ensureDefaultSemester(db);
          const ch1 = ChangeEvent(
            id: 'ch1',
            kind: ChangeKind.assignmentAdded,
            title: 'Quiz 1',
            summary: 'Added',
            courseId: 'CS101',
            detectedAtIso: '2026-09-10T10:00:00Z',
          );
          const ch2 = ChangeEvent(
            id: 'ch2',
            kind: ChangeKind.forumPost,
            title: 'Global notice',
            summary: 'System',
            detectedAtIso: '2026-09-11T10:00:00Z',
          );
          await db.insert('change_events', {
            'id': ch1.id,
            'detected_at': ch1.detectedAtIso,
            'seen': 0,
            'json': jsonEncode(ch1.toJson()),
          });
          await db.insert('change_events', {
            'id': ch2.id,
            'detected_at': ch2.detectedAtIso,
            'seen': 1,
            'json': jsonEncode(ch2.toJson()),
          });
        },
      ),
    );
    await rawV2.close();

    final upgraded = await LocalStore.open(dbPathOverride: v2Path);
    await upgraded.saveCourse(const Course(id: 'CS101', name: 'Intro CS'));
    expect((await upgraded.previewDeleteCourse('CS101')).changeEventCount, 1);
    await upgraded.deleteCourseCascade('CS101');
    final remaining = await upgraded.loadChangeEvents();
    expect(remaining.map((c) => c.id), ['ch2']);
    await upgraded.close();

    // (b) Frozen v6_baseline.db upgrades cleanly v1 -> v2 -> v3.
    final v6Path = p.join(dir.path, 'v6_copy.db');
    await File('test/fixtures/db/v6_baseline.db').copy(v6Path);
    final v6Store = await LocalStore.open(dbPathOverride: v6Path);
    expect(await v6Store.loadChangeEvents(), hasLength(2));
    await v6Store.close();

    final inspect = await databaseFactory.openDatabase(v6Path);
    try {
      expect((await inspect.rawQuery('PRAGMA user_version;')).first.values.first, 3);
      final idxRows = await inspect.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'index'",
      );
      final idxNames = idxRows.map((r) => r['name'] as String).toSet();
      for (final expected in _kV3Indexes) {
        expect(idxNames, contains(expected));
      }
      final cols = await inspect.rawQuery('PRAGMA table_info(change_events);');
      expect(cols.any((r) => r['name'] == 'course_id'), isTrue);
    } finally {
      await inspect.close();
    }
  });

  test('3. EXPLAIN QUERY PLAN verifies index usage on all v3 hot paths', () async {
    final dir = await createTmpDir('qr_eqp_');
    final dbPath = p.join(dir.path, 'eqp.db');
    final store = await LocalStore.open(dbPathOverride: dbPath);
    await store.close();

    final db = await databaseFactory.openDatabase(dbPath);
    try {
      Future<String> plan(String sql, List<Object?> args) async {
        final rows = await db.rawQuery('EXPLAIN QUERY PLAN $sql', args);
        return rows.map((r) => r['detail'] as String).join(' | ');
      }

      expect(
        await plan('SELECT * FROM courses WHERE semester_id = ?', ['sem_1']),
        contains('idx_courses_semester'),
      );
      expect(
        await plan('SELECT * FROM assessments WHERE course_id = ?', ['CS101']),
        contains('idx_assessments_course'),
      );
      expect(
        await plan('SELECT * FROM grade_items WHERE course_id = ?', ['CS101']),
        contains('idx_grade_items_course'),
      );
      expect(
        await plan(
          'SELECT * FROM forum_posts WHERE course_id = ? ORDER BY modified_epoch DESC',
          ['CS101'],
        ),
        contains('idx_forum_posts_course_mod'),
      );
      expect(
        await plan('SELECT * FROM change_events WHERE course_id = ?', ['CS101']),
        contains('idx_changes_course'),
      );
      expect(
        await plan(
          'SELECT * FROM checklist_items WHERE assessment_id = ? ORDER BY sort_order ASC',
          ['a1'],
        ),
        contains('idx_checklist_assessment_order'),
      );
    } finally {
      await db.close();
    }
  });

  test('4 & 5. Semester-scoped reads, getConfigs, and saveSlots parity on LocalStore & InMemoryStore', () async {
    final stores = <String, AppStore>{
      'LocalStore': await LocalStore.open(inMemory: true),
      'InMemoryStore': InMemoryStore(),
    };
    addTearDown(() async {
      for (final s in stores.values) {
        await s.close();
      }
    });

    for (final entry in stores.entries) {
      final db = entry.value;
      final label = entry.key;

      await db.saveSemester(const Semester(id: 'sem_1', name: 'Fall', isActive: true));
      await db.saveSemester(const Semester(id: 'sem_2', name: 'Spring'));
      await db.saveCourses(const [
        Course(id: 'C1', name: 'Algo', semesterId: 'sem_1'),
        Course(id: 'C2', name: 'OS', semesterId: 'sem_2'),
      ]);
      await db.saveSlots(const [
        ScheduleSlot(id: 's1', courseId: 'C1', dayIndex: 0, startTime: '09:00', endTime: '10:00'),
        ScheduleSlot(id: 's2', courseId: 'C2', dayIndex: 1, startTime: '11:00', endTime: '12:00'),
      ]);
      expect((await db.loadSlots(semesterId: 'sem_1')).map((s) => s.id), ['s1'], reason: label);
      expect((await db.loadSlots(semesterId: 'sem_2')).map((s) => s.id), ['s2'], reason: label);

      await db.saveScheduleException(const ScheduleException(
        id: 'ex1', slotId: 's1', dateIso: '2026-10-01', kind: ScheduleExceptionKind.cancelled,
      ));
      await db.saveScheduleException(const ScheduleException(
        id: 'ex2', slotId: 'extra:C1', dateIso: '2026-10-02', kind: ScheduleExceptionKind.extraSession,
      ));
      await db.saveScheduleException(const ScheduleException(
        id: 'ex3', slotId: 's2', dateIso: '2026-10-03', kind: ScheduleExceptionKind.cancelled,
      ));
      await db.saveScheduleException(const ScheduleException(
        id: 'ex4', slotId: 'extra:C2', dateIso: '2026-10-04', kind: ScheduleExceptionKind.extraSession,
      ));

      final exSem1 = (await db.loadScheduleExceptions(semesterId: 'sem_1')).map((e) => e.id).toSet();
      expect(exSem1, {'ex1', 'ex2'}, reason: label);
      final exSem2 = (await db.loadScheduleExceptions(semesterId: 'sem_2')).map((e) => e.id).toSet();
      expect(exSem2, {'ex3', 'ex4'}, reason: label);

      await db.upsertAssessments(const [
        Assessment(id: 'a1', semesterId: 'sem_1', courseId: 'C1', title: 'Q1', type: AssessmentType.classQuiz, source: AssessmentSource.manual),
        Assessment(id: 'a2', semesterId: 'sem_2', courseId: 'C2', title: 'Q2', type: AssessmentType.classQuiz, source: AssessmentSource.manual),
      ]);
      await db.upsertEvidence(const [
        AssessmentEvidence(id: 'ev1', assessmentId: 'a1', source: AssessmentSource.manual, observedAtIso: '2026-10-01T00:00:00Z'),
        AssessmentEvidence(id: 'ev2', assessmentId: 'a2', source: AssessmentSource.manual, observedAtIso: '2026-10-01T00:00:00Z'),
      ]);
      await db.saveOverride(const AssessmentOverride(assessmentId: 'a1', userNotes: 'n1', updatedAtIso: '2026-10-01T00:00:00Z'));
      await db.saveOverride(const AssessmentOverride(assessmentId: 'a2', userNotes: 'n2', updatedAtIso: '2026-10-01T00:00:00Z'));
      await db.upsertChecklistItem(const ChecklistItem(id: 'ck1', assessmentId: 'a1', topicKey: 't1', text: 'T1', sortOrder: 1));
      await db.upsertChecklistItem(const ChecklistItem(id: 'ck2', assessmentId: 'a2', topicKey: 't2', text: 'T2', sortOrder: 2));
      await db.upsertChecklistItem(const ChecklistItem(id: 'ckg', assessmentId: '', topicKey: 'tg', text: 'Global', sortOrder: 0));

      expect((await db.loadEvidence(semesterId: 'sem_1')).map((e) => e.id), ['ev1'], reason: label);
      expect((await db.loadOverrides(semesterId: 'sem_1')).keys, ['a1'], reason: label);
      expect((await db.loadChecklistItems(semesterId: 'sem_1')).map((c) => c.id), ['ckg', 'ck1'], reason: label);
      expect((await db.loadChecklistItems(semesterId: 'sem_2')).map((c) => c.id), ['ckg', 'ck2'], reason: label);

      await db.setConfig('alpha', '1');
      await db.setConfig('beta', '2');
      expect(await db.getConfigs(const ['alpha', 'beta', 'missing', 'alpha']), {'alpha': '1', 'beta': '2'}, reason: label);
      expect(await db.getConfigs(const []), isEmpty, reason: label);
    }
  });

  test('6. Benchmark: 500-item WAL batched restore & bulk writes vs unbatched DELETE/FULL baseline', () async {
    final dir = await createTmpDir('qr_bench_');
    const itemCount = 500;
    final payload = BackupPayloadV2(
      updatedAtIso: '2026-10-01T00:00:00Z',
      semesters: const [Semester(id: 'sem_1', name: 'Fall 2026', isActive: true)],
      courses: const [Course(id: 'CS101', name: 'Systems', semesterId: 'sem_1')],
      slots: const [],
      assessments: [
        for (var i = 0; i < itemCount; i++)
          Assessment(
            id: 'a_$i',
            semesterId: 'sem_1',
            courseId: 'CS101',
            title: 'Assessment $i',
            type: AssessmentType.assignment,
            source: AssessmentSource.moodle,
            dateIso: '2026-11-01',
          ),
      ],
    );

    // Baseline: default DELETE + synchronous=FULL with per-row inserts outside a batch.
    final baseDb = await databaseFactory.openDatabase(
      p.join(dir.path, 'baseline.db'),
      options: OpenDatabaseOptions(
        version: kSchemaVersion,
        onConfigure: (db) async {
          await db.rawQuery('PRAGMA journal_mode = DELETE;');
          await db.rawQuery('PRAGMA synchronous = FULL;');
        },
        onCreate: (db, _) async => createSchemaV2(db),
      ),
    );
    final baseSw = Stopwatch()..start();
    for (final a in payload.assessments) {
      await baseDb.insert(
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
    baseSw.stop();
    await baseDb.close();

    // Optimized: WAL + synchronous=NORMAL + batched atomic restore.
    final optStore = await LocalStore.open(dbPathOverride: p.join(dir.path, 'optimized.db'));
    final optSw = Stopwatch()..start();
    await optStore.applyBackupRestoreAtomic(payload, replace: true);
    optSw.stop();
    expect(await optStore.loadAssessments(semesterId: 'sem_1'), hasLength(itemCount));
    await optStore.close();

    // ignore: avoid_print
    print(
      '[SQLite Perf Benchmark] 500-item write: baseline(DELETE+FULL+unbatched)=${baseSw.elapsedMilliseconds}ms '
      'vs optimized(WAL+NORMAL+batched)=${optSw.elapsedMilliseconds}ms '
      '(speedup=${(baseSw.elapsedMicroseconds / (optSw.elapsedMicroseconds == 0 ? 1 : optSw.elapsedMicroseconds)).toStringAsFixed(1)}x)',
    );
    expect(optSw.elapsedMilliseconds, lessThan(baseSw.elapsedMilliseconds));
  });
}
