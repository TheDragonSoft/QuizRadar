import '../connectors/ics/ics_client.dart';
import '../core/ai/edge_ai_service.dart';
import '../core/models/models.dart';
import '../core/plan/planner.dart';
import '../platform/background_sync.dart';
import '../platform/quiet_hours_config.dart';

/// Immutable composite UI state snapshot aggregated from the 6 focused
/// Riverpod notifiers (`semester`, `courses`, `radar`, `sync`, `settings`, `auth`).
class AppState {
  const AppState({
    this.semesters = const [],
    this.activeSemesterId = kDefaultSemesterId,
    this.viewingSemesterId = kDefaultSemesterId,
    this.isViewingArchived = false,
    this.courses = const [],
    this.slots = const [],
    this.scheduleExceptions = const [],
    this.assessments = const [],
    this.evidence = const [],
    this.overrides = const {},
    this.checklistItems = const [],
    this.grades = const [],
    this.forumPosts = const [],
    this.changes = const [],
    this.completedTopics = const {},
    this.customEvents = const [],
    this.icsFeedUrls = const [],
    this.icsSubscriptions = const [],
    this.themeMode = AppThemeMode.obsidianNight,
    this.calendarViewMode = CalendarViewMode.week,
    this.aiBackendMode = AiBackendMode.off,
    this.edgeAiModelId = EdgeAiService.defaultModelId,
    this.localAiUrl = 'http://localhost:11434/v1',
    this.localAiModel = 'qwen2.5vl:3b',
    this.hasGeminiKey = false,
    this.examRemindersEnabled = true,
    this.changeAlertsEnabled = true,
    this.quietHours = const QuietHoursConfig(),
    this.includePreReleases = false,
    this.autoSyncMinutes = BackgroundSyncController.defaultIntervalMinutes,
    this.minimizeToTray = true,
    this.moodleUrl,
    this.moodleSiteName,
    this.moodleConnected = false,
    this.moodleAuthExpired = false,
    this.googleClientId,
    this.gmailEmail,
    this.gmailConnected = false,
    this.gmailAuthExpired = false,
    this.isSyncing = false,
    this.activeSyncSource,
    this.currentSyncSource,
    this.activeSyncSources = const {},
    this.queuedSources = const {},
    this.lastSyncSummary,
    this.syncErrors = const [],
    this.recentSyncRuns = const [],
    this.onboardingDone = false,
    this.upgradedFromV6 = false,
    ScheduleData? schedule,
  }) : _schedule = schedule;

  final List<Semester> semesters;
  final String activeSemesterId;
  final String viewingSemesterId;
  final bool isViewingArchived;
  final List<Course> courses;
  final List<ScheduleSlot> slots;
  final List<ScheduleException> scheduleExceptions;
  final List<Assessment> assessments;
  final List<AssessmentEvidence> evidence;
  final Map<String, AssessmentOverride> overrides;
  final List<ChecklistItem> checklistItems;
  final List<GradeItem> grades;
  final List<ForumPost> forumPosts;
  final List<ChangeEvent> changes;
  final Set<String> completedTopics;
  final List<CustomCalendarEvent> customEvents;
  final List<String> icsFeedUrls;
  final List<IcsFeedSubscription> icsSubscriptions;
  final AppThemeMode themeMode;
  final CalendarViewMode calendarViewMode;
  final AiBackendMode aiBackendMode;
  final String edgeAiModelId;
  final String localAiUrl;
  final String localAiModel;
  final bool hasGeminiKey;
  final bool examRemindersEnabled;
  final bool changeAlertsEnabled;
  final QuietHoursConfig quietHours;
  final bool includePreReleases;
  final int autoSyncMinutes;
  final bool minimizeToTray;
  final String? moodleUrl;
  final String? moodleSiteName;
  final bool moodleConnected;
  final bool moodleAuthExpired;
  final String? googleClientId;
  final String? gmailEmail;
  final bool gmailConnected;
  final bool gmailAuthExpired;
  final bool isSyncing;
  final String? activeSyncSource;
  final String? currentSyncSource;
  final Set<String> activeSyncSources;
  final Set<String> queuedSources;
  final String? lastSyncSummary;
  final List<String> syncErrors;
  final List<SyncRun> recentSyncRuns;
  final bool onboardingDone;
  final bool upgradedFromV6;
  final ScheduleData? _schedule;

  static Semester? _resolveActiveSemester(List<Semester> semesters, String activeSemesterId) {
    for (final s in semesters) {
      if (s.id == activeSemesterId) return s;
    }
    return semesters.isEmpty ? null : semesters.first;
  }

  static Semester? _resolveViewingSemester(List<Semester> semesters, String activeSemesterId, String viewingSemesterId) {
    for (final s in semesters) {
      if (s.id == viewingSemesterId) return s;
    }
    return _resolveActiveSemester(semesters, activeSemesterId);
  }

  Semester? get activeSemester => _resolveActiveSemester(semesters, activeSemesterId);
  Semester? get viewingSemester => _resolveViewingSemester(semesters, activeSemesterId, viewingSemesterId);

  ScheduleData get schedule =>
      _schedule ?? ScheduleData(semester: viewingSemester?.name, courses: courses, slots: slots);

  int get unseenChangeCount => changes.where((c) => !c.seen).length;

  bool isSourceSyncing(String source) =>
      isSyncing && (activeSyncSources.contains(source) || currentSyncSource == source);

  bool isSourceQueued(String source) => queuedSources.contains(source);

  SyncRun? latestRunFor(String source) {
    for (final r in recentSyncRuns) {
      if (r.source == source) return r;
    }
    return null;
  }

  List<Assessment> radarAssessments([DateTime? ref]) => sortForRadar(assessments, ref ?? DateTime.now());
  List<ConflictAlert> conflicts([DateTime? ref]) => detectConflicts(assessments, ref ?? DateTime.now());

  AppState copyWith({
    List<Semester>? semesters,
    String? activeSemesterId,
    String? viewingSemesterId,
    bool? isViewingArchived,
    List<Course>? courses,
    List<ScheduleSlot>? slots,
    List<ScheduleException>? scheduleExceptions,
    List<Assessment>? assessments,
    List<AssessmentEvidence>? evidence,
    Map<String, AssessmentOverride>? overrides,
    List<ChecklistItem>? checklistItems,
    List<GradeItem>? grades,
    List<ForumPost>? forumPosts,
    List<ChangeEvent>? changes,
    Set<String>? completedTopics,
    List<CustomCalendarEvent>? customEvents,
    List<String>? icsFeedUrls,
    List<IcsFeedSubscription>? icsSubscriptions,
    AppThemeMode? themeMode,
    CalendarViewMode? calendarViewMode,
    AiBackendMode? aiBackendMode,
    String? edgeAiModelId,
    String? localAiUrl,
    String? localAiModel,
    bool? hasGeminiKey,
    bool? examRemindersEnabled,
    bool? changeAlertsEnabled,
    QuietHoursConfig? quietHours,
    bool? includePreReleases,
    int? autoSyncMinutes,
    bool? minimizeToTray,
    String? moodleUrl,
    String? moodleSiteName,
    bool clearMoodleMeta = false,
    bool? moodleConnected,
    bool? moodleAuthExpired,
    String? googleClientId,
    String? gmailEmail,
    bool clearGoogleMeta = false,
    bool? gmailConnected,
    bool? gmailAuthExpired,
    bool? isSyncing,
    String? activeSyncSource,
    bool clearActiveSource = false,
    String? currentSyncSource,
    bool clearCurrentSource = false,
    Set<String>? activeSyncSources,
    Set<String>? queuedSources,
    String? lastSyncSummary,
    List<String>? syncErrors,
    List<SyncRun>? recentSyncRuns,
    bool? onboardingDone,
    bool? upgradedFromV6,
  }) {
    final nextSemesters = semesters ?? this.semesters;
    final nextActiveId = activeSemesterId ?? this.activeSemesterId;
    final nextViewingId = viewingSemesterId ?? this.viewingSemesterId;
    final nextCourses = courses ?? this.courses;
    final nextSlots = slots ?? this.slots;
    final scheduleChanged =
        semesters != null || activeSemesterId != null || viewingSemesterId != null ||
        courses != null || slots != null;
    final cachedSchedule = (!scheduleChanged && _schedule != null)
        ? _schedule
        : ScheduleData(
            semester: _resolveViewingSemester(nextSemesters, nextActiveId, nextViewingId)?.name,
            courses: nextCourses,
            slots: nextSlots,
          );
    return AppState(
      semesters: nextSemesters,
      activeSemesterId: nextActiveId,
      viewingSemesterId: nextViewingId,
      isViewingArchived: isViewingArchived ?? this.isViewingArchived,
      courses: nextCourses,
      slots: nextSlots,
      scheduleExceptions: scheduleExceptions ?? this.scheduleExceptions,
      assessments: assessments ?? this.assessments,
      evidence: evidence ?? this.evidence,
      overrides: overrides ?? this.overrides,
      checklistItems: checklistItems ?? this.checklistItems,
      grades: grades ?? this.grades,
      forumPosts: forumPosts ?? this.forumPosts,
      changes: changes ?? this.changes,
      completedTopics: completedTopics ?? this.completedTopics,
      customEvents: customEvents ?? this.customEvents,
      icsFeedUrls: icsFeedUrls ?? this.icsFeedUrls,
      icsSubscriptions: icsSubscriptions ?? this.icsSubscriptions,
      themeMode: themeMode ?? this.themeMode,
      calendarViewMode: calendarViewMode ?? this.calendarViewMode,
      aiBackendMode: aiBackendMode ?? this.aiBackendMode,
      edgeAiModelId: edgeAiModelId ?? this.edgeAiModelId,
      localAiUrl: localAiUrl ?? this.localAiUrl,
      localAiModel: localAiModel ?? this.localAiModel,
      hasGeminiKey: hasGeminiKey ?? this.hasGeminiKey,
      examRemindersEnabled: examRemindersEnabled ?? this.examRemindersEnabled,
      changeAlertsEnabled: changeAlertsEnabled ?? this.changeAlertsEnabled,
      quietHours: quietHours ?? this.quietHours,
      includePreReleases: includePreReleases ?? this.includePreReleases,
      autoSyncMinutes: autoSyncMinutes ?? this.autoSyncMinutes,
      minimizeToTray: minimizeToTray ?? this.minimizeToTray,
      moodleUrl: clearMoodleMeta ? null : (moodleUrl ?? this.moodleUrl),
      moodleSiteName: clearMoodleMeta ? null : (moodleSiteName ?? this.moodleSiteName),
      moodleConnected: moodleConnected ?? this.moodleConnected,
      moodleAuthExpired: moodleAuthExpired ?? this.moodleAuthExpired,
      googleClientId: googleClientId ?? this.googleClientId,
      gmailEmail: clearGoogleMeta ? null : (gmailEmail ?? this.gmailEmail),
      gmailConnected: gmailConnected ?? this.gmailConnected,
      gmailAuthExpired: gmailAuthExpired ?? this.gmailAuthExpired,
      isSyncing: isSyncing ?? this.isSyncing,
      activeSyncSource: clearActiveSource ? null : (activeSyncSource ?? this.activeSyncSource),
      currentSyncSource: clearCurrentSource ? null : (currentSyncSource ?? this.currentSyncSource),
      activeSyncSources: activeSyncSources ?? this.activeSyncSources,
      queuedSources: queuedSources ?? this.queuedSources,
      lastSyncSummary: lastSyncSummary ?? this.lastSyncSummary,
      syncErrors: syncErrors ?? this.syncErrors,
      recentSyncRuns: recentSyncRuns ?? this.recentSyncRuns,
      onboardingDone: onboardingDone ?? this.onboardingDone,
      upgradedFromV6: upgradedFromV6 ?? this.upgradedFromV6,
      schedule: cachedSchedule,
    );
  }
}
