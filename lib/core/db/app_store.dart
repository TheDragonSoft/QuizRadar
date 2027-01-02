import '../backup/backup_payload.dart';
import '../models/models.dart';

export 'in_memory_store.dart';

/// Pure-Dart storage contract implemented by [LocalStore] (SQLite v2) in
/// production and [InMemoryStore] in fast Flutter widget/unit tests.
abstract class AppStore {
  Future<void> close();

  // --- Key-Value Config ---
  Future<String?> getConfig(String key);
  Future<Map<String, String>> getConfigs(List<String> keys);
  Future<void> setConfig(String key, String value);
  Future<void> deleteConfig(String key);

  // --- Semesters ---
  Future<List<Semester>> loadSemesters();
  Future<void> saveSemester(Semester semester);
  Future<void> switchActiveSemester(String semesterId);
  Future<SemesterArchivePreview> previewArchiveSemester(String semesterId);
  Future<CascadeOperationResult> archiveSemester(String semesterId);
  Future<void> unarchiveSemester(String semesterId);
  Future<SemesterDeletePreview> previewDeleteSemester(String semesterId);
  Future<CascadeOperationResult> deleteSemesterCascade(String semesterId);

  // --- Courses, Slots & Exceptions ---
  Future<List<Course>> loadCourses({String? semesterId});
  Future<void> saveCourse(Course course);
  Future<void> saveCourses(List<Course> courses);
  Future<void> deleteCourse(String id);
  Future<CourseDeletePreview> previewDeleteCourse(String courseId);
  Future<CascadeOperationResult> deleteCourseCascade(
    String courseId, {
    bool suppressMoodleResync = false,
  });
  Future<CourseMergePreview> previewMergeCourses({
    required String primaryCourseId,
    required String duplicateCourseId,
  });
  Future<Course> mergeCourses({
    required String primaryCourseId,
    required String duplicateCourseId,
  });

  Future<List<ScheduleSlot>> loadSlots({String? semesterId});
  Future<void> saveSlot(ScheduleSlot slot);
  Future<void> saveSlots(List<ScheduleSlot> slots);
  Future<void> replaceAllSlots(List<ScheduleSlot> slots, {String? semesterId});
  Future<void> deleteSlot(String id);

  Future<List<ScheduleException>> loadScheduleExceptions({
    String? slotId,
    String? semesterId,
  });
  Future<void> saveScheduleException(ScheduleException exception);
  Future<void> deleteScheduleException(String id);

  // --- Assessments, Evidence, Overrides, Checklist, Grades & Forums ---
  Future<List<Assessment>> loadAssessments({String? semesterId});
  Future<void> upsertAssessments(List<Assessment> list);
  Future<void> deleteAssessment(String id);

  Future<List<AssessmentEvidence>> loadEvidence({
    String? assessmentId,
    String? semesterId,
  });
  Future<void> upsertEvidence(List<AssessmentEvidence> items);

  Future<Map<String, AssessmentOverride>> loadOverrides({String? semesterId});
  Future<void> saveOverride(AssessmentOverride override);
  Future<void> deleteOverride(String assessmentId);

  Future<List<ChecklistItem>> loadChecklistItems({
    String? assessmentId,
    String? semesterId,
  });
  Future<void> upsertChecklistItem(ChecklistItem item);
  Future<void> deleteChecklistItem(String id);

  Future<List<GradeItem>> loadGradeItems({String? semesterId});
  Future<void> upsertGradeItems(List<GradeItem> items);

  Future<List<ForumPost>> loadForumPosts({String? semesterId});
  Future<void> upsertForumPosts(List<ForumPost> posts);

  // --- Changes, Sync Runs, Ignored Moodle Courses, Legacy Topics & Events ---
  Future<List<ChangeEvent>> loadChangeEvents({int limit = 60});
  Future<void> addChangeEvents(List<ChangeEvent> events);
  Future<void> markAllChangesSeen();
  Future<void> markChangeSeen(String id);

  Future<List<SyncRun>> loadSyncRuns({String? source, int limit = 50});
  Future<void> recordSyncRun(SyncRun run);

  Future<Set<int>> loadIgnoredMoodleCourseIds();
  Future<void> setIgnoredMoodleCourseIds(Set<int> ids);

  Future<Set<String>> loadCompletedTopics();
  Future<void> setTopicDone(String key, bool done);

  Future<List<CustomCalendarEvent>> loadCustomEvents();
  Future<void> saveCustomEvent(CustomCalendarEvent event);
  Future<void> deleteCustomEvent(String id);

  // --- Atomic Backup Restore ---
  Future<void> applyBackupRestoreAtomic(
    BackupPayloadV2 payload, {
    required bool replace,
  });
}
