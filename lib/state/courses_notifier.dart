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
    required this.semesterId, this.courses = const [], this.slots = const [],
    this.exceptions = const [], ScheduleData? schedule,
  }) : _schedule = schedule;

  final String semesterId;
  final List<Course> courses;
  final List<ScheduleSlot> slots;
  final List<ScheduleException> exceptions;
  final ScheduleData? _schedule;

  ScheduleData get schedule => _schedule ?? ScheduleData(courses: courses, slots: slots);

  CoursesState copyWith({List<Course>? courses, List<ScheduleSlot>? slots, List<ScheduleException>? exceptions}) {
    final nc = courses ?? this.courses, ns = slots ?? this.slots;
    return CoursesState(
      semesterId: semesterId, courses: nc, slots: ns, exceptions: exceptions ?? this.exceptions,
      schedule: (courses == null && slots == null && _schedule != null) ? _schedule : ScheduleData(courses: nc, slots: ns),
    );
  }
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
    final viewingId = await ref.watch(semesterNotifierProvider.selectAsync((s) => s.viewingSemesterId));
    return _loadForSemester(viewingId);
  }

  Future<CoursesState> _loadForSemester(String semesterId) async {
    final loaded = await Future.wait<Object>([
      _db.loadCourses(semesterId: semesterId),
      _db.loadSlots(semesterId: semesterId),
      _db.loadScheduleExceptions(),
    ]);
    var courses = loaded[0] as List<Course>;
    final slots = loaded[1] as List<ScheduleSlot>;
    final allEx = loaded[2] as List<ScheduleException>;
    final colorized = assignDistinctCourseColors(courses);
    if (_colorsChanged(courses, colorized)) {
      await _db.saveCourses(colorized);
      courses = colorized;
    }
    final slotIds = {for (final s in slots) s.id};
    final courseIds = {for (final c in courses) c.id};
    return CoursesState(
      semesterId: semesterId, courses: courses, slots: slots,
      exceptions: allEx.where((e) => _exceptionInScope(e, slotIds, courseIds)).toList(),
      schedule: ScheduleData(courses: courses, slots: slots),
    );
  }

  void _emit(CoursesState next) { if (!_disposed) state = AsyncData(next); }

  Future<CoursesState> _writableState() async {
    if (ref.read(semesterNotifierProvider).valueOrNull?.isViewingArchived ?? false) {
      throw const ReadOnlyArchivedTermError();
    }
    return state.valueOrNull ?? await future;
  }

  Future<void> _patchCourse(CoursesState cur, Course saved, {bool ensureColors = false}) async {
    var next = _upsertCourseSorted(cur.courses, saved);
    if (ensureColors) {
      final colorized = assignDistinctCourseColors(next);
      if (_colorsChanged(next, colorized)) { await _db.saveCourses(colorized); next = colorized; }
    }
    _emit(cur.copyWith(courses: next));
  }

  Future<void> reload() async => _emit(await _loadForSemester((state.valueOrNull ?? await future).semesterId));

  Future<Course> addCourse({
    required String name, String? code, List<String> aliases = const [],
    String? studentSection, String? colorHex, double? credits,
    String? instructorName, String? instructorEmail,
  }) async {
    final cur = await _writableState();
    validateCourseInput(
      name: name, code: code, aliases: aliases, credits: credits,
      instructorName: instructorName, instructorEmail: instructorEmail, existingInSemester: cur.courses,
    );
    final trimmedCode = code?.trim() ?? '';
    final id = trimmedCode.isNotEmpty ? trimmedCode : 'course_${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';
    final course = Course(
      id: id, name: name.trim(), semesterId: cur.semesterId,
      aliases: aliases.map((a) => a.trim()).where((a) => a.isNotEmpty).toList(),
      studentSection: _cleanOpt(studentSection),
      colorHex: _cleanOpt(colorHex) ?? pickNextUnusedColorHex(cur.courses),
      credits: credits, instructorName: _cleanOpt(instructorName), instructorEmail: _cleanOpt(instructorEmail),
    );
    await _db.saveCourse(course);
    await _patchCourse(cur, course);
    return course;
  }

  Future<Course> editCourse({
    required String courseId, required String name, List<String>? aliases,
    String? studentSection, String? colorHex, double? credits,
    bool clearCredits = false, String? instructorName, String? instructorEmail,
  }) async {
    final cur = await _writableState();
    final existing = cur.courses.firstWhere((c) => c.id == courseId);
    final cleanAliases = (aliases ?? existing.aliases).map((a) => a.trim()).where((a) => a.isNotEmpty).toList();
    final effCredits = clearCredits ? null : (credits ?? existing.credits);
    final clearInstName = instructorName != null && instructorName.trim().isEmpty;
    final clearInstEmail = instructorEmail != null && instructorEmail.trim().isEmpty;
    final effInstName = clearInstName ? null : (_cleanOpt(instructorName) ?? existing.instructorName);
    final effInstEmail = clearInstEmail ? null : (_cleanOpt(instructorEmail) ?? existing.instructorEmail);
    validateCourseInput(
      name: name, aliases: cleanAliases, credits: effCredits,
      instructorName: effInstName, instructorEmail: effInstEmail,
      existingInSemester: cur.courses, editingCourseId: courseId,
    );
    final updated = existing.copyWith(
      name: name.trim(), aliases: cleanAliases,
      studentSection: _cleanOpt(studentSection) ?? existing.studentSection,
      clearStudentSection: studentSection != null && studentSection.trim().isEmpty,
      colorHex: colorHex ?? existing.colorHex, credits: effCredits, clearCredits: clearCredits,
      instructorName: effInstName, clearInstructorName: clearInstName,
      instructorEmail: effInstEmail, clearInstructorEmail: clearInstEmail,
      nameOverridden: existing.nameOverridden || (existing.moodleId != null && name.trim() != existing.name.trim()),
    );
    await _db.saveCourse(updated);
    await _patchCourse(cur, updated);
    return updated;
  }

  Future<void> saveCourse(Course course) async {
    final cur = await _writableState();
    final scoped = course.copyWith(semesterId: cur.semesterId);
    await _db.saveCourse(scoped);
    await _patchCourse(cur, scoped, ensureColors: true);
  }

  Future<Course> saveSyllabusWeights({required String courseId, required List<SyllabusWeight> weights, required double attendanceTargetPercent}) async {
    final cur = await _writableState();
    validateSyllabusWeights(weights: weights, attendanceTargetPercent: attendanceTargetPercent);
    final updated = cur.courses.firstWhere((c) => c.id == courseId).copyWith(syllabusWeights: weights, attendanceTargetPercent: attendanceTargetPercent);
    await _db.saveCourse(updated);
    await _patchCourse(cur, updated);
    return updated;
  }

  Future<CourseDeletePreview> previewDeleteCourse(String courseId) => _db.previewDeleteCourse(courseId);

  Future<CascadeOperationResult> deleteCourse(String courseId, {bool suppressMoodleResync = false}) async {
    await _writableState();
    return _mutex.runExclusive(() async {
      final res = await _db.deleteCourseCascade(courseId, suppressMoodleResync: suppressMoodleResync);
      await _notifications.cancelForAssessments(res.affectedAssessmentIds);
      await reload();
      if (!_disposed) await ref.read(radarNotifierProvider.notifier).reload();
      if (_disposed) return res;
      final activeSem = ref.read(semesterNotifierProvider).valueOrNull?.activeSemester;
      final enabled = activeSem != null && !activeSem.isArchived && (await _db.getConfig('notify_exam_reminders')) != '0';
      if (activeSem != null) {
        await _notifications.syncExamReminders(enabled ? await _db.loadAssessments(semesterId: activeSem.id) : const [], enabled: enabled);
      }
      return res;
    }, bumpsEpoch: true);
  }

  Future<CourseMergePreview> previewMergeCourses({required String primaryCourseId, required String duplicateCourseId}) =>
      _db.previewMergeCourses(primaryCourseId: primaryCourseId, duplicateCourseId: duplicateCourseId);

  Future<Course> mergeCourses({required String primaryCourseId, required String duplicateCourseId}) async {
    await _writableState();
    return _mutex.runExclusive(() async {
      final merged = await _db.mergeCourses(primaryCourseId: primaryCourseId, duplicateCourseId: duplicateCourseId);
      await reload();
      if (!_disposed) await ref.read(radarNotifierProvider.notifier).reload();
      return merged;
    }, bumpsEpoch: true);
  }

  Future<void> saveSlot(ScheduleSlot slot, {String? newCourseName}) async {
    final cur = await _writableState();
    var nextCourses = cur.courses;
    if (newCourseName != null && newCourseName.trim().isNotEmpty && cur.schedule.findCourse(slot.courseId) == null) {
      final created = Course(id: slot.courseId, name: newCourseName.trim(), semesterId: cur.semesterId);
      await _db.saveCourse(created);
      nextCourses = _upsertCourseSorted(nextCourses, created);
      final colorized = assignDistinctCourseColors(nextCourses);
      if (_colorsChanged(nextCourses, colorized)) { await _db.saveCourses(colorized); nextCourses = colorized; }
    }
    await _db.saveSlot(slot);
    _emit(cur.copyWith(courses: nextCourses, slots: _upsertById(cur.slots, slot, (s) => s.id)));
  }

  Future<void> deleteSlot(String id) async {
    final cur = await _writableState();
    await _db.deleteSlot(id);
    _emit(cur.copyWith(slots: [for (final s in cur.slots) if (s.id != id) s], exceptions: [for (final e in cur.exceptions) if (e.slotId != id) e]));
  }

  Future<void> saveException(ScheduleException ex) async {
    final cur = await _writableState();
    await _db.saveScheduleException(ex);
    if (_exceptionInScope(ex, {for (final s in cur.slots) s.id}, {for (final c in cur.courses) c.id})) {
      _emit(cur.copyWith(exceptions: _upsertById(cur.exceptions, ex, (e) => e.id)));
    }
  }

  Future<void> deleteException(String id) async {
    final cur = await _writableState();
    await _db.deleteScheduleException(id);
    _emit(cur.copyWith(exceptions: [for (final e in cur.exceptions) if (e.id != id) e]));
  }

  Future<void> applyExtractedSchedule(ScheduleData extracted, {TimetableCommitMode mode = TimetableCommitMode.merge}) async {
    await _writableState();
    await _mutex.runExclusive(() async {
      final cur = await _writableState();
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
      await reload();
    }, bumpsEpoch: true);
  }

  Future<Course> linkCourseToMoodle(String courseId, int moodleId) async {
    final cur = await _writableState();
    final u = await CourseMoodleLinkHelper.link(db: _db, semesterCourses: cur.courses, courseId: courseId, moodleId: moodleId);
    await _patchCourse(cur, u);
    return u;
  }

  Future<Course> unlinkCourseFromMoodle(String courseId) async {
    final cur = await _writableState();
    final u = await CourseMoodleLinkHelper.unlink(db: _db, semesterCourses: cur.courses, courseId: courseId);
    await _patchCourse(cur, u);
    return u;
  }

  static bool _exceptionInScope(ScheduleException e, Set<String> sIds, Set<String> cIds) =>
      sIds.contains(e.slotId) || (e.kind == ScheduleExceptionKind.extraSession && cIds.contains(e.slotId.startsWith('extra:') ? e.slotId.substring(6) : e.slotId));

  static List<Course> _upsertCourseSorted(List<Course> list, Course item) => _upsertById(list, item, (c) => c.id)..sort((a, b) => a.id.compareTo(b.id));

  static List<T> _upsertById<T>(List<T> list, T item, String Function(T) idOf) {
    final id = idOf(item);
    final idx = list.indexWhere((e) => idOf(e) == id);
    final out = List<T>.of(list);
    if (idx >= 0) { out[idx] = item; } else { out.add(item); }
    return out;
  }

  static String? _cleanOpt(String? v) => (v == null || v.trim().isEmpty) ? null : v.trim();
  static bool _colorsChanged(List<Course> a, List<Course> b) => a.length != b.length || List.generate(a.length, (i) => a[i].colorHex != b[i].colorHex).any((x) => x);
}
