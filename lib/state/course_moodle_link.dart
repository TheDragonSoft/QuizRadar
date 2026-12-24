import '../core/db/app_store.dart';
import '../core/models/models.dart';

/// Guarded Moodle course link/unlink helper (`UC-02.6`) keeping `CoursesNotifier`
/// comfortably under 300 LOC while preserving student-customized subject names (`INV-04`).
class CourseMoodleLinkHelper {
  static Future<Course> link({
    required AppStore db,
    required List<Course> semesterCourses,
    required String courseId,
    required int moodleId,
  }) async {
    final target = semesterCourses.firstWhere((c) => c.id == courseId);
    final conflict = semesterCourses.cast<Course?>().firstWhere(
      (c) => c != null && c.id != courseId && c.moodleId == moodleId,
      orElse: () => null,
    );
    if (conflict != null) {
      throw ArgumentError(
        'That Moodle course is already linked to ${conflict.displayName}.',
      );
    }
    final updated = target.copyWith(moodleId: moodleId);
    await db.saveCourse(updated);
    return updated;
  }

  static Future<Course> unlink({
    required AppStore db,
    required List<Course> semesterCourses,
    required String courseId,
  }) async {
    final target = semesterCourses.firstWhere((c) => c.id == courseId);
    final updated = target.copyWith(clearMoodleId: true);
    await db.saveCourse(updated);
    return updated;
  }
}
