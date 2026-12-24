import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../connectors/drive_sync/drive_backup.dart';
import '../connectors/drive_sync/drive_merge.dart';
import '../core/backup/backup_service.dart';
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
import 'sync_health_policy.dart';
import 'sync_source_runners.dart';
import 'sync_state.dart';

export 'sync_state.dart';

final syncNotifierProvider = AsyncNotifierProvider<SyncNotifier, SyncState>(SyncNotifier.new);

class SyncNotifier extends AsyncNotifier<SyncState> {
  static const Duration sourceTimeout = Duration(seconds: 20);
  final _drive = DriveAppDataSync();
  final _backup = const BackupService();
  bool _disposed = false;
  bool _syncInFlight = false;

  AppStore get _db => ref.read(localStoreProvider);
  SecureSecretStore get _secrets => ref.read(secureStoreProvider);
  NotificationService get _notifications => ref.read(notificationServiceProvider);
  AsyncMutex get _mutex => ref.read(syncMutexProvider);

  @override
  Future<SyncState> build() async {
    _disposed = false;
    ref.onDispose(() => _disposed = true);
    final health = SyncHealthPolicy(_db);
    return SyncState(
      recentRuns: await _db.loadSyncRuns(limit: 50),
      moodleAuthExpired: await health.isAuthExpired('moodle'),
      gmailAuthExpired: await health.isAuthExpired('gmail'),
    );
  }

  Future<void> clearAuthExpired(String source) async {
    await SyncHealthPolicy(_db).clearAuthExpired(source);
    if (_disposed) return;
    final cur = state.valueOrNull ?? const SyncState();
    state = AsyncData(cur.copyWith(
      moodleAuthExpired: source == 'moodle' ? false : cur.moodleAuthExpired,
      gmailAuthExpired: source == 'gmail' ? false : cur.gmailAuthExpired,
    ));
  }

  /// Runs a single-source retry (`'moodle'`, `'gmail'`, or `'ics'`) sharing the
  /// exact same single-flight lock as [syncAllSources] (`UC-10.1`, `UC-10.2`).
  Future<void> syncSingleSource(String source) =>
      _runSync(manual: true, onlySource: source);

  Future<void> syncAllSources({bool manual = true}) =>
      _runSync(manual: manual, onlySource: null);

  Future<void> _runSync({required bool manual, String? onlySource}) async {
    if (_syncInFlight || (state.valueOrNull?.isSyncing ?? false)) return;
    _syncInFlight = true;
    try {
      await _mutex.runExclusive(() async {
        if (_disposed) return;
        final epochAtStart = _mutex.mutationEpoch;
        final activeSem = ref.read(semesterNotifierProvider).valueOrNull?.activeSemester;
        if (activeSem != null && activeSem.isArchived) return;
        final activeSemId = activeSem?.id ?? kDefaultSemesterId;
        final auth = ref.read(authNotifierProvider).valueOrNull ?? const AuthState();
        final settings = ref.read(settingsNotifierProvider).valueOrNull ?? const SettingsState();
        final health = SyncHealthPolicy(_db);
        final nowUtc = DateTime.now().toUtc();

        final isOnline = await ref.read(onlineCheckProvider)();
        if (_disposed) return;
        if (!isOnline) {
          final active = <(String, bool)>[
            ('moodle', auth.moodleConnected),
            ('gmail', auth.gmailConnected),
            ('ics', settings.icsSubscriptions.any((s) => s.enabled)),
          ];
          for (final (src, connected) in active) {
            if ((onlySource == null || onlySource == src) && connected) {
              await health.recordSkippedOffline(source: src, nowUtc: nowUtc);
            }
          }
          final runs = await _db.loadSyncRuns(limit: 50);
          if (!_disposed) {
            state = AsyncData((state.valueOrNull ?? const SyncState()).copyWith(
              isSyncing: false, clearActiveSource: true, recentRuns: runs,
              lastSyncSummary: 'Offline — showing saved schedule',
            ));
          }
          return;
        }

        if (!_disposed) {
          state = AsyncData((state.valueOrNull ?? const SyncState()).copyWith(
            isSyncing: true, activeSyncSource: onlySource ?? 'all', syncErrors: const [],
          ));
        }

        final runners = SyncSourceRunners(
          db: _db, secrets: _secrets, mutex: _mutex,
          moodle: ref.read(moodleClientProvider),
          gmail: ref.read(gmailClientProvider),
          ics: ref.read(icsClientProvider),
        );
        final errors = <String>[];
        final newChanges = <ChangeEvent>[];

        Future<void> guarded(String src, Future<void> Function() fn) async {
          try {
            await fn().timeout(sourceTimeout);
          } on TimeoutException {
            errors.add('${src[0].toUpperCase()}${src.substring(1)} timed out after 20s.');
            await health.recordTransientFailure(src, nowUtc);
            await _db.recordSyncRun(SyncRun(
              id: 'run_${src}_${DateTime.now().microsecondsSinceEpoch}',
              source: src, status: SyncRunStatus.failedTransient,
              startedAtIso: nowUtc.toIso8601String(),
              finishedAtIso: DateTime.now().toUtc().toIso8601String(),
              errorCode: 'timeout', errorMessage: 'Request timed out after 20 seconds',
            ));
          }
        }

        try {
          if (onlySource == null || onlySource == 'moodle') {
            await guarded('moodle', () => runners.syncMoodle(
              activeSemId: activeSemId, auth: auth,
              isStillConnected: () => !_disposed && (ref.read(authNotifierProvider).valueOrNull?.moodleConnected ?? false),
              nowUtc: nowUtc, epochAtStart: epochAtStart, manual: manual, errors: errors, newChanges: newChanges,
            ));
          }
          if (_disposed) return;
          if (onlySource == null || onlySource == 'gmail') {
            await guarded('gmail', () => runners.syncGmail(
              activeSemId: activeSemId, auth: auth,
              getAccessToken: () => _disposed
                  ? Future.error(StateError('Disposed'))
                  : ref.read(authNotifierProvider.notifier).requireGoogleAccessToken(),
              isStillConnected: () => !_disposed && (ref.read(authNotifierProvider).valueOrNull?.gmailConnected ?? false),
              nowUtc: nowUtc, epochAtStart: epochAtStart, manual: manual, errors: errors, newChanges: newChanges,
            ));
          }
          if (_disposed) return;
          if (onlySource == null || onlySource == 'ics') {
            await guarded('ics', () async {
              final updatedSubs = await runners.syncIcs(
                activeSemId: activeSemId, subscriptions: settings.icsSubscriptions,
                nowUtc: nowUtc, epochAtStart: epochAtStart, errors: errors, newChanges: newChanges,
              );
              if (!_disposed && _mutex.mutationEpoch == epochAtStart && updatedSubs.isNotEmpty) {
                await ref.read(settingsNotifierProvider.notifier).saveIcsSubscriptionsMetadata(updatedSubs);
              }
            });
          }

          if (_mutex.mutationEpoch == epochAtStart && newChanges.isNotEmpty) {
            await _db.addChangeEvents(newChanges);
          }
          if (_disposed) return;
          await ref.read(coursesNotifierProvider.notifier).reload();
          if (_disposed) return;
          await ref.read(radarNotifierProvider.notifier).reload();

          final nextAssessments = await _db.loadAssessments(semesterId: activeSemId);
          final courses = await _db.loadCourses(semesterId: activeSemId);
          final runs = await _db.loadSyncRuns(limit: 50);
          final moodleExp = await health.isAuthExpired('moodle');
          final gmailExp = await health.isAuthExpired('gmail');
          if (!_disposed) {
            final warnWord = errors.length == 1 ? 'warning' : 'warnings';
            final updWord = newChanges.length == 1 ? 'new update' : 'new updates';
            state = AsyncData((state.valueOrNull ?? const SyncState()).copyWith(
              isSyncing: false, clearActiveSource: true,
              syncErrors: errors, recentRuns: runs,
              moodleAuthExpired: moodleExp, gmailAuthExpired: gmailExp,
              lastSyncSummary: errors.isEmpty
                  ? 'Synced ${nextAssessments.length} items${newChanges.isNotEmpty ? ' · ${newChanges.length} $updWord' : ''}'
                  : 'Synced with ${errors.length} $warnWord',
            ));
          }
          await _notifications.syncExamReminders(
            nextAssessments, enabled: settings.examRemindersEnabled,
            config: settings.quietHours, courses: courses,
          );
          await _notifications.notifyNewChanges(
            newChanges, enabled: settings.changeAlertsEnabled,
            quietHours: settings.quietHours, courses: courses,
          );
        } catch (e) {
          final safe = SyncRun.sanitizeErrorMessage(e.toString()) ?? 'Unknown error';
          if (!_disposed) {
            state = AsyncData((state.valueOrNull ?? const SyncState()).copyWith(
              isSyncing: false, clearActiveSource: true,
              syncErrors: [...errors, 'Sync error: $safe'],
            ));
          }
        } finally {
          final cur = state.valueOrNull;
          if (!_disposed && cur != null && cur.isSyncing) {
            state = AsyncData(cur.copyWith(isSyncing: false, clearActiveSource: true));
          }
        }
      });
    } finally {
      _syncInFlight = false;
    }
  }

  Future<void> backupToDrive() async {
    final token = await ref.read(authNotifierProvider.notifier).requireGoogleAccessToken();
    await pushDriveBackup(token);
  }

  Future<bool> restoreFromDrive() async {
    final token = await ref.read(authNotifierProvider.notifier).requireGoogleAccessToken();
    return pullDriveBackup(token);
  }

  Future<void> pushDriveBackup(String googleAccessToken) async {
    final payload = await _backup.buildPayload(_db, secrets: _secrets);
    await _drive.pushV2(accessToken: googleAccessToken, payload: payload);
  }

  Future<bool> pullDriveBackup(String googleAccessToken) async {
    final remote = await _drive.pullV2(accessToken: googleAccessToken);
    if (remote == null) return false;
    final local = await _backup.buildPayload(_db, secrets: _secrets);
    final plan = DriveBackupMerger.analyze(local: local, remote: remote);
    await applyBackupRestore(plan.mergedPayload, mode: RestoreMode.merge);
    return true;
  }

  Future<DriveMergePlan?> inspectDriveConflict() async {
    final token = await ref.read(authNotifierProvider.notifier).requireGoogleAccessToken();
    final remote = await _drive.pullV2(accessToken: token);
    if (remote == null) return null;
    final local = await _backup.buildPayload(_db, secrets: _secrets);
    return DriveBackupMerger.analyze(local: local, remote: remote);
  }

  Future<String> exportPersonalJsonAsync() => _backup.exportPlainJson(_db, secrets: _secrets);

  String exportPersonalJson() {
    final c = ref.read(coursesNotifierProvider).valueOrNull;
    final r = ref.read(radarNotifierProvider).valueOrNull;
    final s = ref.read(settingsNotifierProvider).valueOrNull;
    final payload = BackupPayloadV2(
      updatedAtIso: DateTime.now().toUtc().toIso8601String(),
      semesters: ref.read(semesterNotifierProvider).valueOrNull?.semesters ?? const [],
      courses: c?.courses ?? const [],
      slots: c?.slots ?? const [],
      exceptions: c?.exceptions ?? const [],
      customEvents: r?.customEvents ?? const [],
      completedTopicKeys: (r?.completedTopics ?? const {}).toList(),
      themeMode: s?.themeMode ?? AppThemeMode.obsidianNight,
      quietHours: s?.quietHours ?? const QuietHoursConfig(),
    );
    final jsonText = DriveAppDataSync.encodePrettyJson(payload.toJson());
    PrivacyScrub.assertNoSecrets(jsonText);
    return jsonText;
  }

  Future<Uint8List> exportEncryptedBackup(String passphrase) =>
      _backup.exportEncrypted(_db, passphrase, secrets: _secrets);

  Future<({BackupPayloadV2 payload, RestorePreview preview})> inspectBackupBytes(Uint8List bytes, {String? passphrase}) =>
      _backup.inspectBytes(bytes, passphrase: passphrase);

  Future<void> importPersonalJson(String rawJson) async {
    final inspected = await _backup.inspectBytes(Uint8List.fromList(utf8.encode(rawJson)));
    await applyBackupRestore(inspected.payload, mode: RestoreMode.merge);
  }

  Future<void> applyBackupRestore(BackupPayloadV2 payload, {RestoreMode mode = RestoreMode.merge}) async {
    await _mutex.runExclusive(() => _backup.applyRestore(_db, payload, mode: mode), bumpsEpoch: true);
    if (_disposed) return;
    ref.invalidate(semesterNotifierProvider);
    ref.invalidate(settingsNotifierProvider);
    await ref.read(coursesNotifierProvider.notifier).reload();
    await ref.read(radarNotifierProvider.notifier).reload();
  }
}
