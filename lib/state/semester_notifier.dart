import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/db/app_store.dart';
import '../core/models/models.dart';
import '../core/util/async_mutex.dart';
import '../platform/notifications.dart';
import 'providers.dart';

class SemesterState {
  const SemesterState({
    required this.semesters,
    required this.activeSemester,
    required this.viewingSemesterId,
  });

  final List<Semester> semesters;
  final Semester activeSemester;
  final String viewingSemesterId;

  Semester get viewingSemester {
    for (final s in semesters) {
      if (s.id == viewingSemesterId) return s;
    }
    return activeSemester;
  }

  bool get isViewingArchived => viewingSemester.isArchived;

  SemesterState copyWith({
    List<Semester>? semesters,
    Semester? activeSemester,
    String? viewingSemesterId,
  }) => SemesterState(
    semesters: semesters ?? this.semesters,
    activeSemester: activeSemester ?? this.activeSemester,
    viewingSemesterId: viewingSemesterId ?? this.viewingSemesterId,
  );
}

final semesterNotifierProvider =
    AsyncNotifierProvider<SemesterNotifier, SemesterState>(
      SemesterNotifier.new,
    );

class SemesterNotifier extends AsyncNotifier<SemesterState> {
  bool _disposed = false;

  AppStore get _db => ref.read(localStoreProvider);
  AsyncMutex get _mutex => ref.read(syncMutexProvider);
  NotificationService get _notifications =>
      ref.read(notificationServiceProvider);

  @override
  Future<SemesterState> build() async {
    _disposed = false;
    ref.onDispose(() => _disposed = true);
    return _loadState();
  }

  Future<SemesterState> _loadState({String? preserveViewingId}) async {
    var list = await _db.loadSemesters();
    if (list.isEmpty) {
      final fallback = Semester(
        id: kDefaultSemesterId,
        name: kDefaultSemesterName,
        isActive: true,
        createdAtIso: DateTime.now().toUtc().toIso8601String(),
      );
      await _db.saveSemester(fallback);
      list = [fallback];
    }
    final active = list.firstWhere((s) => s.isActive, orElse: () => list.first);
    final viewingId = (preserveViewingId != null &&
            list.any((s) => s.id == preserveViewingId))
        ? preserveViewingId
        : active.id;
    return SemesterState(
      semesters: list,
      activeSemester: active,
      viewingSemesterId: viewingId,
    );
  }

  Future<Semester> createSemester({
    required String name,
    String? startDateIso,
    String? endDateIso,
    String? weekAAnchorIso,
    bool setActiveNow = true,
    bool copyCoursesFromPrevious = false,
  }) async {
    return _mutex.runExclusive(() async {
      final current = state.valueOrNull ?? await _loadState();
      validateSemesterInput(
        name: name,
        startDateIso: startDateIso,
        endDateIso: endDateIso,
        weekAAnchorIso: weekAAnchorIso,
        existingSemesters: current.semesters,
      );
      final id = 'sem_${DateTime.now().microsecondsSinceEpoch}';
      final created = Semester(
        id: id,
        name: name.trim(),
        startDateIso: startDateIso?.trim().isEmpty == true
            ? null
            : startDateIso?.trim(),
        endDateIso: endDateIso?.trim().isEmpty == true
            ? null
            : endDateIso?.trim(),
        weekAAnchorIso: weekAAnchorIso?.trim().isEmpty == true
            ? null
            : weekAAnchorIso?.trim(),
        isActive: setActiveNow,
        createdAtIso: DateTime.now().toUtc().toIso8601String(),
      );
      await _db.saveSemester(created);
      if (setActiveNow) {
        await _db.switchActiveSemester(id);
      }
      if (copyCoursesFromPrevious) {
        final prevCourses = await _db.loadCourses(
          semesterId: current.activeSemester.id,
        );
        final copied = [
          for (var i = 0; i < prevCourses.length; i++)
            Course(
              id: 'course_${id.substring(id.length - 6)}_$i',
              name: prevCourses[i].name,
              semesterId: id,
              aliases: {
                ...prevCourses[i].aliases,
                if (prevCourses[i].hasDisplayableCode) prevCourses[i].id,
              }.toList(),
              studentSection: prevCourses[i].studentSection,
              colorHex: prevCourses[i].colorHex,
              credits: prevCourses[i].credits,
              instructorName: prevCourses[i].instructorName,
              instructorEmail: prevCourses[i].instructorEmail,
              attendanceTargetPercent: prevCourses[i].attendanceTargetPercent,
            ),
        ];
        await _db.saveCourses(copied);
      }
      final next = await _loadState(
        preserveViewingId: setActiveNow ? id : current.viewingSemesterId,
      );
      if (!_disposed) state = AsyncData(next);
      if (setActiveNow) {
        await _resyncActiveReminders(next.activeSemester);
      }
      return created;
    }, bumpsEpoch: setActiveNow);
  }

  Future<Semester> editSemester({
    required String semesterId,
    required String name,
    String? startDateIso,
    String? endDateIso,
    String? weekAAnchorIso,
    bool clearStartDate = false,
    bool clearEndDate = false,
    bool clearWeekAAnchor = false,
  }) async {
    final current = state.valueOrNull ?? await _loadState();
    final target = current.semesters.firstWhere((s) => s.id == semesterId);
    if (target.isArchived) throw const ReadOnlyArchivedTermError();

    final effStart = clearStartDate ? null : (startDateIso ?? target.startDateIso);
    final effEnd = clearEndDate ? null : (endDateIso ?? target.endDateIso);
    final effAnchor =
        clearWeekAAnchor ? null : (weekAAnchorIso ?? target.weekAAnchorIso);

    validateSemesterInput(
      name: name,
      startDateIso: effStart,
      endDateIso: effEnd,
      weekAAnchorIso: effAnchor,
      existingSemesters: current.semesters,
      editingSemesterId: semesterId,
    );

    final updated = target.copyWith(
      name: name.trim(),
      startDateIso: effStart,
      endDateIso: effEnd,
      weekAAnchorIso: effAnchor,
      clearStartDate: clearStartDate,
      clearEndDate: clearEndDate,
      clearWeekAAnchor: clearWeekAAnchor,
    );
    await _db.saveSemester(updated);
    final next = await _loadState(preserveViewingId: current.viewingSemesterId);
    if (!_disposed) state = AsyncData(next);
    return updated;
  }

  Future<void> switchActiveSemester(String semesterId) async {
    await _mutex.runExclusive(() async {
      await _db.switchActiveSemester(semesterId);
      final next = await _loadState(preserveViewingId: semesterId);
      if (!_disposed) state = AsyncData(next);
      await _resyncActiveReminders(next.activeSemester);
    }, bumpsEpoch: true);
  }

  /// Inspects an archived (or non-active) semester in-memory without modifying
  /// the persisted active term used by background sync & native surfaces.
  void inspectSemester(String semesterId) {
    final cur = state.valueOrNull;
    if (cur == null || !cur.semesters.any((s) => s.id == semesterId)) return;
    if (!_disposed) {
      state = AsyncData(cur.copyWith(viewingSemesterId: semesterId));
    }
  }

  void returnToActiveSemester() {
    final cur = state.valueOrNull;
    if (cur == null) return;
    if (!_disposed) {
      state = AsyncData(cur.copyWith(viewingSemesterId: cur.activeSemester.id));
    }
  }

  Future<SemesterArchivePreview> previewArchive(String semesterId) =>
      _db.previewArchiveSemester(semesterId);

  Future<CascadeOperationResult> archiveSemester(String semesterId) async {
    return _mutex.runExclusive(() async {
      final res = await _db.archiveSemester(semesterId);
      await _notifications.cancelForAssessments(res.affectedAssessmentIds);
      final next = await _loadState(
        preserveViewingId:
            res.replacementActiveSemesterId ?? state.valueOrNull?.viewingSemesterId,
      );
      if (!_disposed) state = AsyncData(next);
      await _resyncActiveReminders(next.activeSemester);
      return res;
    }, bumpsEpoch: true);
  }

  Future<void> unarchiveSemester(String semesterId) async {
    await _mutex.runExclusive(() async {
      await _db.unarchiveSemester(semesterId);
      final next = await _loadState(
        preserveViewingId: state.valueOrNull?.viewingSemesterId,
      );
      if (!_disposed) state = AsyncData(next);
      await _resyncActiveReminders(next.activeSemester);
    }, bumpsEpoch: true);
  }

  Future<SemesterDeletePreview> previewDelete(String semesterId) =>
      _db.previewDeleteSemester(semesterId);

  Future<CascadeOperationResult> deleteSemester(String semesterId) async {
    return _mutex.runExclusive(() async {
      final res = await _db.deleteSemesterCascade(semesterId);
      await _notifications.cancelForAssessments(res.affectedAssessmentIds);
      final next = await _loadState();
      if (!_disposed) state = AsyncData(next);
      await _resyncActiveReminders(next.activeSemester);
      return res;
    }, bumpsEpoch: true);
  }

  Future<void> _resyncActiveReminders(Semester activeSemester) async {
    final enabled =
        !activeSemester.isArchived &&
        (await _db.getConfig('notify_exam_reminders')) != '0';
    final activeAssessments = activeSemester.isArchived
        ? const <Assessment>[]
        : await _db.loadAssessments(semesterId: activeSemester.id);
    await _notifications.syncExamReminders(activeAssessments, enabled: enabled);
  }
}
