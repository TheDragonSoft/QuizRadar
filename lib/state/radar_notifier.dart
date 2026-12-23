import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/db/app_store.dart';
import '../core/models/models.dart';
import '../core/plan/planner.dart';
import '../platform/notifications.dart';
import 'providers.dart';
import 'semester_notifier.dart';

class RadarState {
  const RadarState({
    required this.semesterId,
    this.assessments = const [],
    this.evidence = const [],
    this.overrides = const {},
    this.checklistItems = const [],
    this.grades = const [],
    this.forumPosts = const [],
    this.changes = const [],
    this.completedTopics = const {},
    this.customEvents = const [],
  });

  final String semesterId;
  final List<Assessment> assessments;
  final List<AssessmentEvidence> evidence;
  final Map<String, AssessmentOverride> overrides;
  final List<ChecklistItem> checklistItems;
  final List<GradeItem> grades;
  final List<ForumPost> forumPosts;
  final List<ChangeEvent> changes;
  final Set<String> completedTopics;
  final List<CustomCalendarEvent> customEvents;

  RadarState copyWith({
    List<Assessment>? assessments,
    List<AssessmentEvidence>? evidence,
    Map<String, AssessmentOverride>? overrides,
    List<ChecklistItem>? checklistItems,
    List<GradeItem>? grades,
    List<ForumPost>? forumPosts,
    List<ChangeEvent>? changes,
    Set<String>? completedTopics,
    List<CustomCalendarEvent>? customEvents,
  }) => RadarState(
    semesterId: semesterId,
    assessments: assessments ?? this.assessments,
    evidence: evidence ?? this.evidence,
    overrides: overrides ?? this.overrides,
    checklistItems: checklistItems ?? this.checklistItems,
    grades: grades ?? this.grades,
    forumPosts: forumPosts ?? this.forumPosts,
    changes: changes ?? this.changes,
    completedTopics: completedTopics ?? this.completedTopics,
    customEvents: customEvents ?? this.customEvents,
  );
}

final radarNotifierProvider =
    AsyncNotifierProvider<RadarNotifier, RadarState>(RadarNotifier.new);

class RadarNotifier extends AsyncNotifier<RadarState> {
  bool _disposed = false;

  AppStore get _db => ref.read(localStoreProvider);
  NotificationService get _notifications =>
      ref.read(notificationServiceProvider);

  @override
  Future<RadarState> build() async {
    _disposed = false;
    ref.onDispose(() => _disposed = true);
    final scope = await ref.watch(
      semesterNotifierProvider.selectAsync(
        (s) => (s.viewingSemesterId, s.isViewingArchived),
      ),
    );
    return _loadForSemester(scope.$1);
  }

  Future<RadarState> _loadForSemester(String semesterId) async {
    final assessments = await _db.loadAssessments(semesterId: semesterId);
    final aIds = {for (final a in assessments) a.id};
    final allEvidence = await _db.loadEvidence();
    final evidence =
        allEvidence.where((e) => aIds.contains(e.assessmentId)).toList();
    final overrides = await _db.loadOverrides();
    final checklist = await _db.loadChecklistItems();
    final grades = await _db.loadGradeItems(semesterId: semesterId);
    final posts = await _db.loadForumPosts(semesterId: semesterId);
    final changes = await _db.loadChangeEvents();
    final topics = await _db.loadCompletedTopics();
    final customEvents = await _db.loadCustomEvents();

    return RadarState(
      semesterId: semesterId,
      assessments: assessments,
      evidence: evidence,
      overrides: overrides,
      checklistItems: checklist,
      grades: grades,
      forumPosts: posts,
      changes: changes,
      completedTopics: topics,
      customEvents: customEvents,
    );
  }

  void _guardWritable() {
    final sem = ref.read(semesterNotifierProvider).valueOrNull;
    if (sem != null && sem.isViewingArchived) {
      throw const ReadOnlyArchivedTermError();
    }
  }

  Future<RadarState> _currentState() async => state.valueOrNull ?? await future;

  Future<void> reload() async {
    final semId = (await _currentState()).semesterId;
    final next = await _loadForSemester(semId);
    if (!_disposed) state = AsyncData(next);
  }

  Future<void> toggleTopic(String assessmentId, String topicText) async {
    _guardWritable();
    final cur = await _currentState();
    final key = topicKeyFor(assessmentId, topicText);
    final next = Set<String>.from(cur.completedTopics);
    final done = !next.contains(key);
    if (done) {
      next.add(key);
    } else {
      next.remove(key);
    }
    await _db.setTopicDone(key, done);
    await _db.upsertChecklistItem(
      ChecklistItem(
        id: 'ck_$key',
        assessmentId: assessmentId,
        topicKey: key,
        text: topicText,
        isDone: done,
      ),
    );
    final items = await _db.loadChecklistItems();
    if (!_disposed) {
      state = AsyncData(
        cur.copyWith(completedTopics: next, checklistItems: items),
      );
    }
  }

  Future<void> markAllChangesSeen() async {
    final cur = await _currentState();
    await _db.markAllChangesSeen();
    if (!_disposed) {
      state = AsyncData(
        cur.copyWith(
          changes: cur.changes.map((c) => c.copyWith(seen: true)).toList(),
        ),
      );
    }
  }

  Future<void> upsertManualAssessment(
    Assessment assessment, {
    required bool examRemindersEnabled,
  }) async {
    _guardWritable();
    final cur = await _currentState();
    final scoped = assessment.copyWith(semesterId: cur.semesterId);
    await _db.upsertAssessments([scoped]);
    await reload();
    await _resyncActiveReminders(examRemindersEnabled);
  }

  Future<void> deleteAssessment(
    String id, {
    required bool examRemindersEnabled,
  }) async {
    _guardWritable();
    await _db.deleteAssessment(id);
    await _notifications.cancelForAssessments([id]);
    await reload();
    await _resyncActiveReminders(examRemindersEnabled);
  }

  Future<void> _resyncActiveReminders(bool examRemindersEnabled) async {
    final activeSem = ref.read(semesterNotifierProvider).valueOrNull?.activeSemester;
    if (activeSem == null) return;
    final enabled = examRemindersEnabled && !activeSem.isArchived;
    final list = enabled
        ? await _db.loadAssessments(semesterId: activeSem.id)
        : const <Assessment>[];
    await _notifications.syncExamReminders(list, enabled: enabled);
  }

  Future<void> saveOverride(AssessmentOverride override) async {
    _guardWritable();
    await _db.saveOverride(override);
    await reload();
  }

  Future<void> saveCustomEvent(CustomCalendarEvent event) async {
    _guardWritable();
    await _db.saveCustomEvent(event);
    await reload();
  }

  Future<void> deleteCustomEvent(String id) async {
    _guardWritable();
    await _db.deleteCustomEvent(id);
    await reload();
  }
}
