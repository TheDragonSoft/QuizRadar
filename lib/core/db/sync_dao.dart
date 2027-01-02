import 'dart:convert';

import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../models/models.dart';

/// SQLite DAO for `kv` config, `ChangeEvent`, `SyncRun` diagnostics,
/// `ignored_moodle_courses`, and backwards-compatible `completed_topics`.
class SyncDao {
  const SyncDao(this._db);

  final Database _db;
  static const int _maxRunsPerSource = 50;

  // --- Key-Value Config ---
  Future<String?> getConfig(String key) async {
    final rows = await _db.query('kv', where: 'k = ?', whereArgs: [key]);
    return rows.isEmpty ? null : rows.first['v'] as String;
  }

  Future<Map<String, String>> getConfigs(List<String> keys) async {
    final unique = keys.toSet().toList();
    if (unique.isEmpty) return const {};
    final out = <String, String>{};
    const chunkSize = 500;
    for (var i = 0; i < unique.length; i += chunkSize) {
      final chunk = unique.sublist(
        i,
        i + chunkSize > unique.length ? unique.length : i + chunkSize,
      );
      final ph = List.filled(chunk.length, '?').join(',');
      final rows = await _db.rawQuery(
        'SELECT k, v FROM kv WHERE k IN ($ph)',
        chunk,
      );
      for (final r in rows) {
        out[r['k'] as String] = r['v'] as String;
      }
    }
    return out;
  }

  Future<void> setConfig(String key, String value) => _db.insert(
    'kv',
    {'k': key, 'v': value},
    conflictAlgorithm: ConflictAlgorithm.replace,
  );

  Future<void> deleteConfig(String key) =>
      _db.delete('kv', where: 'k = ?', whereArgs: [key]);

  // --- Change Events ---
  Future<List<ChangeEvent>> loadChangeEvents({int limit = 60}) async {
    final rows = await _db.query(
      'change_events',
      orderBy: 'detected_at DESC',
      limit: limit,
    );
    return rows.map((r) {
      final map = jsonDecode(r['json'] as String) as Map<String, dynamic>;
      return ChangeEvent.fromJson(map, seenOverride: (r['seen'] as int) == 1);
    }).toList();
  }

  Future<void> addChangeEvents(List<ChangeEvent> events) async {
    if (events.isEmpty) return;
    final batch = _db.batch();
    for (final e in events) {
      batch.insert(
        'change_events',
        {
          'id': e.id,
          'detected_at': e.detectedAtIso,
          'seen': e.seen ? 1 : 0,
          'course_id': e.courseId,
          'json': jsonEncode(e.toJson()),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  Future<void> markAllChangesSeen() =>
      _db.update('change_events', {'seen': 1});

  Future<void> markChangeSeen(String id) => _db.update(
    'change_events',
    {'seen': 1},
    where: 'id = ?',
    whereArgs: [id],
  );

  // --- Sync Runs (bounded retention per source) ---
  Future<List<SyncRun>> loadSyncRuns({String? source, int limit = 50}) async {
    final rows = source == null
        ? await _db.query(
            'sync_runs',
            orderBy: 'started_at_iso DESC',
            limit: limit,
          )
        : await _db.query(
            'sync_runs',
            where: 'source = ?',
            whereArgs: [source],
            orderBy: 'started_at_iso DESC',
            limit: limit,
          );
    return rows
        .map(
          (r) => SyncRun.fromJson(
            jsonDecode(r['json'] as String) as Map<String, dynamic>,
          ),
        )
        .toList();
  }

  Future<void> recordSyncRun(SyncRun run) async {
    await _db.transaction((txn) async {
      await txn.insert(
        'sync_runs',
        {
          'id': run.id,
          'source': run.source,
          'status': run.status.name,
          'started_at_iso': run.startedAtIso,
          'json': jsonEncode(run.toJson()),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await txn.rawDelete(
        '''
        DELETE FROM sync_runs
        WHERE source = ? AND id NOT IN (
          SELECT id FROM sync_runs WHERE source = ?
          ORDER BY started_at_iso DESC LIMIT $_maxRunsPerSource
        )
        ''',
        [run.source, run.source],
      );
    });
  }

  // --- Ignored Moodle Courses ---
  Future<Set<int>> loadIgnoredMoodleCourseIds() async {
    final raw = await getConfig('ignored_moodle_courses');
    if (raw == null || raw.isEmpty) return {};
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list.map((e) => (e as num).toInt()).toSet();
    } catch (_) {
      return {};
    }
  }

  Future<void> setIgnoredMoodleCourseIds(Set<int> ids) =>
      setConfig('ignored_moodle_courses', jsonEncode(ids.toList()..sort()));

  // --- Completed Topics (v6 compatibility synced with checklist_items) ---
  Future<Set<String>> loadCompletedTopics() async {
    final legacy = await _db.query('completed_topics');
    final checklist = await _db.query(
      'checklist_items',
      columns: ['topic_key'],
      where: 'is_done = 1',
    );
    return {
      for (final r in legacy) r['topic_key'] as String,
      for (final r in checklist) r['topic_key'] as String,
    };
  }

  Future<void> setTopicDone(String key, bool done) async {
    await _db.transaction((txn) async {
      if (done) {
        await txn.insert(
          'completed_topics',
          {'topic_key': key},
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      } else {
        await txn.delete(
          'completed_topics',
          where: 'topic_key = ?',
          whereArgs: [key],
        );
      }
      final rows = await txn.query(
        'checklist_items',
        where: 'topic_key = ?',
        whereArgs: [key],
      );
      if (rows.isNotEmpty) {
        final batch = txn.batch();
        for (final r in rows) {
          final item = ChecklistItem.fromJson(
            jsonDecode(r['json'] as String) as Map<String, dynamic>,
          ).copyWith(isDone: done);
          batch.update(
            'checklist_items',
            {'is_done': done ? 1 : 0, 'json': jsonEncode(item.toJson())},
            where: 'id = ?',
            whereArgs: [item.id],
          );
        }
        await batch.commit(noResult: true);
      }
    });
  }
}
