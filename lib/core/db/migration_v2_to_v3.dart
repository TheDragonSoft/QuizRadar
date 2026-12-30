import 'dart:convert';

import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'schema_v2.dart';

/// Lossless, idempotent v2 → v3 migration adding `change_events.course_id`
/// (backfilled from existing JSON rows) and covering/foreign-key indexes.
/// Runs inside sqflite's single `onUpgrade` transaction.
Future<void> migrateV2ToV3(Database db) async {
  final info = await db.rawQuery('PRAGMA table_info(change_events);');
  final hasCourseId = info.any((r) => (r['name'] as String?) == 'course_id');
  if (!hasCourseId) {
    await db.execute('ALTER TABLE change_events ADD COLUMN course_id TEXT;');
  }

  final rows = await db.query(
    'change_events',
    columns: ['id', 'json'],
    where: 'course_id IS NULL',
  );
  if (rows.isNotEmpty) {
    final batch = db.batch();
    var pending = 0;
    for (final r in rows) {
      final raw = r['json'] as String?;
      if (raw == null || raw.isEmpty) continue;
      try {
        final map = jsonDecode(raw);
        if (map is! Map<String, dynamic>) continue;
        final courseId = map['courseId'];
        if (courseId is String && courseId.isNotEmpty) {
          batch.update(
            'change_events',
            {'course_id': courseId},
            where: 'id = ?',
            whereArgs: [r['id']],
          );
          pending++;
        }
      } catch (_) {
        // Ignore malformed legacy JSON rows without aborting upgrade.
      }
    }
    if (pending > 0) {
      await batch.commit(noResult: true);
    }
  }

  await createIndexesV3(db);
}
