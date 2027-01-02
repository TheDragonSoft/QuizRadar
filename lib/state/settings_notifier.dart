import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../connectors/ics/ics_client.dart';
import '../core/ai/edge_ai_service.dart';
import '../core/ai/vision_extractor.dart';
import '../core/db/app_store.dart';
import '../core/models/models.dart';
import '../platform/background_sync.dart';
import '../platform/notifications.dart';
import '../platform/secure_store.dart';
import 'providers.dart';
import 'semester_notifier.dart';
import 'settings_state.dart';

export 'settings_state.dart';

final settingsNotifierProvider =
    AsyncNotifierProvider<SettingsNotifier, SettingsState>(
      SettingsNotifier.new,
    );

class SettingsNotifier extends AsyncNotifier<SettingsState> {
  bool _disposed = false;

  AppStore get _db => ref.read(localStoreProvider);
  SecureSecretStore get _secrets => ref.read(secureStoreProvider);
  NotificationService get _notifications =>
      ref.read(notificationServiceProvider);

  @override
  Future<SettingsState> build() async {
    _disposed = false;
    ref.onDispose(() => _disposed = true);

    final theme = AppThemeMode.fromString(await _db.getConfig('theme_mode'));
    final calMode = CalendarViewMode.fromString(
      await _db.getConfig('calendar_mode'),
    );
    final aiMode = AiBackendMode.fromString(await _db.getConfig('ai_mode'));
    final edgeModelId =
        await _db.getConfig('edge_ai_model_id') ?? EdgeAiService.defaultModelId;
    final localAiUrl =
        await _db.getConfig('local_ai_url') ?? 'http://localhost:11434/v1';
    final localAiModel =
        await _db.getConfig('local_ai_model') ?? 'qwen2.5vl:3b';
    final examReminders = (await _db.getConfig('notify_exam_reminders')) != '0';
    final changeAlerts = (await _db.getConfig('notify_change_alerts')) != '0';
    final quietHours = QuietHoursConfig.decodeOrDefault(await _db.getConfig('quiet_hours_json'));
    final includePre = (await _db.getConfig('include_pre_releases')) == '1';
    final autoSync = BackgroundSyncController.normalizeInterval(
      int.tryParse((await _db.getConfig('auto_sync_minutes')) ?? ''),
    );
    final minimize = (await _db.getConfig('minimize_to_tray')) != '0';
    final icsSubs = IcsFeedSubscription.decodeList(
      await _db.getConfig('ics_subscriptions'),
      legacyUrlsRaw: await _db.getConfig('ics_feeds'),
    );
    final upgraded = (await _db.getConfig('upgradedFromV6')) == 'true';
    final hasGeminiKey =
        (await _secrets.readGeminiApiKey())?.isNotEmpty ?? false;
    final onboardingFlag = (await _db.getConfig('onboarding_done')) == '1' ||
        (await _db.getConfig('onboardingDone')) == 'true';

    return SettingsState(
      themeMode: theme,
      calendarViewMode: calMode,
      aiBackendMode: aiMode,
      edgeAiModelId: edgeModelId,
      localAiUrl: localAiUrl,
      localAiModel: localAiModel,
      hasGeminiKey: hasGeminiKey,
      examRemindersEnabled: examReminders,
      changeAlertsEnabled: changeAlerts,
      quietHours: quietHours,
      includePreReleases: includePre,
      autoSyncMinutes: autoSync,
      minimizeToTray: minimize,
      icsSubscriptions: icsSubs,
      onboardingDone: onboardingFlag,
      upgradedFromV6: upgraded,
    );
  }

  void _patch(SettingsState Function(SettingsState s) update) {
    if (_disposed) return;
    state = AsyncData(update(state.valueOrNull ?? const SettingsState()));
  }

  Future<void> setTheme(AppThemeMode mode) async {
    await _db.setConfig('theme_mode', mode.name);
    _patch((s) => s.copyWith(themeMode: mode));
  }

  Future<void> setCalendarMode(CalendarViewMode mode) async {
    await _db.setConfig('calendar_mode', mode.name);
    _patch((s) => s.copyWith(calendarViewMode: mode));
  }

  Future<void> setAiMode(AiBackendMode mode) async {
    await _db.setConfig('ai_mode', mode.name);
    _patch((s) => s.copyWith(aiBackendMode: mode));
  }

  Future<void> setEdgeAiModelId(String modelId) async {
    await _db.setConfig('edge_ai_model_id', modelId);
    _patch((s) => s.copyWith(edgeAiModelId: modelId));
  }

  Future<void> setExamRemindersEnabled(bool enabled) async {
    if (enabled) await _notifications.requestPermission();
    await _db.setConfig('notify_exam_reminders', enabled ? '1' : '0');
    _patch((s) => s.copyWith(examRemindersEnabled: enabled));
    final cur = state.valueOrNull ?? const SettingsState();
    final activeSem = ref.read(semesterNotifierProvider).valueOrNull?.activeSemester;
    final activeEnabled = enabled && activeSem != null && !activeSem.isArchived;
    final list = activeEnabled ? await _db.loadAssessments(semesterId: activeSem.id) : const <Assessment>[];
    final courses = activeEnabled ? await _db.loadCourses(semesterId: activeSem.id) : const <Course>[];
    await _notifications.syncExamReminders(
      list,
      enabled: activeEnabled,
      config: cur.quietHours,
      courses: courses,
    );
  }

  Future<void> setChangeAlertsEnabled(bool enabled) async {
    if (enabled) await _notifications.requestPermission();
    await _db.setConfig('notify_change_alerts', enabled ? '1' : '0');
    _patch((s) => s.copyWith(changeAlertsEnabled: enabled));
  }

  Future<void> setQuietHours(QuietHoursConfig cfg) async {
    await _db.setConfig('quiet_hours_json', jsonEncode(cfg.toJson()));
    _patch((s) => s.copyWith(quietHours: cfg));
    final cur = state.valueOrNull ?? const SettingsState();
    final activeSem = ref.read(semesterNotifierProvider).valueOrNull?.activeSemester;
    final activeEnabled = cur.examRemindersEnabled && activeSem != null && !activeSem.isArchived;
    final list = activeEnabled ? await _db.loadAssessments(semesterId: activeSem.id) : const <Assessment>[];
    final courses = activeEnabled ? await _db.loadCourses(semesterId: activeSem.id) : const <Course>[];
    await _notifications.syncExamReminders(list, enabled: activeEnabled, config: cfg, courses: courses);
  }

  Future<void> setIncludePreReleases(bool enabled) async {
    await _db.setConfig('include_pre_releases', enabled ? '1' : '0');
    _patch((s) => s.copyWith(includePreReleases: enabled));
  }

  Future<bool> areNotificationsEnabled() => _notifications.areNotificationsEnabled();

  Future<void> setAutoSyncMinutes(int minutes) async {
    final norm = BackgroundSyncController.normalizeInterval(minutes);
    await _db.setConfig('auto_sync_minutes', norm.toString());
    _patch((s) => s.copyWith(autoSyncMinutes: norm));
  }

  Future<void> setMinimizeToTray(bool enabled) async {
    await _db.setConfig('minimize_to_tray', enabled ? '1' : '0');
    _patch((s) => s.copyWith(minimizeToTray: enabled));
  }

  Future<bool> sendTestAlert() => _notifications.sendTestAlert();

  Future<void> saveLocalAiConfig({required String url, required String model}) async {
    final cleanUrl = VisionExtractor.validateLocalEndpoint(url);
    final cleanModel = model.trim();
    if (cleanModel.isEmpty) throw ArgumentError('Enter a Local AI vision model name.');
    await _db.setConfig('local_ai_url', cleanUrl);
    await _db.setConfig('local_ai_model', cleanModel);
    _patch((s) => s.copyWith(localAiUrl: cleanUrl, localAiModel: cleanModel));
  }

  Future<void> saveGeminiApiKey(String key) async {
    final clean = key.trim();
    if (clean.isEmpty) return;
    await _secrets.writeGeminiApiKey(clean);
    _patch((s) => s.copyWith(hasGeminiKey: true));
  }

  Future<void> clearGeminiApiKey() async {
    await _secrets.clearGeminiApiKey();
    _patch((s) => s.copyWith(hasGeminiKey: false));
  }

  Future<IcsFeedSubscription> addIcsSubscription({
    required String url,
    String? label,
    bool importRecurringSlots = false,
  }) async {
    final normalized = IcsFeedClient.normalizeFeedUrl(url);
    final cur = state.valueOrNull ?? const SettingsState();
    if (cur.icsSubscriptions.any((s) => s.url == normalized)) {
      throw ArgumentError('This calendar feed is already added.');
    }
    if (cur.icsSubscriptions.length >= IcsFeedClient.maxFeeds) {
      throw StateError('Maximum of ${IcsFeedClient.maxFeeds} calendar feeds reached.');
    }
    final cleanLabel = (label ?? '').trim().isNotEmpty
        ? label!.trim()
        : (Uri.tryParse(normalized)?.host ?? 'Calendar Feed');
    final sub = IcsFeedSubscription(
      id: 'ics_${DateTime.now().microsecondsSinceEpoch}',
      label: cleanLabel,
      url: normalized,
      importRecurringSlots: importRecurringSlots,
    );
    await _persistSubscriptions([...cur.icsSubscriptions, sub]);
    return sub;
  }

  Future<void> addIcsFeed(String url) async {
    await addIcsSubscription(url: url);
  }

  Future<void> updateIcsSubscription(IcsFeedSubscription updated) async {
    final cur = state.valueOrNull ?? const SettingsState();
    final next = [
      for (final s in cur.icsSubscriptions)
        s.id == updated.id
            ? (s.url != updated.url ||
                      s.importRecurringSlots != updated.importRecurringSlots
                  ? updated.copyWith(clearCache: true)
                  : updated)
            : s,
    ];
    await _persistSubscriptions(next);
  }

  /// Merges sync-owned metadata (`lastSyncedIso`, `lastItemCount`, `lastError`,
  /// `etag`, `lastModified`, `contentSha256`) by subscription `id` into the
  /// live subscriptions list so feeds added, edited, or removed during a
  /// non-blocking sync are never lost or resurrected.
  Future<void> saveIcsSubscriptionsMetadata(
    List<IcsFeedSubscription> updated,
  ) {
    final live = state.valueOrNull?.icsSubscriptions ?? const <IcsFeedSubscription>[];
    final byId = {for (final s in updated) s.id: s};
    final merged = [
      for (final cur in live)
        if (byId[cur.id] case final meta?)
          () {
            final sameConfig =
                cur.url == meta.url &&
                cur.importRecurringSlots == meta.importRecurringSlots;
            return cur.copyWith(
              lastSyncedIso: meta.lastSyncedIso,
              lastItemCount: meta.lastItemCount,
              lastError: meta.lastError,
              clearError: meta.lastError == null,
              etag: sameConfig ? meta.etag : cur.etag,
              lastModified: sameConfig ? meta.lastModified : cur.lastModified,
              contentSha256: sameConfig ? meta.contentSha256 : cur.contentSha256,
            );
          }()
        else
          cur,
    ];
    return _persistSubscriptions(merged);
  }

  Future<void> removeIcsFeed(String urlOrId) async {
    final cur = state.valueOrNull ?? const SettingsState();
    final next = cur.icsSubscriptions
        .where((s) => s.url != urlOrId && s.id != urlOrId)
        .toList();
    await _persistSubscriptions(next);
  }

  Future<void> completeOnboarding() async {
    await _db.setConfig('onboarding_done', '1');
    await _db.setConfig('onboardingDone', 'true');
    _patch((s) => s.copyWith(onboardingDone: true));
  }

  Future<void> dismissV6UpgradeBanner() async {
    await _db.deleteConfig('upgradedFromV6');
    _patch((s) => s.copyWith(upgradedFromV6: false));
  }

  Future<void> _persistSubscriptions(List<IcsFeedSubscription> subs) async {
    await _db.setConfig(
      'ics_subscriptions',
      jsonEncode([for (final s in subs) s.toJson()]),
    );
    await _db.setConfig(
      'ics_feeds',
      jsonEncode([for (final s in subs) s.url]),
    );
    _patch((s) => s.copyWith(icsSubscriptions: subs));
  }
}
