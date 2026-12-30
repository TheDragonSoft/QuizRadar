import 'package:dio/dio.dart';

import '../connectors/ics/ics_client.dart';
import '../core/db/app_store.dart';
import '../core/models/models.dart';
import '../core/util/async_mutex.dart';
import 'sync_health_policy.dart';
import 'sync_reconcile_helper.dart';

/// Shared SyncRun recording, cancellation guards, and ICS runner helper
/// used by `SyncSourceRunners`.
class SyncRunRecorder {
  const SyncRunRecorder(this.db, this.health);

  final AppStore db;
  final SyncHealthPolicy health;

  static bool isCancelled(Object error, CancelToken? cancelToken) =>
      (cancelToken?.isCancelled ?? false) ||
      (error is DioException && error.type == DioExceptionType.cancel);

  Future<void> recordAuthExpired({
    required String source,
    required String title,
    required String summary,
    required String errMsg,
    required String runId,
    required String startedIso,
    required DateTime nowUtc,
    required List<String> errors,
    required List<ChangeEvent> newChanges,
  }) async {
    final alert = await health.markAuthExpired(
      source: source,
      title: title,
      summary: summary,
      nowUtc: nowUtc,
    );
    if (alert != null) newChanges.add(alert);
    errors.add(errMsg);
    await db.recordSyncRun(SyncRun(
      id: runId,
      source: source,
      status: SyncRunStatus.authExpired,
      startedAtIso: startedIso,
      finishedAtIso: DateTime.now().toUtc().toIso8601String(),
      errorMessage: errMsg,
    ));
  }

  Future<void> recordRun({
    required String runId,
    required String source,
    required String startedIso,
    required List<String> safeErrors,
    List<String> notes = const [],
    required int fetched,
    required int changes,
  }) {
    final notices = [...safeErrors, ...notes];
    return db.recordSyncRun(SyncRun(
      id: runId,
      source: source,
      status: notices.isEmpty
          ? SyncRunStatus.succeeded
          : SyncRunStatus.partialSuccess,
      startedAtIso: startedIso,
      finishedAtIso: DateTime.now().toUtc().toIso8601String(),
      itemsFetched: fetched,
      changesEmitted: changes,
      errorMessage: notices.isEmpty ? null : notices.join('; '),
    ));
  }

  Future<void> recordFailure({
    required String source,
    required String label,
    required String runId,
    required String startedIso,
    required DateTime nowUtc,
    required Object error,
    required List<String> errors,
  }) async {
    if (source != 'ics') await health.recordTransientFailure(source, nowUtc);
    final safe = SyncRun.sanitizeErrorMessage(error.toString()) ?? 'Unknown error';
    errors.add('$label sync failed: $safe');
    await db.recordSyncRun(SyncRun(
      id: runId,
      source: source,
      status: SyncRunStatus.failedTransient,
      startedAtIso: startedIso,
      finishedAtIso: DateTime.now().toUtc().toIso8601String(),
      errorMessage: safe,
    ));
  }

  Future<List<IcsFeedSubscription>> runIcsSync({
    required IcsFeedClient ics,
    required AsyncMutex mutex,
    required SyncReconcileHelper reconciler,
    required String activeSemId,
    required List<IcsFeedSubscription> subscriptions,
    required DateTime nowUtc,
    required int epochAtStart,
    required List<String> errors,
    required List<ChangeEvent> newChanges,
    CancelToken? cancelToken,
  }) async {
    bool canCommit() =>
        !(cancelToken?.isCancelled ?? false) && mutex.mutationEpoch == epochAtStart;
    if (!subscriptions.any((s) => s.enabled) || !canCommit()) return subscriptions;
    final startedIso = nowUtc.toIso8601String();
    final runId = 'run_ics_${nowUtc.microsecondsSinceEpoch}';
    try {
      final courses = await db.loadCourses(semesterId: activeSemId);
      final slots = await db.loadSlots(semesterId: activeSemId);
      final res = await ics.syncSubscriptions(
        subscriptions: subscriptions,
        schedule: ScheduleData(courses: courses, slots: slots),
        cancelToken: cancelToken,
      );
      if (!canCommit()) return subscriptions;

      final safeErrors = [for (final e in res.payload.errors) SyncRun.sanitizeErrorMessage(e) ?? e];
      errors.addAll(safeErrors);
      final hasIncomingWork = res.payload.assessments.isNotEmpty ||
          res.payload.cancelledExternalIds.isNotEmpty ||
          res.recurringSlots.isNotEmpty;
      if (!hasIncomingWork) {
        await recordRun(
          runId: runId, source: 'ics', startedIso: startedIso,
          safeErrors: safeErrors, fetched: 0, changes: 0,
        );
        return res.updatedSubscriptions;
      }

      final rec = await reconciler.reconcileAndPersist(
        db: db, semesterId: activeSemId, incoming: res.payload.assessments,
        nowUtc: nowUtc, cancelledExternalIds: res.payload.cancelledExternalIds,
      );
      if (!canCommit()) return subscriptions;
      newChanges.addAll(rec.conflictChanges);
      if (res.recurringSlots.isNotEmpty) {
        final sigs = slots.map((s) => '${s.courseId}|${s.dedupeSignature}').toSet();
        final newSlots = [
          for (final slot in res.recurringSlots)
            if (sigs.add('${slot.courseId}|${slot.dedupeSignature}')) slot,
        ];
        if (newSlots.isNotEmpty) await db.saveSlots(newSlots);
      }
      await recordRun(
        runId: runId, source: 'ics', startedIso: startedIso,
        safeErrors: safeErrors, fetched: res.payload.assessments.length,
        changes: rec.conflictChanges.length,
      );
      return res.updatedSubscriptions;
    } catch (e) {
      if (isCancelled(e, cancelToken) || !canCommit()) return subscriptions;
      await recordFailure(
        source: 'ics', label: 'Calendar feed', runId: runId, startedIso: startedIso,
        nowUtc: nowUtc, error: e, errors: errors,
      );
      return subscriptions;
    }
  }
}
