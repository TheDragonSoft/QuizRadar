import '../core/models/models.dart';
import 'app_state.dart';
import 'auth_notifier.dart';
import 'courses_notifier.dart';
import 'radar_notifier.dart';
import 'semester_notifier.dart';
import 'settings_notifier.dart';
import 'sync_state.dart';

/// Composes the unified [AppState] snapshot from the 6 focused Riverpod
/// notifiers (`semester`, `courses`, `radar`, `sync`, `settings`, `auth`).
AppState composeAppState({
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
  currentSyncSource: sync.currentSyncSource,
  activeSyncSources: sync.activeSyncSources,
  queuedSources: sync.queuedSources,
  lastSyncSummary: sync.lastSyncSummary,
  syncErrors: sync.syncErrors,
  recentSyncRuns: sync.recentRuns,
  onboardingDone: settings.onboardingDone,
  upgradedFromV6: settings.upgradedFromV6,
  schedule: ScheduleData(
    semester: sem.viewingSemester.name,
    courses: courses.courses,
    slots: courses.slots,
  ),
);
