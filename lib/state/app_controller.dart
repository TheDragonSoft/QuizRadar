import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../connectors/drive_sync/drive_backup.dart';
import '../connectors/gmail/gmail_client.dart';
import '../connectors/ics/ics_client.dart';
import '../connectors/moodle/moodle_client.dart';
import '../core/ai/edge_ai_service.dart';
import '../core/ai/vision_extractor.dart';
import '../core/db/app_store.dart';
import '../core/diff/diff_engine.dart';
import '../core/models/models.dart';
import '../core/plan/planner.dart';
import '../platform/background_sync.dart';
import '../platform/desktop_tray.dart';
import '../platform/google_oauth.dart';
import '../platform/notifications.dart';
import '../platform/secure_store.dart';
import '../theme/tokens.dart';

class AppState {
  const AppState({
    this.courses = const [],
    this.slots = const [],
    this.assessments = const [],
    this.grades = const [],
    this.forumPosts = const [],
    this.changes = const [],
    this.completedTopics = const {},
    this.customEvents = const [],
    this.icsFeedUrls = const [],
    this.themeMode = AppThemeMode.obsidianNight,
    this.calendarViewMode = CalendarViewMode.week,
    this.aiBackendMode = AiBackendMode.off,
    this.edgeAiModelId = EdgeAiService.defaultModelId,
    this.localAiUrl = 'http://localhost:11434/v1',
    this.localAiModel = 'qwen2.5vl:3b',
    this.hasGeminiKey = false,
    this.examRemindersEnabled = true,
    this.changeAlertsEnabled = true,
    this.autoSyncMinutes = BackgroundSyncController.defaultIntervalMinutes,
    this.minimizeToTray = true,
    this.moodleUrl,
    this.moodleSiteName,
    this.moodleConnected = false,
    this.googleClientId,
    this.gmailEmail,
    this.gmailConnected = false,
    this.isSyncing = false,
    this.lastSyncSummary,
    this.syncErrors = const [],
    this.onboardingDone = false,
  });

  final List<Course> courses;
  final List<ScheduleSlot> slots;
  final List<Assessment> assessments;
  final List<GradeItem> grades;
  final List<ForumPost> forumPosts;
  final List<ChangeEvent> changes;
  final Set<String> completedTopics;
  final List<CustomCalendarEvent> customEvents;
  final List<String> icsFeedUrls;
  final AppThemeMode themeMode;
  final CalendarViewMode calendarViewMode;
  final AiBackendMode aiBackendMode;
  final String edgeAiModelId;
  final String localAiUrl;
  final String localAiModel;
  final bool hasGeminiKey;
  final bool examRemindersEnabled;
  final bool changeAlertsEnabled;
  final int autoSyncMinutes;
  final bool minimizeToTray;
  final String? moodleUrl;
  final String? moodleSiteName;
  final bool moodleConnected;
  final String? googleClientId;
  final String? gmailEmail;
  final bool gmailConnected;
  final bool isSyncing;
  final String? lastSyncSummary;
  final List<String> syncErrors;
  final bool onboardingDone;

  ScheduleData get schedule => ScheduleData(courses: courses, slots: slots);

  int get unseenChangeCount => changes.where((c) => !c.seen).length;

  List<Assessment> radarAssessments([DateTime? ref]) =>
      sortForRadar(assessments, ref ?? DateTime.now());

  List<ConflictAlert> conflicts([DateTime? ref]) =>
      detectConflicts(assessments, ref ?? DateTime.now());

  AppState copyWith({
    List<Course>? courses,
    List<ScheduleSlot>? slots,
    List<Assessment>? assessments,
    List<GradeItem>? grades,
    List<ForumPost>? forumPosts,
    List<ChangeEvent>? changes,
    Set<String>? completedTopics,
    List<CustomCalendarEvent>? customEvents,
    List<String>? icsFeedUrls,
    AppThemeMode? themeMode,
    CalendarViewMode? calendarViewMode,
    AiBackendMode? aiBackendMode,
    String? edgeAiModelId,
    String? localAiUrl,
    String? localAiModel,
    bool? hasGeminiKey,
    bool? examRemindersEnabled,
    bool? changeAlertsEnabled,
    int? autoSyncMinutes,
    bool? minimizeToTray,
    String? moodleUrl,
    String? moodleSiteName,
    bool clearMoodleMeta = false,
    bool? moodleConnected,
    String? googleClientId,
    String? gmailEmail,
    bool clearGoogleMeta = false,
    bool? gmailConnected,
    bool? isSyncing,
    String? lastSyncSummary,
    List<String>? syncErrors,
    bool? onboardingDone,
  }) => AppState(
    courses: courses ?? this.courses,
    slots: slots ?? this.slots,
    assessments: assessments ?? this.assessments,
    grades: grades ?? this.grades,
    forumPosts: forumPosts ?? this.forumPosts,
    changes: changes ?? this.changes,
    completedTopics: completedTopics ?? this.completedTopics,
    customEvents: customEvents ?? this.customEvents,
    icsFeedUrls: icsFeedUrls ?? this.icsFeedUrls,
    themeMode: themeMode ?? this.themeMode,
    calendarViewMode: calendarViewMode ?? this.calendarViewMode,
    aiBackendMode: aiBackendMode ?? this.aiBackendMode,
    edgeAiModelId: edgeAiModelId ?? this.edgeAiModelId,
    localAiUrl: localAiUrl ?? this.localAiUrl,
    localAiModel: localAiModel ?? this.localAiModel,
    hasGeminiKey: hasGeminiKey ?? this.hasGeminiKey,
    examRemindersEnabled: examRemindersEnabled ?? this.examRemindersEnabled,
    changeAlertsEnabled: changeAlertsEnabled ?? this.changeAlertsEnabled,
    autoSyncMinutes: autoSyncMinutes ?? this.autoSyncMinutes,
    minimizeToTray: minimizeToTray ?? this.minimizeToTray,
    moodleUrl: clearMoodleMeta ? null : (moodleUrl ?? this.moodleUrl),
    moodleSiteName:
        clearMoodleMeta ? null : (moodleSiteName ?? this.moodleSiteName),
    moodleConnected: moodleConnected ?? this.moodleConnected,
    googleClientId: googleClientId ?? this.googleClientId,
    gmailEmail: clearGoogleMeta ? null : (gmailEmail ?? this.gmailEmail),
    gmailConnected: gmailConnected ?? this.gmailConnected,
    isSyncing: isSyncing ?? this.isSyncing,
    lastSyncSummary: lastSyncSummary ?? this.lastSyncSummary,
    syncErrors: syncErrors ?? this.syncErrors,
    onboardingDone: onboardingDone ?? this.onboardingDone,
  );
}

final localStoreProvider = Provider<AppStore>((ref) {
  throw UnimplementedError('AppStore must be overridden in ProviderScope');
});

final secureStoreProvider = Provider<SecureSecretStore>(
  (ref) => SecureSecretStore(),
);

final edgeAiServiceProvider = Provider<EdgeAiService>(
  (ref) => EdgeAiService(),
);

final notificationServiceProvider = Provider<NotificationService>(
  (ref) => NotificationService(),
);

final desktopTrayServiceProvider = Provider<DesktopTrayService>((ref) {
  final service = DesktopTrayService();
  ref.onDispose(service.dispose);
  return service;
});

final appControllerProvider =
    AsyncNotifierProvider<AppController, AppState>(AppController.new);

class AppController extends AsyncNotifier<AppState> {
  final _moodle = MoodleClient();
  final _gmail = GmailClient();
  final _ics = IcsFeedClient();
  final _drive = DriveAppDataSync();
  final _googleAuth = GoogleOAuthClient();
  final _diff = const DiffEngine();

  AppStore get _db => ref.read(localStoreProvider);
  SecureSecretStore get _secrets => ref.read(secureStoreProvider);
  NotificationService get _notifications =>
      ref.read(notificationServiceProvider);

  @override
  Future<AppState> build() async {
    var courses = await _db.loadCourses();
    final colorized = assignDistinctCourseColors(courses);
    if (_colorsChanged(courses, colorized)) {
      await _db.saveCourses(colorized);
      courses = colorized;
    }
    final slots = await _db.loadSlots();
    final assessments = await _db.loadAssessments();
    final grades = await _db.loadGradeItems();
    final forumPosts = await _db.loadForumPosts();
    final changes = await _db.loadChangeEvents();
    final topics = await _db.loadCompletedTopics();
    final customEvents = await _db.loadCustomEvents();

    final theme = AppThemeMode.fromString(await _db.getConfig('theme_mode'));
    final calMode =
        CalendarViewMode.fromString(await _db.getConfig('calendar_mode'));
    final aiMode = AiBackendMode.fromString(await _db.getConfig('ai_mode'));
    final edgeModelId =
        await _db.getConfig('edge_ai_model_id') ?? EdgeAiService.defaultModelId;
    final localAiUrl =
        await _db.getConfig('local_ai_url') ?? 'http://localhost:11434/v1';
    final localAiModel =
        await _db.getConfig('local_ai_model') ?? 'qwen2.5vl:3b';
    final examRemindersEnabled =
        (await _db.getConfig('notify_exam_reminders')) != '0';
    final changeAlertsEnabled =
        (await _db.getConfig('notify_change_alerts')) != '0';
    final autoSyncMinutes = BackgroundSyncController.normalizeInterval(
      int.tryParse((await _db.getConfig('auto_sync_minutes')) ?? ''),
    );
    final minimizeToTray = (await _db.getConfig('minimize_to_tray')) != '0';
    final moodleUrl = await _db.getConfig('moodle_url');
    final moodleSiteName = await _db.getConfig('moodle_site_name');
    final googleClientId = await _db.getConfig('google_client_id');
    final gmailEmail = await _db.getConfig('gmail_email');
    final onboardingDone = (await _db.getConfig('onboarding_done')) == '1';
    final rawFeeds = await _db.getConfig('ics_feeds');
    final icsFeeds = _safeStringList(rawFeeds);

    final hasMoodleToken =
        (await _secrets.readMoodleToken())?.isNotEmpty ?? false;
    final hasGmailToken =
        ((await _secrets.readGmailAccessToken())?.isNotEmpty ?? false) ||
        ((await _secrets.readGmailRefreshToken())?.isNotEmpty ?? false);
    final hasGeminiKey =
        (await _secrets.readGeminiApiKey())?.isNotEmpty ?? false;

    return AppState(
      courses: courses,
      slots: slots,
      assessments: assessments,
      grades: grades,
      forumPosts: forumPosts,
      changes: changes,
      completedTopics: topics,
      customEvents: customEvents,
      icsFeedUrls: icsFeeds,
      themeMode: theme,
      calendarViewMode: calMode,
      aiBackendMode: aiMode,
      edgeAiModelId: edgeModelId,
      localAiUrl: localAiUrl,
      localAiModel: localAiModel,
      hasGeminiKey: hasGeminiKey,
      examRemindersEnabled: examRemindersEnabled,
      changeAlertsEnabled: changeAlertsEnabled,
      autoSyncMinutes: autoSyncMinutes,
      minimizeToTray: minimizeToTray,
      moodleUrl: moodleUrl,
      moodleSiteName: moodleSiteName,
      moodleConnected: hasMoodleToken && (moodleUrl?.isNotEmpty ?? false),
      googleClientId: googleClientId,
      gmailEmail: gmailEmail,
      gmailConnected: hasGmailToken,
      onboardingDone: onboardingDone || courses.isNotEmpty || hasMoodleToken,
    );
  }

  Future<void> setTheme(AppThemeMode mode) async {
    await _db.setConfig('theme_mode', mode.name);
    state = AsyncData((state.value ?? const AppState()).copyWith(themeMode: mode));
  }

  Future<void> setCalendarMode(CalendarViewMode mode) async {
    await _db.setConfig('calendar_mode', mode.name);
    state = AsyncData(
      (state.value ?? const AppState()).copyWith(calendarViewMode: mode),
    );
  }

  Future<void> setAiMode(AiBackendMode mode) async {
    await _db.setConfig('ai_mode', mode.name);
    state = AsyncData(
      (state.value ?? const AppState()).copyWith(aiBackendMode: mode),
    );
  }

  Future<void> setEdgeAiModelId(String modelId) async {
    await _db.setConfig('edge_ai_model_id', modelId);
    state = AsyncData(
      (state.value ?? const AppState()).copyWith(edgeAiModelId: modelId),
    );
  }

  Future<void> setExamRemindersEnabled(bool enabled) async {
    if (enabled) {
      await _notifications.requestPermission();
    }
    await _db.setConfig('notify_exam_reminders', enabled ? '1' : '0');
    final next = (state.value ?? const AppState())
        .copyWith(examRemindersEnabled: enabled);
    state = AsyncData(next);
    await _notifications.syncExamReminders(next.assessments, enabled: enabled);
  }

  Future<void> setChangeAlertsEnabled(bool enabled) async {
    if (enabled) {
      await _notifications.requestPermission();
    }
    await _db.setConfig('notify_change_alerts', enabled ? '1' : '0');
    state = AsyncData(
      (state.value ?? const AppState()).copyWith(changeAlertsEnabled: enabled),
    );
  }

  Future<void> setAutoSyncMinutes(int minutes) async {
    final normalized = BackgroundSyncController.normalizeInterval(minutes);
    await _db.setConfig('auto_sync_minutes', normalized.toString());
    state = AsyncData(
      (state.value ?? const AppState()).copyWith(autoSyncMinutes: normalized),
    );
  }

  Future<void> setMinimizeToTray(bool enabled) async {
    await _db.setConfig('minimize_to_tray', enabled ? '1' : '0');
    state = AsyncData(
      (state.value ?? const AppState()).copyWith(minimizeToTray: enabled),
    );
  }

  Future<bool> sendTestAlert() => _notifications.sendTestAlert();

  Future<void> saveLocalAiConfig({
    required String url,
    required String model,
  }) async {
    final cleanUrl = VisionExtractor.validateLocalEndpoint(url);
    final cleanModel = model.trim();
    if (cleanModel.isEmpty) {
      throw ArgumentError('Enter a Local AI vision model name.');
    }
    await _db.setConfig('local_ai_url', cleanUrl);
    await _db.setConfig('local_ai_model', cleanModel);
    state = AsyncData(
      (state.value ?? const AppState()).copyWith(
        localAiUrl: cleanUrl,
        localAiModel: cleanModel,
      ),
    );
  }

  Future<void> saveGeminiApiKey(String key) async {
    final clean = key.trim();
    if (clean.isEmpty) return;
    await _secrets.writeGeminiApiKey(clean);
    state = AsyncData(
      (state.value ?? const AppState()).copyWith(hasGeminiKey: true),
    );
  }

  Future<void> clearGeminiApiKey() async {
    await _secrets.clearGeminiApiKey();
    state = AsyncData(
      (state.value ?? const AppState()).copyWith(hasGeminiKey: false),
    );
  }

  Future<void> connectGoogle({
    String? clientId,
    String? clientSecret,
  }) async {
    final trimmed = (clientId ?? '').trim();
    final defaultId = GoogleOAuthClient.platformDefaultClientId;
    final cleanId = trimmed.isNotEmpty ? trimmed : defaultId;
    final useDefaultDesktopSecret =
        !Platform.isAndroid &&
        clientSecret == null &&
        cleanId == GoogleOAuthClient.defaultClientId &&
        GoogleOAuthClient.defaultClientSecret.isNotEmpty;
    final effectiveSecret = Platform.isAndroid
        ? null
        : (useDefaultDesktopSecret
              ? GoogleOAuthClient.defaultClientSecret
              : clientSecret);

    final pair = await _googleAuth.signIn(
      clientId: cleanId,
      clientSecret: effectiveSecret,
    );
    await _db.setConfig('google_client_id', cleanId);
    await _persistGoogleTokenPair(pair);
    String? email;
    try {
      email = await _gmail.fetchProfileEmail(pair.accessToken);
      if (email != null && email.isNotEmpty) {
        await _db.setConfig('gmail_email', email);
      }
    } catch (_) {
      // Transient profile fetch error should not drop the newly authorized session.
    }
    final latest = state.value ?? const AppState();
    state = AsyncData(
      latest.copyWith(
        googleClientId: cleanId,
        gmailEmail: email,
        gmailConnected: true,
      ),
    );
    await syncAllSources();
  }

  Future<void> _persistGoogleTokenPair(GoogleTokenPair pair) async {
    await _secrets.writeGmailAccessToken(pair.accessToken);
    if (pair.refreshToken != null && pair.refreshToken!.isNotEmpty) {
      await _secrets.writeGmailRefreshToken(pair.refreshToken!);
    }
    if (pair.expiresInSeconds != null && pair.expiresInSeconds! > 0) {
      final exp = (DateTime.now().millisecondsSinceEpoch ~/ 1000) +
          pair.expiresInSeconds!;
      await _secrets.writeGmailExpiresAtEpoch(exp);
    }
  }

  Future<void> disconnectGoogle() async {
    await _secrets.clearGmailTokens();
    await _db.deleteConfig('gmail_email');
    await _db.deleteConfig('gmail_last_epoch');
    await _db.deleteConfig('gmail_seen_ids');
    await _db.deleteConfig('gmail_baseline_done');
    state = AsyncData(
      (state.value ?? const AppState()).copyWith(
        gmailConnected: false,
        clearGoogleMeta: true,
      ),
    );
  }

  Future<String> _requireGoogleAccessToken({bool forceRefresh = false}) async {
    final nowEpoch = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final expiresAt = await _secrets.readGmailExpiresAtEpoch();
    final isExpired = expiresAt != null && nowEpoch >= (expiresAt - 120);
    final existing = await _secrets.readGmailAccessToken();
    if (!forceRefresh && !isExpired && existing != null && existing.isNotEmpty) {
      return existing;
    }
    final refresh = await _secrets.readGmailRefreshToken();
    final storedId = (state.value?.googleClientId ?? '').trim();
    final clientId = storedId.isNotEmpty
        ? storedId
        : GoogleOAuthClient.platformDefaultClientId;
    final effectiveSecret =
        !Platform.isAndroid &&
            clientId == GoogleOAuthClient.defaultClientId &&
            GoogleOAuthClient.defaultClientSecret.isNotEmpty
        ? GoogleOAuthClient.defaultClientSecret
        : null;
    if (refresh != null && refresh.isNotEmpty && clientId.isNotEmpty) {
      final pair = await _googleAuth.refreshAccessToken(
        clientId: clientId,
        refreshToken: refresh,
        clientSecret: effectiveSecret,
      );
      await _persistGoogleTokenPair(pair);
      return pair.accessToken;
    }
    if (!forceRefresh && existing != null && existing.isNotEmpty) {
      return existing;
    }
    throw StateError('Google session expired. Reconnect in Settings.');
  }

  Future<void> backupToDrive() async {
    final token = await _requireGoogleAccessToken();
    await pushDriveBackup(token);
  }

  Future<bool> restoreFromDrive() async {
    final token = await _requireGoogleAccessToken();
    return pullDriveBackup(token);
  }

  String exportPersonalJson() {
    final cur = state.value ?? const AppState();
    final payload = PersonalBackupPayload(
      schemaVersion: PersonalBackupPayload.currentSchema,
      updatedAtIso: DateTime.now().toUtc().toIso8601String(),
      schedule: cur.schedule,
      completedTopicKeys: cur.completedTopics.toList(),
      customEvents: cur.customEvents,
      themeMode: cur.themeMode,
    );
    return const JsonEncoder.withIndent('  ').convert(payload.toJson());
  }

  Future<void> importPersonalJson(String rawJson) async {
    final map = jsonDecode(rawJson) as Map<String, dynamic>;
    final payload = PersonalBackupPayload.fromJson(map);
    await _db.saveCourses(payload.schedule.courses);
    await _db.replaceAllSlots(payload.schedule.slots);
    for (final k in payload.completedTopicKeys) {
      await _db.setTopicDone(k, true);
    }
    for (final ev in payload.customEvents) {
      await _db.saveCustomEvent(ev);
    }
    await _db.setConfig('theme_mode', payload.themeMode.name);
    ref.invalidateSelf();
  }

  Future<void> completeOnboarding() async {
    await _db.setConfig('onboarding_done', '1');
    state = AsyncData(
      (state.value ?? const AppState()).copyWith(onboardingDone: true),
    );
  }

  Future<void> connectMoodle({
    required String baseUrl,
    required String username,
    required String password,
  }) async {
    final cleanUrl = MoodleClient.normalizeBaseUrl(baseUrl);
    final token = await _moodle.loginWithPassword(
      baseUrl: cleanUrl,
      username: username,
      password: password,
    );
    final info = await _moodle.fetchSiteInfo(baseUrl: cleanUrl, token: token);
    await _secrets.writeMoodleToken(token);
    await _db.setConfig('moodle_url', cleanUrl);
    await _db.setConfig('moodle_site_name', info.siteName);
    await _db.setConfig('moodle_user_id', info.userId.toString());
    await _db.setConfig('onboarding_done', '1');

    state = AsyncData(
      (state.value ?? const AppState()).copyWith(
        moodleUrl: cleanUrl,
        moodleSiteName: info.siteName,
        moodleConnected: true,
        onboardingDone: true,
      ),
    );
    await syncAllSources();
  }

  Future<void> disconnectMoodle() async {
    await _secrets.clearMoodleToken();
    await _db.deleteConfig('moodle_url');
    await _db.deleteConfig('moodle_site_name');
    await _db.deleteConfig('moodle_user_id');
    await _db.deleteConfig('moodle_baseline_done');
    state = AsyncData(
      (state.value ?? const AppState()).copyWith(
        moodleConnected: false,
        clearMoodleMeta: true,
      ),
    );
  }

  Future<void> addIcsFeed(String url) async {
    final clean = url.trim();
    if (!clean.startsWith('https://')) {
      throw ArgumentError('Calendar feed URL must start with https://');
    }
    final cur = state.value ?? const AppState();
    final next = {...cur.icsFeedUrls, clean}.take(IcsFeedClient.maxFeeds).toList();
    await _db.setConfig('ics_feeds', jsonEncode(next));
    state = AsyncData(cur.copyWith(icsFeedUrls: next));
  }

  Future<void> removeIcsFeed(String url) async {
    final cur = state.value ?? const AppState();
    final next = cur.icsFeedUrls.where((u) => u != url).toList();
    await _db.setConfig('ics_feeds', jsonEncode(next));
    state = AsyncData(cur.copyWith(icsFeedUrls: next));
  }

  Future<void> syncAllSources() async {
    final startState = state.value ?? const AppState();
    if (startState.isSyncing) return;
    state = AsyncData(
      startState.copyWith(isSyncing: true, syncErrors: const []),
    );

    final nowUtc = DateTime.now().toUtc();
    final errors = <String>[];
    final newChanges = <ChangeEvent>[];

    try {
      // 1. Moodle
      final moodleToken = await _secrets.readMoodleToken();
      final moodleUrl = startState.moodleUrl;
      if (moodleToken != null && moodleToken.isNotEmpty && moodleUrl != null) {
        try {
          final isBaseline =
              (await _db.getConfig('moodle_baseline_done')) != '1';
          final uidStr = await _db.getConfig('moodle_user_id');
          final prevMoodleAssess = startState.assessments
              .where((a) => a.source == AssessmentSource.moodle)
              .toList();
          final payload = await _moodle.syncAll(
            baseUrl: moodleUrl,
            token: moodleToken,
            existingSchedule: startState.schedule,
            nowUtc: nowUtc,
            cachedUserId: int.tryParse(uidStr ?? ''),
            previousSubmissionStatuses: {
              for (final a in prevMoodleAssess) a.id: a.submissionStatus,
            },
          );
          errors.addAll(payload.errors);

          if (payload.courses.isNotEmpty) {
            await _db.saveCourses(payload.courses);
          }
          final diffs = _diff.diffMoodle(
            isBaseline: isBaseline,
            nowUtc: nowUtc,
            previousAssessments: prevMoodleAssess,
            nextAssessments: payload.assessments,
            previousGrades: startState.grades,
            nextGrades: payload.grades,
            previousPosts: startState.forumPosts,
            nextPosts: payload.forumPosts,
          );
          newChanges.addAll(diffs);

          await _db.upsertAssessments(payload.assessments);
          await _db.upsertGradeItems(payload.grades);
          await _db.upsertForumPosts(payload.forumPosts);
          // Only mark baseline complete when Moodle actually synced courses cleanly.
          if (payload.courses.isNotEmpty && payload.errors.isEmpty) {
            await _db.setConfig('moodle_baseline_done', '1');
          }
        } catch (e) {
          errors.add('Moodle sync failed: $e');
        }
      }

      // 2. Gmail (when connected — refreshes expired access token automatically)
      if ((state.value ?? startState).gmailConnected) {
        try {
          final gmailToken = await _requireGoogleAccessToken();
          final isBaseline =
              (await _db.getConfig('gmail_baseline_done')) != '1';
          final lastEpoch =
              int.tryParse(await _db.getConfig('gmail_last_epoch') ?? '');
          final seenIds = _safeStringList(await _db.getConfig('gmail_seen_ids'));
          final freshCourses = await _db.loadCourses();
          final freshSlots = await _db.loadSlots();
          final res = await _gmail.syncAcademic(
            accessToken: gmailToken,
            schedule: ScheduleData(courses: freshCourses, slots: freshSlots),
            nowUtc: nowUtc,
            studentEmail: startState.gmailEmail,
            lastCheckedEpoch: lastEpoch,
            previousSeenIds: seenIds,
            isBaseline: isBaseline,
          );
          // Skip cursor writes if the user disconnected Google mid-sync.
          if ((state.value ?? startState).gmailConnected) {
            errors.addAll(res.payload.errors);
            await _db.upsertAssessments(res.payload.assessments);
            newChanges.addAll(res.newChangeEvents);
            if (res.payload.errors.isEmpty) {
              await _db.setConfig('gmail_last_epoch', res.checkedEpoch.toString());
              await _db.setConfig('gmail_seen_ids', jsonEncode(res.seenIds));
              await _db.setConfig('gmail_baseline_done', '1');
            }
          }
        } catch (e) {
          errors.add('Gmail sync failed: $e');
        }
      }

      // 3. ICS feeds
      final latestFeeds = (state.value ?? startState).icsFeedUrls;
      if (latestFeeds.isNotEmpty) {
        final freshCourses = await _db.loadCourses();
        final freshSlots = await _db.loadSlots();
        final icsPayload = await _ics.syncFeeds(
          feedUrls: latestFeeds,
          schedule: ScheduleData(courses: freshCourses, slots: freshSlots),
        );
        errors.addAll(icsPayload.errors);
        await _db.upsertAssessments(icsPayload.assessments);
      }

      if (newChanges.isNotEmpty) {
        await _db.addChangeEvents(newChanges);
      }

      var nextCourses = await _db.loadCourses();
      final colorizedCourses = assignDistinctCourseColors(nextCourses);
      if (_colorsChanged(nextCourses, colorizedCourses)) {
        await _db.saveCourses(colorizedCourses);
        nextCourses = colorizedCourses;
      }
      final nextAssessments = await _db.loadAssessments();
      final nextGrades = await _db.loadGradeItems();
      final nextPosts = await _db.loadForumPosts();
      final nextChanges = await _db.loadChangeEvents();

      // Merge onto FRESH state.value so concurrent UI mutations (theme/topics/disconnect) survive!
      final latest = state.value ?? startState;
      state = AsyncData(
        latest.copyWith(
          courses: nextCourses,
          assessments: nextAssessments,
          grades: nextGrades,
          forumPosts: nextPosts,
          changes: nextChanges,
          isSyncing: false,
          syncErrors: errors,
          lastSyncSummary: errors.isEmpty
              ? 'Synced ${nextAssessments.length} items${newChanges.isNotEmpty ? ' · ${newChanges.length} new updates' : ''}'
              : 'Synced with ${errors.length} warning(s)',
        ),
      );

      // Refresh local reminders & fire change alerts (best-effort, never fails sync).
      await _notifications.syncExamReminders(
        nextAssessments,
        enabled: latest.examRemindersEnabled,
      );
      await _notifications.notifyNewChanges(
        newChanges,
        enabled: latest.changeAlertsEnabled,
      );
    } catch (e) {
      final latest = state.value ?? startState;
      state = AsyncData(
        latest.copyWith(
          isSyncing: false,
          syncErrors: [...errors, 'Sync error: $e'],
        ),
      );
    } finally {
      final latest = state.value;
      if (latest != null && latest.isSyncing) {
        state = AsyncData(latest.copyWith(isSyncing: false));
      }
    }
  }

  Future<void> toggleTopic(String assessmentId, String topicText) async {
    final cur = state.value ?? const AppState();
    final key = topicKeyFor(assessmentId, topicText);
    final next = Set<String>.from(cur.completedTopics);
    final done = !next.contains(key);
    if (done) {
      next.add(key);
    } else {
      next.remove(key);
    }
    await _db.setTopicDone(key, done);
    state = AsyncData(cur.copyWith(completedTopics: next));
  }

  Future<void> markAllChangesSeen() async {
    final cur = state.value ?? const AppState();
    await _db.markAllChangesSeen();
    state = AsyncData(
      cur.copyWith(
        changes: cur.changes.map((c) => c.copyWith(seen: true)).toList(),
      ),
    );
  }

  Future<void> upsertManualAssessment(Assessment assessment) async {
    final cur = state.value ?? const AppState();
    await _db.upsertAssessments([assessment]);
    final nextAssessments = await _db.loadAssessments();
    state = AsyncData(cur.copyWith(assessments: nextAssessments));
    await _notifications.syncExamReminders(
      nextAssessments,
      enabled: cur.examRemindersEnabled,
    );
  }

  Future<void> deleteAssessment(String id) async {
    final cur = state.value ?? const AppState();
    await _db.deleteAssessment(id);
    final nextAssessments = await _db.loadAssessments();
    state = AsyncData(cur.copyWith(assessments: nextAssessments));
    await _notifications.syncExamReminders(
      nextAssessments,
      enabled: cur.examRemindersEnabled,
    );
  }

  Future<void> saveCourse(Course course) async {
    final cur = state.value ?? const AppState();
    await _db.saveCourse(course);
    state = AsyncData(cur.copyWith(courses: await _db.loadCourses()));
  }

  Future<void> saveSlot(ScheduleSlot slot, {String? newCourseName}) async {
    final startState = state.value ?? const AppState();
    final needsNewCourse = newCourseName != null &&
        newCourseName.trim().isNotEmpty &&
        startState.schedule.findCourse(slot.courseId) == null;

    if (needsNewCourse) {
      await _db.saveCourse(
        Course(id: slot.courseId, name: newCourseName.trim()),
      );
      final loaded = await _db.loadCourses();
      final colorized = assignDistinctCourseColors(loaded);
      if (_colorsChanged(loaded, colorized)) {
        await _db.saveCourses(colorized);
      }
    }

    await _db.saveSlot(slot);
    final nextCourses = await _db.loadCourses();
    final nextSlots = await _db.loadSlots();
    final latest = state.value ?? startState;
    state = AsyncData(
      latest.copyWith(courses: nextCourses, slots: nextSlots),
    );
  }

  Future<void> deleteSlot(String id) async {
    final startState = state.value ?? const AppState();
    await _db.deleteSlot(id);
    final nextSlots = await _db.loadSlots();
    final latest = state.value ?? startState;
    state = AsyncData(latest.copyWith(slots: nextSlots));
  }

  Future<void> applyExtractedSchedule(ScheduleData extracted) async {
    final cur = state.value ?? const AppState();
    final existingById = {for (final c in cur.courses) c.id: c};
    final mergedCourses = <Course>[];
    for (final c in extracted.courses) {
      final prev = existingById[c.id];
      if (prev != null) {
        mergedCourses.add(
          prev.copyWith(
            name: c.name.isNotEmpty && c.name != c.id ? c.name : prev.name,
            colorHex: prev.colorHex != kDefaultCourseColorHex
                ? prev.colorHex
                : c.colorHex,
          ),
        );
      } else {
        mergedCourses.add(c);
      }
    }
    await _db.saveCourses(mergedCourses);
    var allCourses = await _db.loadCourses();
    final colorized = assignDistinctCourseColors(allCourses);
    if (_colorsChanged(allCourses, colorized)) {
      await _db.saveCourses(colorized);
      allCourses = colorized;
    }
    await _db.replaceAllSlots(extracted.slots);
    await _db.setConfig('onboarding_done', '1');
    state = AsyncData(
      cur.copyWith(
        courses: allCourses,
        slots: await _db.loadSlots(),
        onboardingDone: true,
      ),
    );
  }

  static bool _colorsChanged(List<Course> before, List<Course> after) {
    if (before.length != after.length) return true;
    for (var i = 0; i < before.length; i++) {
      if (before[i].colorHex != after[i].colorHex) return true;
    }
    return false;
  }

  Future<void> pushDriveBackup(String googleAccessToken) async {
    final cur = state.value ?? const AppState();
    await _drive.push(
      accessToken: googleAccessToken,
      payload: PersonalBackupPayload(
        schemaVersion: PersonalBackupPayload.currentSchema,
        updatedAtIso: DateTime.now().toUtc().toIso8601String(),
        schedule: cur.schedule,
        completedTopicKeys: cur.completedTopics.toList(),
        customEvents: cur.customEvents,
        themeMode: cur.themeMode,
      ),
    );
  }

  Future<bool> pullDriveBackup(String googleAccessToken) async {
    final payload = await _drive.pull(accessToken: googleAccessToken);
    if (payload == null) return false;
    await _db.saveCourses(payload.schedule.courses);
    await _db.replaceAllSlots(payload.schedule.slots);
    for (final k in payload.completedTopicKeys) {
      await _db.setTopicDone(k, true);
    }
    for (final ev in payload.customEvents) {
      await _db.saveCustomEvent(ev);
    }
    await _db.setConfig('theme_mode', payload.themeMode.name);
    ref.invalidateSelf();
    return true;
  }

  static List<String> _safeStringList(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) return decoded.map((e) => e.toString()).toList();
    } catch (_) {}
    return const [];
  }
}
