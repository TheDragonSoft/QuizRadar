import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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

/// Executes one single-flight sync wave inside `AsyncMutex` with per-source
/// cooperative `CancelToken` timeouts and progressive UI reloads (`UC-10.1`).
class SyncWaveExecutor {
  SyncWaveExecutor({
    required this.ref,
    required this.isDisposed,
    required this.readState,
    required this.emitState,
    required this.onActiveCancelToken,
    required this.queuedForRemaining,
    required this.hasMorePending,
    required this.clearPendingOnOffline,
  });

  final Ref ref;
  final bool Function() isDisposed;
  final SyncState Function() readState;
  final void Function(SyncState next) emitState;
  final void Function(CancelToken? token) onActiveCancelToken;
  final Set<String> Function(List<String> remainingInWave, {String? excludeSource}) queuedForRemaining;
  final bool Function() hasMorePending;
  final void Function() clearPendingOnOffline;

  AppStore get _db => ref.read(localStoreProvider);
  SecureSecretStore get _secrets => ref.read(secureStoreProvider);
  NotificationService get _notifications => ref.read(notificationServiceProvider);
  AsyncMutex get _mutex => ref.read(syncMutexProvider);
  Duration get _sourceTimeout => ref.read(syncSourceTimeoutProvider);

  Future<void> executeWave({
    required bool manual,
    required bool isAll,
    required List<String> sources,
  }) async {
    await _mutex.runExclusive(() async {
      if (isDisposed()) return;
      final epochAtStart = _mutex.mutationEpoch;
      final activeSem = ref.read(semesterNotifierProvider).valueOrNull?.activeSemester;
      if (activeSem != null && activeSem.isArchived) return;
      final activeSemId = activeSem?.id ?? kDefaultSemesterId;
      final auth = ref.read(authNotifierProvider).valueOrNull ?? const AuthState();
      final settings = ref.read(settingsNotifierProvider).valueOrNull ?? const SettingsState();
      final health = SyncHealthPolicy(_db);
      final nowUtc = DateTime.now().toUtc();
      final activeLabel = isAll ? 'all' : (sources.length == 1 ? sources.first : 'all');

      final isOnline = await ref.read(onlineCheckProvider)();
      if (isDisposed()) return;
      final connectedMap = {
        'moodle': auth.moodleConnected,
        'gmail': auth.gmailConnected,
        'ics': settings.icsSubscriptions.any((s) => s.enabled),
      };
      if (!isOnline) {
        clearPendingOnOffline();
        for (final src in sources) {
          if (connectedMap[src] ?? false) {
            await health.recordSkippedOffline(source: src, nowUtc: nowUtc);
          }
        }
        final runs = await _db.loadSyncRuns(limit: 50);
        if (!isDisposed()) {
          emitState(readState().copyWith(
            isSyncing: false, clearActiveSource: true, clearCurrentSource: true,
            queuedSources: const {}, recentRuns: runs,
            lastSyncSummary: 'Offline — showing saved schedule',
          ));
        }
        return;
      }

      final runnableSources = [
        for (final src in sources)
          if (connectedMap[src] ?? false) src,
      ];
      if (runnableSources.isEmpty) return;

      final runners = SyncSourceRunners(
        db: _db, secrets: _secrets, mutex: _mutex,
        moodle: ref.read(moodleClientProvider),
        gmail: ref.read(gmailClientProvider),
        ics: ref.read(icsClientProvider),
      );
      final errors = <String>[];
      final allNewChanges = <ChangeEvent>[];

      Future<void> runGuarded(
        String src,
        List<String> remainingInWave,
        Future<void> Function(CancelToken token, DateTime sourceStartUtc, List<ChangeEvent> srcChanges) fn,
      ) async {
        final cancelToken = CancelToken();
        final sourceStartUtc = DateTime.now().toUtc();
        onActiveCancelToken(cancelToken);
        if (!isDisposed()) {
          emitState(readState().copyWith(
            isSyncing: true,
            activeSyncSource: activeLabel,
            currentSyncSource: src,
            queuedSources: queuedForRemaining(remainingInWave, excludeSource: src),
            syncErrors: List<String>.from(errors),
          ));
        }
        final srcChanges = <ChangeEvent>[];
        final timeout = _sourceTimeout;
        try {
          await fn(cancelToken, sourceStartUtc, srcChanges).timeout(
            timeout,
            onTimeout: () {
              cancelToken.cancel('timeout');
              throw TimeoutException('Source sync timed out', timeout);
            },
          );
        } on TimeoutException {
          cancelToken.cancel('timeout');
          final secs = timeout.inSeconds;
          final label = src == 'ics' ? 'Calendar feeds' : '${src[0].toUpperCase()}${src.substring(1)}';
          errors.add('$label timed out after ${secs}s.');
          if (!isDisposed() && _mutex.mutationEpoch == epochAtStart) {
            if (src != 'ics') await health.recordTransientFailure(src, sourceStartUtc);
            await _db.recordSyncRun(SyncRun(
              id: 'run_${src}_${DateTime.now().microsecondsSinceEpoch}',
              source: src, status: SyncRunStatus.failedTransient,
              startedAtIso: sourceStartUtc.toIso8601String(),
              finishedAtIso: DateTime.now().toUtc().toIso8601String(),
              errorCode: 'timeout', errorMessage: 'Request timed out after $secs seconds',
            ));
          }
        } finally {
          onActiveCancelToken(null);
        }

        if (isDisposed()) return;
        if (_mutex.mutationEpoch == epochAtStart && srcChanges.isNotEmpty) {
          await _db.addChangeEvents(srcChanges);
          allNewChanges.addAll(srcChanges);
        }
        await ref.read(coursesNotifierProvider.notifier).reload();
        if (isDisposed()) return;
        await ref.read(radarNotifierProvider.notifier).reload();
        if (isDisposed()) return;
        final runs = await _db.loadSyncRuns(limit: 50);
        final moodleExp = await health.isAuthExpired('moodle');
        final gmailExp = await health.isAuthExpired('gmail');
        if (!isDisposed()) {
          emitState(readState().copyWith(
            recentRuns: runs,
            syncErrors: List<String>.from(errors),
            moodleAuthExpired: moodleExp,
            gmailAuthExpired: gmailExp,
            queuedSources: queuedForRemaining(remainingInWave, excludeSource: src),
          ));
        }
      }

      try {
        for (var i = 0; i < runnableSources.length; i++) {
          if (isDisposed()) return;
          final src = runnableSources[i];
          final remaining = runnableSources.sublist(i + 1);
          final liveAuth = ref.read(authNotifierProvider).valueOrNull ?? auth;
          final liveSettings = ref.read(settingsNotifierProvider).valueOrNull ?? settings;
          if (src == 'moodle') {
            await runGuarded('moodle', remaining, (tok, startedUtc, ch) => runners.syncMoodle(
              activeSemId: activeSemId, auth: liveAuth,
              isStillConnected: () => !isDisposed() && (ref.read(authNotifierProvider).valueOrNull?.moodleConnected ?? false),
              nowUtc: startedUtc, epochAtStart: epochAtStart, manual: manual,
              errors: errors, newChanges: ch, cancelToken: tok,
            ));
          } else if (src == 'gmail') {
            await runGuarded('gmail', remaining, (tok, startedUtc, ch) => runners.syncGmail(
              activeSemId: activeSemId, auth: liveAuth,
              getAccessToken: () => isDisposed()
                  ? Future.error(StateError('Disposed'))
                  : ref.read(authNotifierProvider.notifier).requireGoogleAccessToken(),
              isStillConnected: () => !isDisposed() && (ref.read(authNotifierProvider).valueOrNull?.gmailConnected ?? false),
              nowUtc: startedUtc, epochAtStart: epochAtStart, manual: manual,
              errors: errors, newChanges: ch, cancelToken: tok,
            ));
          } else if (src == 'ics') {
            await runGuarded('ics', remaining, (tok, startedUtc, ch) async {
              final updatedSubs = await runners.syncIcs(
                activeSemId: activeSemId, subscriptions: liveSettings.icsSubscriptions,
                nowUtc: startedUtc, epochAtStart: epochAtStart,
                errors: errors, newChanges: ch, cancelToken: tok,
              );
              if (!isDisposed() && !tok.isCancelled && _mutex.mutationEpoch == epochAtStart && updatedSubs.isNotEmpty) {
                await ref.read(settingsNotifierProvider.notifier).saveIcsSubscriptionsMetadata(updatedSubs);
              }
            });
          }
        }

        if (isDisposed()) return;
        final nextAssessments = await _db.loadAssessments(semesterId: activeSemId);
        final courses = await _db.loadCourses(semesterId: activeSemId);
        final runs = await _db.loadSyncRuns(limit: 50);
        final moodleExp = await health.isAuthExpired('moodle');
        final gmailExp = await health.isAuthExpired('gmail');
        final morePending = hasMorePending();
        if (!isDisposed()) {
          final warnWord = errors.length == 1 ? 'warning' : 'warnings';
          final updWord = allNewChanges.length == 1 ? 'new update' : 'new updates';
          emitState(readState().copyWith(
            isSyncing: morePending,
            clearActiveSource: !morePending,
            clearCurrentSource: !morePending,
            queuedSources: morePending ? queuedForRemaining(const []) : const {},
            syncErrors: errors, recentRuns: runs,
            moodleAuthExpired: moodleExp, gmailAuthExpired: gmailExp,
            lastSyncSummary: errors.isEmpty
                ? 'Synced ${nextAssessments.length} items${allNewChanges.isNotEmpty ? ' · ${allNewChanges.length} $updWord' : ''}'
                : 'Synced with ${errors.length} $warnWord',
          ));
        }
        final freshSettings = ref.read(settingsNotifierProvider).valueOrNull ?? settings;
        await _notifications.syncExamReminders(
          nextAssessments, enabled: freshSettings.examRemindersEnabled,
          config: freshSettings.quietHours, courses: courses,
        );
        await _notifications.notifyNewChanges(
          allNewChanges, enabled: freshSettings.changeAlertsEnabled,
          quietHours: freshSettings.quietHours, courses: courses,
        );
      } catch (e) {
        final safe = SyncRun.sanitizeErrorMessage(e.toString()) ?? 'Unknown error';
        if (!isDisposed()) {
          emitState(readState().copyWith(
            isSyncing: false, clearActiveSource: true, clearCurrentSource: true,
            syncErrors: [...errors, 'Sync error: $safe'],
          ));
        }
      }
    });
  }
}
