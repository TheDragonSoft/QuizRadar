import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/ai/ocr_confidence_scorer.dart';
import '../core/db/app_store.dart';
import '../core/models/models.dart';
import '../core/util/async_mutex.dart';
import '../platform/notifications.dart';
import 'course_moodle_link.dart';
import 'providers.dart';
import 'radar_notifier.dart';
import 'semester_notifier.dart';

class CoursesState {
  const CoursesState({
    required this.semesterId,
    this.courses = const [],
    this.slots = const [],
    this.exceptions = const [],
  });

  final String semesterId;
  final List<Course> courses;
  final List<ScheduleSlot> slots;
  final List<ScheduleException> exceptions;

  ScheduleData get schedule => ScheduleData(courses: courses, slots: slots);
}

final coursesNotifierProvider =
    AsyncNotifierProvider<CoursesNotifier, CoursesState>(CoursesNotifier.new);

class CoursesNotifier extends AsyncNotifier<CoursesState> {
  bool _disposed = false;

  AppStore get _db => ref.read(localStoreProvider);
  AsyncMutex get _mutex => ref.read(syncMutexProvider);
  NotificationService get _notifications => ref.read(notificationServiceProvider);

  @override
  Future<CoursesState> build() async {
    _disposed = false;
    ref.onDispose(() => _disposed = true);
    final viewingId = await ref.watch(
      semesterNotifierProvider.selectAsync((s) => s.viewingSemesterId),
    );
    return _loadForSemester(viewingId);
  }

  Future<CoursesState> _loadForSemester(String semesterId) async {
    var courses = await _db.loadCourses(semesterId: semesterId);
    final colorized = assignDistinctCourseColors(courses);
    if (_colorsChanged(courses, colorized)) {
      await _db.saveCourses(colorized);
      courses = colorized;
    }
    final slots = await _db.loadSlots(semesterId: semesterId);
    final slotIds = {for (final s in slots) s.id};
    final courseIds = {for (final c in courses) c.id};
    final allEx = await _db.loadScheduleExceptions();
    return CoursesState(
      semesterId: semesterId,
      courses: courses,
      slots: slots,
      exceptions: allEx.where((e) {
        if (slotIds.contains(e.slotId)) return true;
        if (e.kind == ScheduleExceptionKind.extraSession) {
          final cid = e.slotId.startsWith('extra:') ? e.slotId.substring(6) : e.slotId;
          return courseIds.contains(cid);
        }
        return false;
      }).toList(),
    );
  }

  void _guardWritable() {
    if (ref.read(semesterNotifierProvider).valueOrNull?.isViewingArchived ?? false) {
      throw const ReadOnlyArchivedTermError();
    }
  }

  Future<CoursesState> _currentState() async => state.valueOrNull ?? await future;

  Future<void> reload() async {
    final semId = (await _currentState()).semesterId;
    final next = await _loadForSemester(semId);
    if (!_disposed) state = AsyncData(next);
  }

  Future<Course> addCourse({
    required String name,
    String? code,
    List<String> aliases = const [],
    String? studentSection,
    String? colorHex,
    double? credits,
    String? instructorName,
    String? instructorEmail,
  }) async {
    _guardWritable();
    final cur = await _currentState();
    validateCourseInput(
      name: name,
      code: code,
      aliases: aliases,
      credits: credits,
      instructorName: instructorName,
      instructorEmail: instructorEmail,
      existingInSemester: cur.courses,
    );
    final trimmedCode = code?.trim() ?? '';
    final id = trimmedCode.isNotEmpty
        ? trimmedCode
        : 'course_${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';
    final course = Course(
      id: id,
      name: name.trim(),
      semesterId: cur.semesterId,
      aliases: aliases.map((a) => a.trim()).where((a) => a.isNotEmpty).toList(),
      studentSection: _cleanOpt(studentSection),
      colorHex: _cleanOpt(colorHex) ?? pickNextUnusedColorHex(cur.courses),
      credits: credits,
      instructorName: _cleanOpt(instructorName),
      instructorEmail: _cleanOpt(instructorEmail),
    );
    await _db.saveCourse(course);
    await reload();
    return course;
  }

  Future<Course> editCourse({
    required String courseId,
    required String name,
    List<String>? aliases,
    String? studentSection,
    String? colorHex,
    double? credits,
    bool clearCredits = false,
    String? instructorName,
    String? instructorEmail,
  }) async {
    _guardWritable();
    final cur = await _currentState();
    final existing = cur.courses.firstWhere((c) => c.id == courseId);
    final cleanAliases = (aliases ?? existing.aliases).map((a) => a.trim()).where((a) => a.isNotEmpty).toList();
    final effCredits = clearCredits ? null : (credits ?? existing.credits);
    final clearInstName = instructorName != null && instructorName.trim().isEmpty;
    final clearInstEmail = instructorEmail != null && instructorEmail.trim().isEmpty;
    final effInstName = clearInstName ? null : (_cleanOpt(instructorName) ?? existing.instructorName);
    final effInstEmail = clearInstEmail ? null : (_cleanOpt(instructorEmail) ?? existing.instructorEmail);
    validateCourseInput(
      name: name,
      aliases: cleanAliases,
      credits: effCredits,
      instructorName: effInstName,
      instructorEmail: effInstEmail,
      existingInSemester: cur.courses,
      editingCourseId: courseId,
    );
    final updated = existing.copyWith(
      name: name.trim(),
      aliases: cleanAliases,
      studentSection: _cleanOpt(studentSection) ?? existing.studentSection,
      clearStudentSection: studentSection != null && studentSection.trim().isEmpty,
      colorHex: colorHex ?? existing.colorHex,
      credits: effCredits,
      clearCredits: clearCredits,
      instructorName: effInstName,
      clearInstructorName: clearInstName,
      instructorEmail: effInstEmail,
      clearInstructorEmail: clearInstEmail,
      nameOverridden: existing.nameOverridden || (existing.moodleId != null && name.trim() != existing.name.trim()),
    );
    await _db.saveCourse(updated);
    await reload();
    return updated;
  }

  Future<void> saveCourse(Course course) async { _guardWritable(); final cur = await _currentState(); await _db.saveCourse(course.copyWith(semesterId: cur.semesterId)); await reload(); }

  Future<Course> saveSyllabusWeights({
    required String courseId,
    required List<SyllabusWeight> weights,
    required double attendanceTargetPercent,
  }) async {
    _guardWritable();
    validateSyllabusWeights(weights: weights, attendanceTargetPercent: attendanceTargetPercent);
    final cur = await _currentState();
    final updated = cur.courses.firstWhere((c) => c.id == courseId).copyWith(
      syllabusWeights: weights,
      attendanceTargetPercent: attendanceTargetPercent,
    );
    await _db.saveCourse(updated);
    await reload();
    return updated;
  }

  Future<CourseDeletePreview> previewDeleteCourse(String courseId) => _db.previewDeleteCourse(courseId);

  Future<CascadeOperationResult> deleteCourse(String courseId, {bool suppressMoodleResync = false}) async {
    _guardWritable();
    return _mutex.runExclusive(() async {
      final res = await _db.deleteCourseCascade(courseId, suppressMoodleResync: suppressMoodleResync);
      await _notifications.cancelForAssessments(res.affectedAssessmentIds);
      await reload();
      if (!_disposed) await ref.read(radarNotifierProvider.notifier).reload();
      if (_disposed) return res;
      final activeSem = ref.read(semesterNotifierProvider).valueOrNull?.activeSemester;
      final enabled = activeSem != null && !activeSem.isArchived && (await _db.getConfig('notify_exam_reminders')) != '0';
      if (activeSem != null) {
        await _notifications.syncExamReminders(
          enabled ? await _db.loadAssessments(semesterId: activeSem.id) : const [],
          enabled: enabled,
        );
      }
      return res;
    }, bumpsEpoch: true);
  }

  Future<CourseMergePreview> previewMergeCourses({required String primaryCourseId, required String duplicateCourseId}) =>
      _db.previewMergeCourses(primaryCourseId: primaryCourseId, duplicateCourseId: duplicateCourseId);

  Future<Course> mergeCourses({required String primaryCourseId, required String duplicateCourseId}) async {
    _guardWritable();
    return _mutex.runExclusive(() async {
      final merged = await _db.mergeCourses(primaryCourseId: primaryCourseId, duplicateCourseId: duplicateCourseId);
      await reload();
      if (!_disposed) await ref.read(radarNotifierProvider.notifier).reload();
      return merged;
    }, bumpsEpoch: true);
  }

  Future<void> saveSlot(ScheduleSlot slot, {String? newCourseName}) async {
    _guardWritable();
    final cur = await _currentState();
    if (newCourseName != null && newCourseName.trim().isNotEmpty && cur.schedule.findCourse(slot.courseId) == null) {
      await _db.saveCourse(Course(id: slot.courseId, name: newCourseName.trim(), semesterId: cur.semesterId));
    }
    await _db.saveSlot(slot);
    await reload();
  }

  Future<void> deleteSlot(String id) async { _guardWritable(); await _db.deleteSlot(id); await reload(); }
  Future<void> saveException(ScheduleException ex) async { _guardWritable(); await _db.saveScheduleException(ex); await reload(); }
  Future<void> deleteException(String id) async { _guardWritable(); await _db.deleteScheduleException(id); await reload(); }

  Future<void> applyExtractedSchedule(
    ScheduleData extracted, {
    TimetableCommitMode mode = TimetableCommitMode.merge,
    bool markOnboardingDone = true,
  }) async {
    _guardWritable();
    await _mutex.runExclusive(() async {
      final cur = await _currentState();
      final plan = OcrConfidenceScorer.mergeCoursesAndRemapSlots(
        existingCourses: cur.courses, extracted: extracted, semesterId: cur.semesterId,
      );
      await _db.saveCourses(plan.courses);
      if (mode == TimetableCommitMode.replace) {
        await _db.replaceAllSlots(plan.slotsToWrite, semesterId: cur.semesterId);
      } else {
        final seen = {for (final s in cur.slots) '${s.courseId}|${s.dedupeSignature}'};
        final usedIds = {for (final s in cur.slots) s.id};
        final stamp = DateTime.now().microsecondsSinceEpoch;
        var seq = 0;
        for (final slot in plan.slotsToWrite) {
          if (!seen.add('${slot.courseId}|${slot.dedupeSignature}')) continue;
          final toSave = usedIds.contains(slot.id)
              ? ScheduleSlot(
                  id: 'ocr_${stamp}_${seq++}', courseId: slot.courseId, dayIndex: slot.dayIndex,
                  startTime: slot.startTime, endTime: slot.endTime, room: slot.room,
                  slotType: slot.slotType, group: slot.group, weekParity: slot.weekParity,
                  instructorOverride: slot.instructorOverride,
                )
              : slot;
          usedIds.add(toSave.id);
          await _db.saveSlot(toSave);
        }
      }
      if (markOnboardingDone) await _db.setConfig('onboarding_done', '1');
      await reload();
    }, bumpsEpoch: true);
  }

  Future<Course> linkCourseToMoodle(String courseId, int moodleId) async {
    _guardWritable();
    final u = await CourseMoodleLinkHelper.link(db: _db, semesterCourses: (await _currentState()).courses, courseId: courseId, moodleId: moodleId);
    await reload();
    return u;
  }
  Future<Course> unlinkCourseFromMoodle(String courseId) async {
    _guardWritable();
    final u = await CourseMoodleLinkHelper.unlink(db: _db, semesterCourses: (await _currentState()).courses, courseId: courseId);
    await reload();
    return u;
  }
  static String? _cleanOpt(String? v) => (v == null || v.trim().isEmpty) ? null : v.trim();
  static bool _colorsChanged(List<Course> a, List<Course> b) => a.length != b.length || List.generate(a.length, (i) => a[i].colorHex != b[i].colorHex).any((x) => x);
}
