import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/ai/ocr_confidence_scorer.dart';
import '../core/models/models.dart';
import 'app_state.dart';
import 'auth_notifier.dart';
import 'courses_notifier.dart';
import 'radar_notifier.dart';
import 'semester_notifier.dart';
import 'settings_notifier.dart';
import 'sync_notifier.dart';

export 'app_state.dart';
export 'auth_notifier.dart';
export 'courses_notifier.dart';
export 'providers.dart';
export 'radar_notifier.dart';
export 'semester_notifier.dart';
export 'settings_notifier.dart';
export 'sync_notifier.dart';

final appControllerProvider =
    AsyncNotifierProvider<AppController, AppState>(AppController.new);

/// Zero-flicker compatibility facade aggregating the 6 focused Riverpod
/// notifiers (`semester`, `courses`, `radar`, `sync`, `settings`, `auth`)
/// so existing screens & tests continue working seamlessly as UI migrates in M4.
class AppController extends AsyncNotifier<AppState> {
  bool _disposed = false;

  @override
  Future<AppState> build() async {
    _disposed = false;
    ref.onDispose(() => _disposed = true);

    _wireListeners();

    final sem = await ref.read(semesterNotifierProvider.future);
    final settings = await ref.read(settingsNotifierProvider.future);
    final auth = await ref.read(authNotifierProvider.future);
    final courses = await ref.read(coursesNotifierProvider.future);
    final radar = await ref.read(radarNotifierProvider.future);
    final sync = await ref.read(syncNotifierProvider.future);

    return _compose(
      sem: sem,
      settings: settings,
      auth: auth,
      courses: courses,
      radar: radar,
      sync: sync,
    );
  }

  void _wireListeners() {
    ref.listen<AsyncValue<SemesterState>>(semesterNotifierProvider, (_, next) {
      final v = next.valueOrNull;
      if (v != null) {
        _patch((s) => s.copyWith(
          semesters: v.semesters,
          activeSemesterId: v.activeSemester.id,
          viewingSemesterId: v.viewingSemesterId,
          isViewingArchived: v.isViewingArchived,
        ));
      }
    });
    ref.listen<AsyncValue<CoursesState>>(coursesNotifierProvider, (_, next) {
      final v = next.valueOrNull;
      if (v != null) {
        _patch((s) => s.copyWith(
          courses: v.courses,
          slots: v.slots,
          scheduleExceptions: v.exceptions,
        ));
      }
    });
    ref.listen<AsyncValue<RadarState>>(radarNotifierProvider, (_, next) {
      final v = next.valueOrNull;
      if (v != null) {
        _patch((s) => s.copyWith(
          assessments: v.assessments,
          evidence: v.evidence,
          overrides: v.overrides,
          checklistItems: v.checklistItems,
          grades: v.grades,
          forumPosts: v.forumPosts,
          changes: v.changes,
          completedTopics: v.completedTopics,
          customEvents: v.customEvents,
        ));
      }
    });
    ref.listen<AsyncValue<SettingsState>>(settingsNotifierProvider, (_, next) {
      final v = next.valueOrNull;
      if (v != null) {
        _patch((s) => s.copyWith(
          themeMode: v.themeMode,
          calendarViewMode: v.calendarViewMode,
          aiBackendMode: v.aiBackendMode,
          edgeAiModelId: v.edgeAiModelId,
          localAiUrl: v.localAiUrl,
          localAiModel: v.localAiModel,
          hasGeminiKey: v.hasGeminiKey,
          examRemindersEnabled: v.examRemindersEnabled,
          changeAlertsEnabled: v.changeAlertsEnabled,
          quietHours: v.quietHours,
          includePreReleases: v.includePreReleases,
          autoSyncMinutes: v.autoSyncMinutes,
          minimizeToTray: v.minimizeToTray,
          icsFeedUrls: v.icsFeedUrls,
          icsSubscriptions: v.icsSubscriptions,
          onboardingDone: v.onboardingDone,
          upgradedFromV6: v.upgradedFromV6,
        ));
      }
    });
    ref.listen<AsyncValue<AuthState>>(authNotifierProvider, (_, next) {
      final v = next.valueOrNull;
      if (v != null) {
        _patch((s) => s.copyWith(
          moodleUrl: v.moodleUrl,
          moodleSiteName: v.moodleSiteName,
          clearMoodleMeta: !v.moodleConnected && v.moodleUrl == null,
          moodleConnected: v.moodleConnected,
          googleClientId: v.googleClientId,
          gmailEmail: v.gmailEmail,
          clearGoogleMeta: !v.gmailConnected && v.gmailEmail == null,
          gmailConnected: v.gmailConnected,
        ));
      }
    });
    ref.listen<AsyncValue<SyncState>>(syncNotifierProvider, (_, next) {
      final v = next.valueOrNull;
      if (v != null) {
        _patch((s) => s.copyWith(
          isSyncing: v.isSyncing,
          activeSyncSource: v.activeSyncSource,
          clearActiveSource: v.activeSyncSource == null,
          lastSyncSummary: v.lastSyncSummary,
          syncErrors: v.syncErrors,
          recentSyncRuns: v.recentRuns,
          moodleAuthExpired: v.moodleAuthExpired,
          gmailAuthExpired: v.gmailAuthExpired,
        ));
      }
    });
  }

  void _patch(AppState Function(AppState cur) fn) {
    if (_disposed) return;
    final cur = state.valueOrNull;
    if (cur == null) return;
    state = AsyncData(fn(cur));
  }

  static AppState _compose({
    required SemesterState sem,
    required SettingsState settings,
    required AuthState auth,
    required CoursesState courses,
    required RadarState radar,
    required SyncState sync,
  }) => AppState(
    semesters: sem.semesters,
    activeSemesterId: sem.activeSemester.id,
    viewingSemesterId: sem.viewingSemesterId,
    isViewingArchived: sem.isViewingArchived,
    courses: courses.courses,
    slots: courses.slots,
    scheduleExceptions: courses.exceptions,
    assessments: radar.assessments,
    evidence: radar.evidence,
    overrides: radar.overrides,
    checklistItems: radar.checklistItems,
    grades: radar.grades,
    forumPosts: radar.forumPosts,
    changes: radar.changes,
    completedTopics: radar.completedTopics,
    customEvents: radar.customEvents,
    icsFeedUrls: settings.icsFeedUrls,
    icsSubscriptions: settings.icsSubscriptions,
    themeMode: settings.themeMode,
    calendarViewMode: settings.calendarViewMode,
    aiBackendMode: settings.aiBackendMode,
    edgeAiModelId: settings.edgeAiModelId,
    localAiUrl: settings.localAiUrl,
    localAiModel: settings.localAiModel,
    hasGeminiKey: settings.hasGeminiKey,
    examRemindersEnabled: settings.examRemindersEnabled,
    changeAlertsEnabled: settings.changeAlertsEnabled,
    quietHours: settings.quietHours,
    includePreReleases: settings.includePreReleases,
    autoSyncMinutes: settings.autoSyncMinutes,
    minimizeToTray: settings.minimizeToTray,
    moodleUrl: auth.moodleUrl,
    moodleSiteName: auth.moodleSiteName,
    moodleConnected: auth.moodleConnected,
    moodleAuthExpired: sync.moodleAuthExpired,
    googleClientId: auth.googleClientId,
    gmailEmail: auth.gmailEmail,
    gmailConnected: auth.gmailConnected,
    gmailAuthExpired: sync.gmailAuthExpired,
    isSyncing: sync.isSyncing,
    activeSyncSource: sync.activeSyncSource,
    lastSyncSummary: sync.lastSyncSummary,
    syncErrors: sync.syncErrors,
    recentSyncRuns: sync.recentRuns,
    onboardingDone: settings.onboardingDone,
    upgradedFromV6: settings.upgradedFromV6,
  );

  // --- Delegated Mutations ---
  Future<void> setTheme(AppThemeMode mode) =>
      ref.read(settingsNotifierProvider.notifier).setTheme(mode);
  Future<void> setCalendarMode(CalendarViewMode mode) =>
      ref.read(settingsNotifierProvider.notifier).setCalendarMode(mode);
  Future<void> setAiMode(AiBackendMode mode) =>
      ref.read(settingsNotifierProvider.notifier).setAiMode(mode);
  Future<void> setEdgeAiModelId(String modelId) =>
      ref.read(settingsNotifierProvider.notifier).setEdgeAiModelId(modelId);
  Future<void> setExamRemindersEnabled(bool enabled) =>
      ref.read(settingsNotifierProvider.notifier).setExamRemindersEnabled(enabled);
  Future<void> setChangeAlertsEnabled(bool enabled) =>
      ref.read(settingsNotifierProvider.notifier).setChangeAlertsEnabled(enabled);
  Future<void> setAutoSyncMinutes(int minutes) =>
      ref.read(settingsNotifierProvider.notifier).setAutoSyncMinutes(minutes);
  Future<void> setMinimizeToTray(bool enabled) =>
      ref.read(settingsNotifierProvider.notifier).setMinimizeToTray(enabled);
  Future<bool> sendTestAlert() =>
      ref.read(settingsNotifierProvider.notifier).sendTestAlert();
  Future<void> saveLocalAiConfig({required String url, required String model}) =>
      ref.read(settingsNotifierProvider.notifier).saveLocalAiConfig(url: url, model: model);
  Future<void> saveGeminiApiKey(String key) =>
      ref.read(settingsNotifierProvider.notifier).saveGeminiApiKey(key);
  Future<void> clearGeminiApiKey() =>
      ref.read(settingsNotifierProvider.notifier).clearGeminiApiKey();
  Future<void> addIcsFeed(String url) =>
      ref.read(settingsNotifierProvider.notifier).addIcsFeed(url);
  Future<void> removeIcsFeed(String url) =>
      ref.read(settingsNotifierProvider.notifier).removeIcsFeed(url);
  Future<void> completeOnboarding() =>
      ref.read(settingsNotifierProvider.notifier).completeOnboarding();
  Future<void> dismissV6UpgradeBanner() =>
      ref.read(settingsNotifierProvider.notifier).dismissV6UpgradeBanner();

  Future<void> connectMoodle({required String baseUrl, required String username, required String password}) async {
    await ref.read(authNotifierProvider.notifier).connectMoodle(baseUrl: baseUrl, username: username, password: password);
    await ref.read(settingsNotifierProvider.notifier).completeOnboarding();
    await syncAllSources();
  }
  Future<void> connectMoodleWithToken({required String baseUrl, required String token}) async {
    await ref.read(authNotifierProvider.notifier).connectMoodleWithToken(baseUrl: baseUrl, token: token);
    await ref.read(settingsNotifierProvider.notifier).completeOnboarding();
    await syncAllSources();
  }
  Future<int> disconnectMoodle({bool removeMoodleOnlyItems = false}) =>
      ref.read(authNotifierProvider.notifier).disconnectMoodle(removeMoodleOnlyItems: removeMoodleOnlyItems);
  Future<void> connectGoogle({String? clientId, String? clientSecret}) async {
    await ref.read(authNotifierProvider.notifier).connectGoogle(clientId: clientId, clientSecret: clientSecret);
    await syncAllSources();
  }
  Future<int> disconnectGoogle({bool removeGmailOnlyItems = false}) =>
      ref.read(authNotifierProvider.notifier).disconnectGoogle(removeGmailOnlyItems: removeGmailOnlyItems);

  Future<void> syncAllSources() => ref.read(syncNotifierProvider.notifier).syncAllSources();
  Future<void> backupToDrive() => ref.read(syncNotifierProvider.notifier).backupToDrive();
  Future<bool> restoreFromDrive() => ref.read(syncNotifierProvider.notifier).restoreFromDrive();
  Future<void> pushDriveBackup(String token) => ref.read(syncNotifierProvider.notifier).pushDriveBackup(token);
  Future<bool> pullDriveBackup(String token) => ref.read(syncNotifierProvider.notifier).pullDriveBackup(token);
  String exportPersonalJson() => ref.read(syncNotifierProvider.notifier).exportPersonalJson();
  Future<void> importPersonalJson(String rawJson) => ref.read(syncNotifierProvider.notifier).importPersonalJson(rawJson);

  Future<void> toggleTopic(String assessmentId, String topicText) =>
      ref.read(radarNotifierProvider.notifier).toggleTopic(assessmentId, topicText);
  Future<void> markAllChangesSeen() =>
      ref.read(radarNotifierProvider.notifier).markAllChangesSeen();
  Future<void> upsertManualAssessment(Assessment assessment) => ref
      .read(radarNotifierProvider.notifier)
      .upsertManualAssessment(assessment, examRemindersEnabled: state.valueOrNull?.examRemindersEnabled ?? true);
  Future<void> deleteAssessment(String id) => ref
      .read(radarNotifierProvider.notifier)
      .deleteAssessment(id, examRemindersEnabled: state.valueOrNull?.examRemindersEnabled ?? true);

  Future<void> saveCourse(Course course) => ref.read(coursesNotifierProvider.notifier).saveCourse(course);
  Future<void> saveSlot(ScheduleSlot slot, {String? newCourseName}) =>
      ref.read(coursesNotifierProvider.notifier).saveSlot(slot, newCourseName: newCourseName);
  Future<void> deleteSlot(String id) => ref.read(coursesNotifierProvider.notifier).deleteSlot(id);
  Future<void> applyExtractedSchedule(
    ScheduleData extracted, {
    TimetableCommitMode mode = TimetableCommitMode.merge,
    bool completeOnboarding = true,
  }) async {
    await ref.read(coursesNotifierProvider.notifier).applyExtractedSchedule(extracted, mode: mode, markOnboardingDone: completeOnboarding);
    if (completeOnboarding) await ref.read(settingsNotifierProvider.notifier).completeOnboarding();
  }
}
