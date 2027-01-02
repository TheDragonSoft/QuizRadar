import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../backup/backup_payload.dart';
import '../models/models.dart';
import 'app_store.dart';
import 'assessment_dao.dart';
import 'backup_restore_ops.dart';
import 'course_dao.dart';
import 'schema_v2.dart';
import 'semester_dao.dart';
import 'sync_dao.dart';

/// Local-first SQLite v3 repository coordinator delegating to focused DAOs.
/// Uses `sqflite_common_ffi` on Desktop/tests and `sqflite` on Android/iOS.
class LocalStore implements AppStore {
  LocalStore._(this._db)
    : _semesters = SemesterDao(_db),
      _courses = CourseDao(_db),
      _assessments = AssessmentDao(_db),
      _sync = SyncDao(_db);

  final Database _db;
  final SemesterDao _semesters;
  final CourseDao _courses;
  final AssessmentDao _assessments;
  final SyncDao _sync;

  static Future<LocalStore> open({
    bool inMemory = false,
    String? dbPathOverride,
  }) async {
    if (Platform.isWindows ||
        Platform.isLinux ||
        Platform.isMacOS ||
        inMemory ||
        dbPathOverride != null) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    }

    final dbPath = inMemory
        ? inMemoryDatabasePath
        : (dbPathOverride ??
              p.join(
                (await getApplicationSupportDirectory()).path,
                'quizradar_v6.db',
              ));

    if (!inMemory) {
      await backupV1DatabaseIfNeeded(dbPath);
    }

    final db = await databaseFactory.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: kSchemaVersion,
        onConfigure: (db) => _configurePragmas(db, inMemory: inMemory),
        onCreate: (db, _) async => createSchemaV2(db),
        onUpgrade: (db, oldVersion, newVersion) async {
          if (oldVersion < 2) {
            await migrateV1ToV2(db);
          }
          if (oldVersion < 3) {
            await migrateV2ToV3(db);
          }
        },
      ),
    );
    return LocalStore._(db);
  }

  static Future<void> _configurePragmas(
    Database db, {
    required bool inMemory,
  }) async {
    if (!inMemory) {
      await db.rawQuery('PRAGMA journal_mode = WAL;');
    }
    await db.rawQuery('PRAGMA synchronous = NORMAL;');
    await db.rawQuery('PRAGMA foreign_keys = ON;');
    await db.rawQuery('PRAGMA busy_timeout = 5000;');
    await db.rawQuery('PRAGMA temp_store = MEMORY;');
    await db.rawQuery('PRAGMA cache_size = -16000;');
  }

  Database get rawDatabase => _db;

  @override
  Future<void> close() => _db.close();

  // --- Key-Value Config ---
  @override
  Future<String?> getConfig(String key) => _sync.getConfig(key);
  @override
  Future<Map<String, String>> getConfigs(List<String> keys) =>
      _sync.getConfigs(keys);
  @override
  Future<void> setConfig(String key, String value) =>
      _sync.setConfig(key, value);
  @override
  Future<void> deleteConfig(String key) => _sync.deleteConfig(key);

  // --- Semesters ---
  @override
  Future<List<Semester>> loadSemesters() => _semesters.loadSemesters();
  @override
  Future<void> saveSemester(Semester semester) =>
      _semesters.saveSemester(semester);
  @override
  Future<void> switchActiveSemester(String semesterId) =>
      _semesters.switchActiveSemester(semesterId);
  @override
  Future<SemesterArchivePreview> previewArchiveSemester(String semesterId) =>
      _semesters.previewArchiveSemester(semesterId);
  @override
  Future<CascadeOperationResult> archiveSemester(String semesterId) =>
      _semesters.archiveSemester(semesterId);
  @override
  Future<void> unarchiveSemester(String semesterId) =>
      _semesters.unarchiveSemester(semesterId);
  @override
  Future<SemesterDeletePreview> previewDeleteSemester(String semesterId) =>
      _semesters.previewDeleteSemester(semesterId);
  @override
  Future<CascadeOperationResult> deleteSemesterCascade(String semesterId) =>
      _semesters.deleteSemesterCascade(semesterId);

  // --- Courses, Slots & Exceptions ---
  @override
  Future<List<Course>> loadCourses({String? semesterId}) =>
      _courses.loadCourses(semesterId: semesterId);
  @override
  Future<void> saveCourse(Course course) => _courses.saveCourse(course);
  @override
  Future<void> saveCourses(List<Course> courses) =>
      _courses.saveCourses(courses);
  @override
  Future<void> deleteCourse(String id) async {
    await _courses.deleteCourseCascade(id);
  }
  @override
  Future<CourseDeletePreview> previewDeleteCourse(String courseId) =>
      _courses.previewDeleteCourse(courseId);
  @override
  Future<CascadeOperationResult> deleteCourseCascade(
    String courseId, {
    bool suppressMoodleResync = false,
  }) => _courses.deleteCourseCascade(
    courseId,
    suppressMoodleResync: suppressMoodleResync,
  );
  @override
  Future<CourseMergePreview> previewMergeCourses({
    required String primaryCourseId,
    required String duplicateCourseId,
  }) => _courses.previewMergeCourses(
    primaryCourseId: primaryCourseId,
    duplicateCourseId: duplicateCourseId,
  );
  @override
  Future<Course> mergeCourses({
    required String primaryCourseId,
    required String duplicateCourseId,
  }) => _courses.mergeCourses(
    primaryCourseId: primaryCourseId,
    duplicateCourseId: duplicateCourseId,
  );
  @override
  Future<List<ScheduleSlot>> loadSlots({String? semesterId}) =>
      _courses.loadSlots(semesterId: semesterId);
  @override
  Future<void> saveSlot(ScheduleSlot slot) => _courses.saveSlot(slot);
  @override
  Future<void> saveSlots(List<ScheduleSlot> slots) => _courses.saveSlots(slots);
  @override
  Future<void> replaceAllSlots(
    List<ScheduleSlot> slots, {
    String? semesterId,
  }) => _courses.replaceAllSlots(slots, semesterId: semesterId);
  @override
  Future<void> deleteSlot(String id) => _courses.deleteSlot(id);
  @override
  Future<List<ScheduleException>> loadScheduleExceptions({
    String? slotId,
    String? semesterId,
  }) => _courses.loadScheduleExceptions(slotId: slotId, semesterId: semesterId);
  @override
  Future<void> saveScheduleException(ScheduleException exception) =>
      _courses.saveScheduleException(exception);
  @override
  Future<void> deleteScheduleException(String id) =>
      _courses.deleteScheduleException(id);

  // --- Assessments, Evidence, Overrides, Checklist, Grades & Forums ---
  @override
  Future<List<Assessment>> loadAssessments({String? semesterId}) =>
      _assessments.loadAssessments(semesterId: semesterId);
  @override
  Future<void> upsertAssessments(List<Assessment> list) =>
      _assessments.upsertAssessments(list);
  @override
  Future<void> deleteAssessment(String id) => _assessments.deleteAssessment(id);
  @override
  Future<List<AssessmentEvidence>> loadEvidence({
    String? assessmentId,
    String? semesterId,
  }) => _assessments.loadEvidence(
    assessmentId: assessmentId,
    semesterId: semesterId,
  );
  @override
  Future<void> upsertEvidence(List<AssessmentEvidence> items) =>
      _assessments.upsertEvidence(items);
  @override
  Future<Map<String, AssessmentOverride>> loadOverrides({String? semesterId}) =>
      _assessments.loadOverrides(semesterId: semesterId);
  @override
  Future<void> saveOverride(AssessmentOverride override) =>
      _assessments.saveOverride(override);
  @override
  Future<void> deleteOverride(String assessmentId) =>
      _assessments.deleteOverride(assessmentId);
  @override
  Future<List<ChecklistItem>> loadChecklistItems({
    String? assessmentId,
    String? semesterId,
  }) => _assessments.loadChecklistItems(
    assessmentId: assessmentId,
    semesterId: semesterId,
  );
  @override
  Future<void> upsertChecklistItem(ChecklistItem item) =>
      _assessments.upsertChecklistItem(item);
  @override
  Future<void> deleteChecklistItem(String id) =>
      _assessments.deleteChecklistItem(id);
  @override
  Future<List<GradeItem>> loadGradeItems({String? semesterId}) =>
      _assessments.loadGradeItems(semesterId: semesterId);
  @override
  Future<void> upsertGradeItems(List<GradeItem> items) =>
      _assessments.upsertGradeItems(items);
  @override
  Future<List<ForumPost>> loadForumPosts({String? semesterId}) =>
      _assessments.loadForumPosts(semesterId: semesterId);
  @override
  Future<void> upsertForumPosts(List<ForumPost> posts) =>
      _assessments.upsertForumPosts(posts);

  // --- Changes, Sync Runs, Ignored Moodle Courses, Topics & Events ---
  @override
  Future<List<ChangeEvent>> loadChangeEvents({int limit = 60}) =>
      _sync.loadChangeEvents(limit: limit);
  @override
  Future<void> addChangeEvents(List<ChangeEvent> events) =>
      _sync.addChangeEvents(events);
  @override
  Future<void> markAllChangesSeen() => _sync.markAllChangesSeen();
  @override
  Future<void> markChangeSeen(String id) => _sync.markChangeSeen(id);
  @override
  Future<List<SyncRun>> loadSyncRuns({String? source, int limit = 50}) =>
      _sync.loadSyncRuns(source: source, limit: limit);
  @override
  Future<void> recordSyncRun(SyncRun run) => _sync.recordSyncRun(run);
  @override
  Future<Set<int>> loadIgnoredMoodleCourseIds() =>
      _sync.loadIgnoredMoodleCourseIds();
  @override
  Future<void> setIgnoredMoodleCourseIds(Set<int> ids) =>
      _sync.setIgnoredMoodleCourseIds(ids);
  @override
  Future<Set<String>> loadCompletedTopics() => _sync.loadCompletedTopics();
  @override
  Future<void> setTopicDone(String key, bool done) =>
      _sync.setTopicDone(key, done);
  @override
  Future<List<CustomCalendarEvent>> loadCustomEvents() =>
      _assessments.loadCustomEvents();
  @override
  Future<void> saveCustomEvent(CustomCalendarEvent event) =>
      _assessments.saveCustomEvent(event);
  @override
  Future<void> deleteCustomEvent(String id) =>
      _assessments.deleteCustomEvent(id);

  @override
  Future<void> applyBackupRestoreAtomic(
    BackupPayloadV2 payload, {
    required bool replace,
  }) => applyBackupRestoreSqlite(_db, payload, replace: replace);
}
