import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../connectors/drive_sync/drive_backup.dart';
import '../core/db/app_store.dart';
import '../core/models/models.dart';
import '../core/util/async_mutex.dart';
import '../platform/notifications.dart';
import '../platform/secure_store.dart';
import 'auth_notifier.dart';
import 'courses_notifier.dart';
import 'providers.dart';
import 'radar_notifier.dart';
import 'semester_notifier.dart';
import 'settings_notifier.dart';
import 'sync_source_runners.dart';

class SyncState {
  const SyncState({
    this.isSyncing = false,
    this.lastSyncSummary,
    this.syncErrors = const [],
    this.recentRuns = const [],
  });

  final bool isSyncing;
  final String? lastSyncSummary;
  final List<String> syncErrors;
  final List<SyncRun> recentRuns;

  SyncState copyWith({
    bool? isSyncing,
    String? lastSyncSummary,
    List<String>? syncErrors,
    List<SyncRun>? recentRuns,
  }) => SyncState(
    isSyncing: isSyncing ?? this.isSyncing,
    lastSyncSummary: lastSyncSummary ?? this.lastSyncSummary,
    syncErrors: syncErrors ?? this.syncErrors,
    recentRuns: recentRuns ?? this.recentRuns,
  );
}

final syncNotifierProvider = AsyncNotifierProvider<SyncNotifier, SyncState>(
  SyncNotifier.new,
);

class SyncNotifier extends AsyncNotifier<SyncState> {
  final _drive = DriveAppDataSync();
  bool _disposed = false;

  AppStore get _db => ref.read(localStoreProvider);
  SecureSecretStore get _secrets => ref.read(secureStoreProvider);
  NotificationService get _notifications => ref.read(notificationServiceProvider);
  AsyncMutex get _mutex => ref.read(syncMutexProvider);

  @override
  Future<SyncState> build() async {
    _disposed = false;
    ref.onDispose(() => _disposed = true);
    return SyncState(recentRuns: await _db.loadSyncRuns(limit: 50));
  }

  Future<void> syncAllSources() async {
    if (state.valueOrNull?.isSyncing ?? false) return;

    await _mutex.runExclusive(() async {
      final epochAtStart = _mutex.mutationEpoch;
      final activeSem = ref.read(semesterNotifierProvider).valueOrNull?.activeSemester;
      if (activeSem != null && activeSem.isArchived) return;
      final activeSemId = activeSem?.id ?? kDefaultSemesterId;
      final auth = ref.read(authNotifierProvider).valueOrNull ?? const AuthState();
      final settings =
          ref.read(settingsNotifierProvider).valueOrNull ?? const SettingsState();

      if (!_disposed) {
        state = AsyncData(
          (state.valueOrNull ?? const SyncState()).copyWith(
            isSyncing: true,
            syncErrors: const [],
          ),
        );
      }

      final runners = SyncSourceRunners(db: _db, secrets: _secrets, mutex: _mutex);
      final nowUtc = DateTime.now().toUtc();
      final errors = <String>[];
      final newChanges = <ChangeEvent>[];

      try {
        await runners.syncMoodle(
          activeSemId: activeSemId,
          auth: auth,
          isStillConnected: () => ref.read(authNotifierProvider).valueOrNull?.moodleConnected ?? false,
          nowUtc: nowUtc,
          epochAtStart: epochAtStart,
          errors: errors,
          newChanges: newChanges,
        );
        await runners.syncGmail(
          activeSemId: activeSemId,
          auth: auth,
          getAccessToken: () => ref.read(authNotifierProvider.notifier).requireGoogleAccessToken(),
          isStillConnected: () => ref.read(authNotifierProvider).valueOrNull?.gmailConnected ?? false,
          nowUtc: nowUtc,
          epochAtStart: epochAtStart,
          errors: errors,
          newChanges: newChanges,
        );
        await runners.syncIcs(
          activeSemId: activeSemId,
          feedUrls: settings.icsFeedUrls,
          nowUtc: nowUtc,
          epochAtStart: epochAtStart,
          errors: errors,
        );

        if (_mutex.mutationEpoch == epochAtStart && newChanges.isNotEmpty) {
          await _db.addChangeEvents(newChanges);
        }

        await ref.read(coursesNotifierProvider.notifier).reload();
        await ref.read(radarNotifierProvider.notifier).reload();

        final nextAssessments = await _db.loadAssessments(semesterId: activeSemId);
        final runs = await _db.loadSyncRuns(limit: 50);
        if (!_disposed) {
          state = AsyncData(
            (state.valueOrNull ?? const SyncState()).copyWith(
              isSyncing: false,
              syncErrors: errors,
              recentRuns: runs,
              lastSyncSummary: errors.isEmpty
                  ? 'Synced ${nextAssessments.length} items${newChanges.isNotEmpty ? ' · ${newChanges.length} new updates' : ''}'
                  : 'Synced with ${errors.length} warning(s)',
            ),
          );
        }

        await _notifications.syncExamReminders(
          nextAssessments,
          enabled: settings.examRemindersEnabled,
        );
        await _notifications.notifyNewChanges(
          newChanges,
          enabled: settings.changeAlertsEnabled,
        );
      } catch (e) {
        final safe = SyncRun.sanitizeErrorMessage(e.toString()) ?? 'Unknown error';
        if (!_disposed) {
          state = AsyncData(
            (state.valueOrNull ?? const SyncState()).copyWith(
              isSyncing: false,
              syncErrors: [...errors, 'Sync error: $safe'],
            ),
          );
        }
      } finally {
        final cur = state.valueOrNull;
        if (!_disposed && cur != null && cur.isSyncing) {
          state = AsyncData(cur.copyWith(isSyncing: false));
        }
      }
    });
  }

  Future<void> backupToDrive() async {
    final token = await ref.read(authNotifierProvider.notifier).requireGoogleAccessToken();
    await pushDriveBackup(token);
  }

  Future<bool> restoreFromDrive() async {
    final token = await ref.read(authNotifierProvider.notifier).requireGoogleAccessToken();
    return pullDriveBackup(token);
  }

  Future<void> pushDriveBackup(String googleAccessToken) =>
      _drive.push(accessToken: googleAccessToken, payload: _buildBackupPayload());

  Future<bool> pullDriveBackup(String googleAccessToken) async {
    final payload = await _drive.pull(accessToken: googleAccessToken);
    if (payload == null) return false;
    await _applyBackupPayload(payload);
    return true;
  }

  String exportPersonalJson() =>
      const JsonEncoder.withIndent('  ').convert(_buildBackupPayload().toJson());

  Future<void> importPersonalJson(String rawJson) async {
    final map = jsonDecode(rawJson) as Map<String, dynamic>;
    await _applyBackupPayload(PersonalBackupPayload.fromJson(map));
  }

  PersonalBackupPayload _buildBackupPayload() {
    final c = ref.read(coursesNotifierProvider).valueOrNull;
    final r = ref.read(radarNotifierProvider).valueOrNull;
    final s = ref.read(settingsNotifierProvider).valueOrNull;
    return PersonalBackupPayload(
      schemaVersion: PersonalBackupPayload.currentSchema,
      updatedAtIso: DateTime.now().toUtc().toIso8601String(),
      schedule: c?.schedule ?? const ScheduleData(),
      completedTopicKeys: (r?.completedTopics ?? const {}).toList(),
      customEvents: r?.customEvents ?? const [],
      themeMode: s?.themeMode ?? AppThemeMode.obsidianNight,
    );
  }

  Future<void> _applyBackupPayload(PersonalBackupPayload payload) async {
    final semId = ref.read(semesterNotifierProvider).valueOrNull?.activeSemester.id ?? kDefaultSemesterId;
    await _db.saveCourses([for (final c in payload.schedule.courses) c.copyWith(semesterId: semId)]);
    await _db.replaceAllSlots(payload.schedule.slots, semesterId: semId);
    for (final k in payload.completedTopicKeys) {
      await _db.setTopicDone(k, true);
    }
    for (final ev in payload.customEvents) {
      await _db.saveCustomEvent(ev);
    }
    await _db.setConfig('theme_mode', payload.themeMode.name);
    ref.invalidate(settingsNotifierProvider);
    await ref.read(coursesNotifierProvider.notifier).reload();
    await ref.read(radarNotifierProvider.notifier).reload();
  }
}
