import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../models/models.dart';
import 'app_store.dart';

/// Clean local-first SQLite repository (`sqflite_common_ffi` across Windows,
/// Linux, macOS, Android, and iOS; supports `inMemoryDatabasePath` for tests).
class LocalStore implements AppStore {
  LocalStore._(this._db);

  final Database _db;
  static const int _schemaVersion = 1;

  static Future<LocalStore> open({bool inMemory = false}) async {
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS || inMemory) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    }

    final dbPath = inMemory
        ? inMemoryDatabasePath
        : p.join(
            (await getApplicationSupportDirectory()).path,
            'quizradar_v6.db',
          );

    final db = await databaseFactory.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: _schemaVersion,
        onCreate: (db, _) async => _createSchema(db),
        onUpgrade: (db, oldVersion, newVersion) async {},
      ),
    );
    return LocalStore._(db);
  }

  static Future<void> _createSchema(Database db) async {
    await db.execute('''
      CREATE TABLE kv (
        k TEXT PRIMARY KEY,
        v TEXT NOT NULL
      );
    ''');
    await db.execute('''
      CREATE TABLE courses (
        id TEXT PRIMARY KEY,
        json TEXT NOT NULL
      );
    ''');
    await db.execute('''
      CREATE TABLE slots (
        id TEXT PRIMARY KEY,
        course_id TEXT NOT NULL,
        json TEXT NOT NULL
      );
    ''');
    await db.execute('''
      CREATE TABLE assessments (
        id TEXT PRIMARY KEY,
        source TEXT NOT NULL,
        course_id TEXT,
        date_iso TEXT,
        json TEXT NOT NULL
      );
    ''');
    await db.execute('''
      CREATE TABLE grade_items (
        id TEXT PRIMARY KEY,
        course_id TEXT NOT NULL,
        json TEXT NOT NULL
      );
    ''');
    await db.execute('''
      CREATE TABLE forum_posts (
        id TEXT PRIMARY KEY,
        course_id TEXT NOT NULL,
        modified_epoch INTEGER NOT NULL,
        json TEXT NOT NULL
      );
    ''');
    await db.execute('''
      CREATE TABLE change_events (
        id TEXT PRIMARY KEY,
        detected_at TEXT NOT NULL,
        seen INTEGER NOT NULL DEFAULT 0,
        json TEXT NOT NULL
      );
    ''');
    await db.execute('''
      CREATE TABLE completed_topics (
        topic_key TEXT PRIMARY KEY
      );
    ''');
    await db.execute('''
      CREATE TABLE custom_events (
        id TEXT PRIMARY KEY,
        json TEXT NOT NULL
      );
    ''');
  }

  @override
  Future<void> close() => _db.close();

  // --- Key-Value Config ---
  @override
  Future<String?> getConfig(String key) async {
    final rows = await _db.query('kv', where: 'k = ?', whereArgs: [key]);
    return rows.isEmpty ? null : rows.first['v'] as String;
  }

  @override
  Future<void> setConfig(String key, String value) async {
    await _db.insert(
      'kv',
      {'k': key, 'v': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<void> deleteConfig(String key) async {
    await _db.delete('kv', where: 'k = ?', whereArgs: [key]);
  }

  // --- Courses & Schedule Slots ---
  @override
  Future<List<Course>> loadCourses() async {
    final rows = await _db.query('courses', orderBy: 'id ASC');
    return rows
        .map((r) => Course.fromJson(jsonDecode(r['json'] as String) as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<void> saveCourse(Course course) async {
    await _db.insert(
      'courses',
      {'id': course.id, 'json': jsonEncode(course.toJson())},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<void> saveCourses(List<Course> courses) async {
    final batch = _db.batch();
    for (final c in courses) {
      batch.insert(
        'courses',
        {'id': c.id, 'json': jsonEncode(c.toJson())},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  @override
  Future<void> deleteCourse(String id) async {
    await _db.transaction((txn) async {
      await txn.delete('courses', where: 'id = ?', whereArgs: [id]);
      await txn.delete('slots', where: 'course_id = ?', whereArgs: [id]);
    });
  }

  @override
  Future<List<ScheduleSlot>> loadSlots() async {
    final rows = await _db.query('slots');
    return rows
        .map((r) => ScheduleSlot.fromJson(jsonDecode(r['json'] as String) as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<void> saveSlot(ScheduleSlot slot) async {
    await _db.insert(
      'slots',
      {'id': slot.id, 'course_id': slot.courseId, 'json': jsonEncode(slot.toJson())},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<void> replaceAllSlots(List<ScheduleSlot> slots) async {
    await _db.transaction((txn) async {
      await txn.delete('slots');
      for (final s in slots) {
        await txn.insert('slots', {
          'id': s.id,
          'course_id': s.courseId,
          'json': jsonEncode(s.toJson()),
        });
      }
    });
  }

  @override
  Future<void> deleteSlot(String id) =>
      _db.delete('slots', where: 'id = ?', whereArgs: [id]);

  // --- Assessments ---
  @override
  Future<List<Assessment>> loadAssessments() async {
    final rows = await _db.query('assessments');
    return rows
        .map((r) => _assessmentFromMap(jsonDecode(r['json'] as String) as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<void> upsertAssessments(List<Assessment> list) async {
    final batch = _db.batch();
    for (final a in list) {
      batch.insert(
        'assessments',
        {
          'id': a.id,
          'source': a.source.name,
          'course_id': a.courseId,
          'date_iso': a.dateIso,
          'json': jsonEncode(_assessmentToMap(a)),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  @override
  Future<void> deleteAssessment(String id) =>
      _db.delete('assessments', where: 'id = ?', whereArgs: [id]);

  // --- Grade Items & Forum Posts ---
  @override
  Future<List<GradeItem>> loadGradeItems() async {
    final rows = await _db.query('grade_items');
    return rows
        .map((r) => _gradeFromMap(jsonDecode(r['json'] as String) as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<void> upsertGradeItems(List<GradeItem> items) async {
    final batch = _db.batch();
    for (final g in items) {
      batch.insert(
        'grade_items',
        {
          'id': g.id,
          'course_id': g.courseId,
          'json': jsonEncode(_gradeToMap(g)),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  @override
  Future<List<ForumPost>> loadForumPosts() async {
    final rows = await _db.query('forum_posts', orderBy: 'modified_epoch DESC');
    return rows
        .map((r) => _forumFromMap(jsonDecode(r['json'] as String) as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<void> upsertForumPosts(List<ForumPost> posts) async {
    final batch = _db.batch();
    for (final p in posts) {
      batch.insert(
        'forum_posts',
        {
          'id': p.id,
          'course_id': p.courseId,
          'modified_epoch': p.modifiedEpoch,
          'json': jsonEncode(_forumToMap(p)),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  // --- Change Events (Live Diff Feed) ---
  @override
  Future<List<ChangeEvent>> loadChangeEvents({int limit = 60}) async {
    final rows = await _db.query(
      'change_events',
      orderBy: 'detected_at DESC',
      limit: limit,
    );
    return rows.map((r) {
      final map = jsonDecode(r['json'] as String) as Map<String, dynamic>;
      return _changeFromMap(map, seen: (r['seen'] as int) == 1);
    }).toList();
  }

  @override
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
          'json': jsonEncode(_changeToMap(e)),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  @override
  Future<void> markAllChangesSeen() =>
      _db.update('change_events', {'seen': 1});

  @override
  Future<void> markChangeSeen(String id) => _db.update(
    'change_events',
    {'seen': 1},
    where: 'id = ?',
    whereArgs: [id],
  );

  // --- Completed Topics & Custom Events ---
  @override
  Future<Set<String>> loadCompletedTopics() async {
    final rows = await _db.query('completed_topics');
    return rows.map((r) => r['topic_key'] as String).toSet();
  }

  @override
  Future<void> setTopicDone(String key, bool done) async {
    if (done) {
      await _db.insert(
        'completed_topics',
        {'topic_key': key},
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    } else {
      await _db.delete('completed_topics', where: 'topic_key = ?', whereArgs: [key]);
    }
  }

  @override
  Future<List<CustomCalendarEvent>> loadCustomEvents() async {
    final rows = await _db.query('custom_events');
    return rows
        .map(
          (r) => CustomCalendarEvent.fromJson(
            jsonDecode(r['json'] as String) as Map<String, dynamic>,
          ),
        )
        .toList();
  }

  @override
  Future<void> saveCustomEvent(CustomCalendarEvent event) => _db.insert(
    'custom_events',
    {'id': event.id, 'json': jsonEncode(event.toJson())},
    conflictAlgorithm: ConflictAlgorithm.replace,
  );

  @override
  Future<void> deleteCustomEvent(String id) =>
      _db.delete('custom_events', where: 'id = ?', whereArgs: [id]);

  // --- JSON codecs (compact, explicit, schema-safe) ---
  static Map<String, dynamic> _assessmentToMap(Assessment a) => {
    'id': a.id,
    'courseId': a.courseId,
    'courseName': a.courseName,
    'title': a.title,
    'type': a.type.name,
    'source': a.source.name,
    'dateIso': a.dateIso,
    'cutoffIso': a.cutoffIso,
    'startTime': a.startTime,
    'endTime': a.endTime,
    'room': a.room,
    'group': a.group,
    'instructor': a.instructor,
    'topics': a.topics,
    'warnings': a.warnings,
    'provenanceNote': a.provenanceNote,
    'sourceUrl': a.sourceUrl,
    'sourceSnippet': a.sourceSnippet,
    'moodleAssignId': a.moodleAssignId,
    'moodleCmid': a.moodleCmid,
    'submissionStatus': a.submissionStatus.name,
    'gradingStatus': a.gradingStatus,
    'rawScore': a.rawScore,
    'maxScore': a.maxScore,
    'weightPercent': a.weightPercent,
    'feedback': a.feedback,
    'estimatedHours': a.estimatedHours,
    'updatedAtIso': a.updatedAtIso,
  };

  static Assessment _assessmentFromMap(Map<String, dynamic> m) => Assessment(
    id: m['id'] as String,
    courseId: m['courseId'] as String?,
    courseName: m['courseName'] as String?,
    title: m['title'] as String,
    type: AssessmentType.fromLabel(m['type'] as String?),
    source: AssessmentSource.fromString(m['source'] as String?),
    dateIso: m['dateIso'] as String?,
    cutoffIso: m['cutoffIso'] as String?,
    startTime: m['startTime'] as String?,
    endTime: m['endTime'] as String?,
    room: m['room'] as String?,
    group: m['group'] as String?,
    instructor: m['instructor'] as String?,
    topics: (m['topics'] as List<dynamic>? ?? const []).map((e) => e.toString()).toList(),
    warnings: (m['warnings'] as List<dynamic>? ?? const []).map((e) => e.toString()).toList(),
    provenanceNote: m['provenanceNote'] as String?,
    sourceUrl: m['sourceUrl'] as String?,
    sourceSnippet: m['sourceSnippet'] as String?,
    moodleAssignId: (m['moodleAssignId'] as num?)?.toInt(),
    moodleCmid: (m['moodleCmid'] as num?)?.toInt(),
    submissionStatus: SubmissionStatus.fromString(m['submissionStatus'] as String?),
    gradingStatus: m['gradingStatus'] as String?,
    rawScore: (m['rawScore'] as num?)?.toDouble(),
    maxScore: (m['maxScore'] as num?)?.toDouble(),
    weightPercent: (m['weightPercent'] as num?)?.toDouble(),
    feedback: m['feedback'] as String?,
    estimatedHours: (m['estimatedHours'] as num?)?.toDouble(),
    updatedAtIso: m['updatedAtIso'] as String?,
  );

  static Map<String, dynamic> _gradeToMap(GradeItem g) => {
    'id': g.id,
    'courseId': g.courseId,
    'moodleItemId': g.moodleItemId,
    'name': g.name,
    'itemModule': g.itemModule,
    'isAttendance': g.isAttendance,
    'rawScore': g.rawScore,
    'maxScore': g.maxScore,
    'formattedGrade': g.formattedGrade,
    'percentage': g.percentage,
    'feedback': g.feedback,
    'updatedAtIso': g.updatedAtIso,
  };

  static GradeItem _gradeFromMap(Map<String, dynamic> m) => GradeItem(
    id: m['id'] as String,
    courseId: m['courseId'] as String,
    moodleItemId: (m['moodleItemId'] as num?)?.toInt(),
    name: m['name'] as String,
    itemModule: m['itemModule'] as String?,
    isAttendance: m['isAttendance'] as bool? ?? false,
    rawScore: (m['rawScore'] as num?)?.toDouble(),
    maxScore: (m['maxScore'] as num?)?.toDouble(),
    formattedGrade: m['formattedGrade'] as String?,
    percentage: (m['percentage'] as num?)?.toDouble(),
    feedback: m['feedback'] as String?,
    updatedAtIso: m['updatedAtIso'] as String?,
  );

  static Map<String, dynamic> _forumToMap(ForumPost f) => {
    'id': f.id,
    'courseId': f.courseId,
    'forumName': f.forumName,
    'subject': f.subject,
    'author': f.author,
    'message': f.message,
    'modifiedEpoch': f.modifiedEpoch,
    'replyCount': f.replyCount,
    'url': f.url,
  };

  static ForumPost _forumFromMap(Map<String, dynamic> m) => ForumPost(
    id: m['id'] as String,
    courseId: m['courseId'] as String,
    forumName: m['forumName'] as String,
    subject: m['subject'] as String,
    author: m['author'] as String?,
    message: m['message'] as String? ?? '',
    modifiedEpoch: (m['modifiedEpoch'] as num?)?.toInt() ?? 0,
    replyCount: (m['replyCount'] as num?)?.toInt() ?? 0,
    url: m['url'] as String?,
  );

  static Map<String, dynamic> _changeToMap(ChangeEvent e) => {
    'id': e.id,
    'kind': e.kind.name,
    'courseId': e.courseId,
    'title': e.title,
    'summary': e.summary,
    'detail': e.detail,
    'previousValue': e.previousValue,
    'newValue': e.newValue,
    'entityId': e.entityId,
    'detectedAtIso': e.detectedAtIso,
  };

  static ChangeEvent _changeFromMap(Map<String, dynamic> m, {required bool seen}) =>
      ChangeEvent(
        id: m['id'] as String,
        kind: ChangeKind.fromString(m['kind'] as String? ?? ''),
        courseId: m['courseId'] as String?,
        title: m['title'] as String,
        summary: m['summary'] as String,
        detail: m['detail'] as String?,
        previousValue: m['previousValue'] as String?,
        newValue: m['newValue'] as String?,
        entityId: m['entityId'] as String?,
        detectedAtIso: m['detectedAtIso'] as String,
        seen: seen,
      );
}
