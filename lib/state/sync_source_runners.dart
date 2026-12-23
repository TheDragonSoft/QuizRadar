import 'dart:convert';

import '../connectors/connector.dart';
import '../connectors/gmail/gmail_client.dart';
import '../connectors/ics/ics_client.dart';
import '../connectors/moodle/moodle_client.dart';
import '../core/db/app_store.dart';
import '../core/diff/diff_engine.dart';
import '../core/models/models.dart';
import '../core/util/async_mutex.dart';
import '../platform/secure_store.dart';
import 'auth_notifier.dart';
import 'sync_health_policy.dart';
import 'sync_reconcile_helper.dart';

/// Per-source sync execution helpers invoked exclusively under `AsyncMutex`
/// by `SyncNotifier`, routing all incoming assessments through
/// `ReconciliationEngine` and enforcing `AuthExpired` & backoff policies.
class SyncSourceRunners {
  SyncSourceRunners({
    required this.db,
    required this.secrets,
    required this.mutex,
    MoodleClient? moodle,
    GmailClient? gmail,
    IcsFeedClient? ics,
  }) : _moodle = moodle ?? MoodleClient(),
       _gmail = gmail ?? GmailClient(),
       _ics = ics ?? IcsFeedClient(),
       _health = SyncHealthPolicy(db);

  final AppStore db;
  final SecureSecretStore secrets;
  final AsyncMutex mutex;
  final MoodleClient _moodle;
  final GmailClient _gmail;
  final IcsFeedClient _ics;
  final SyncHealthPolicy _health;
  final _diff = const DiffEngine();
  final _reconciler = const SyncReconcileHelper();

  Future<void> syncMoodle({
    required String activeSemId,
    required AuthState auth,
    required bool Function() isStillConnected,
    required DateTime nowUtc,
    required int epochAtStart,
    required bool manual,
    required List<String> errors,
    required List<ChangeEvent> newChanges,
  }) async {
    final token = await secrets.readMoodleToken();
    final moodleUrl = auth.moodleUrl;
    if (token == null || token.isEmpty || moodleUrl == null || !isStillConnected()) return;
    if (!manual && await _health.isAuthExpired('moodle')) return;
    if (await _health.shouldSkipForBackoff('moodle', nowUtc, manual: manual)) return;

    final startedIso = nowUtc.toIso8601String();
    final runId = 'run_moodle_${nowUtc.microsecondsSinceEpoch}';
    try {
      final isBaseline = (await db.getConfig('moodle_baseline_done')) != '1';
      final uidStr = await db.getConfig('moodle_user_id');
      final ignoredIds = await db.loadIgnoredMoodleCourseIds();
      final existingCourses = await db.loadCourses(semesterId: activeSemId);
      final existingSlots = await db.loadSlots(semesterId: activeSemId);
      final prevAssess = (await db.loadAssessments(semesterId: activeSemId))
          .where((a) => a.source == AssessmentSource.moodle)
          .toList();
      final prevGrades = await db.loadGradeItems(semesterId: activeSemId);
      final prevPosts = await db.loadForumPosts(semesterId: activeSemId);

      final payload = await _moodle.syncAll(
        baseUrl: moodleUrl,
        token: token,
        existingSchedule: ScheduleData(courses: existingCourses, slots: existingSlots),
        nowUtc: nowUtc,
        cachedUserId: int.tryParse(uidStr ?? ''),
        previousSubmissionStatuses: {for (final a in prevAssess) a.id: a.submissionStatus},
        ignoredMoodleCourseIds: ignoredIds,
      );
      if (mutex.mutationEpoch != epochAtStart || !isStillConnected()) return;

      if (payload.isAuthExpired) {
        final msg = payload.errors.isNotEmpty
            ? payload.errors.first
            : 'Moodle session expired. Reconnect in Settings.';
        await _recordAuthExpired('moodle', 'Moodle session expired', 'Reconnect Moodle in Settings to resume syncing.', msg, runId, startedIso, nowUtc, errors, newChanges);
        return;
      }
      if (payload.errorKind == ConnectorErrorKind.offline) {
        await _health.recordSkippedOffline(source: 'moodle', nowUtc: nowUtc);
        return;
      }

      final safeErrors = [for (final e in payload.errors) SyncRun.sanitizeErrorMessage(e) ?? e];
      errors.addAll(safeErrors);
      final existingById = {for (final c in existingCourses) c.id: c};
      final filteredCourses = [
        for (final c in payload.courses)
          if (c.moodleId == null || !ignoredIds.contains(c.moodleId))
            SyncReconcileHelper.preserveCourseOverrides(c.copyWith(semesterId: activeSemId), existingById[c.id]),
      ];
      final ignoredCourseIds = {
        for (final c in payload.courses)
          if (c.moodleId != null && ignoredIds.contains(c.moodleId)) c.id,
      };
      final scopedAssess = [
        for (final a in payload.assessments)
          if (a.courseId == null || !ignoredCourseIds.contains(a.courseId)) a.copyWith(semesterId: activeSemId),
      ];
      final scopedGrades = [for (final g in payload.grades) if (!ignoredCourseIds.contains(g.courseId)) g];
      final scopedPosts = [for (final p in payload.forumPosts) if (!ignoredCourseIds.contains(p.courseId)) p];

      if (filteredCourses.isNotEmpty) await db.saveCourses(assignDistinctCourseColors(filteredCourses));
      final diffs = _diff.diffMoodle(
        isBaseline: isBaseline, nowUtc: nowUtc,
        previousAssessments: prevAssess, nextAssessments: scopedAssess,
        previousGrades: prevGrades, nextGrades: scopedGrades,
        previousPosts: prevPosts, nextPosts: scopedPosts,
      );
      final rec = await _reconciler.reconcileAndPersist(
        db: db, semesterId: activeSemId, incoming: scopedAssess, nowUtc: nowUtc,
      );
      newChanges..addAll(diffs)..addAll(rec.conflictChanges);
      await db.upsertGradeItems(scopedGrades);
      await db.upsertForumPosts(scopedPosts);

      if (safeErrors.isEmpty) {
        await _health.clearAuthExpired('moodle');
        if (filteredCourses.isNotEmpty) await db.setConfig('moodle_baseline_done', '1');
      } else {
        await _health.recordTransientFailure('moodle', nowUtc);
      }
      await _recordRun(runId, 'moodle', startedIso, safeErrors, scopedAssess.length, diffs.length + rec.conflictChanges.length);
    } catch (e) {
      await _recordFailure('moodle', 'Moodle', runId, startedIso, nowUtc, e, errors);
    }
  }

  Future<void> syncGmail({
    required String activeSemId,
    required AuthState auth,
    required Future<String> Function() getAccessToken,
    required bool Function() isStillConnected,
    required DateTime nowUtc,
    required int epochAtStart,
    required bool manual,
    required List<String> errors,
    required List<ChangeEvent> newChanges,
  }) async {
    if (!isStillConnected()) return;
    if (!manual && await _health.isAuthExpired('gmail')) return;
    if (await _health.shouldSkipForBackoff('gmail', nowUtc, manual: manual)) return;

    final startedIso = nowUtc.toIso8601String();
    final runId = 'run_gmail_${nowUtc.microsecondsSinceEpoch}';
    try {
      final token = await getAccessToken();
      final isBaseline = (await db.getConfig('gmail_baseline_done')) != '1';
      final lastEpoch = int.tryParse(await db.getConfig('gmail_last_epoch') ?? '');
      final seenIds = SyncReconcileHelper.safeStringList(await db.getConfig('gmail_seen_ids'));
      final courses = await db.loadCourses(semesterId: activeSemId);
      final slots = await db.loadSlots(semesterId: activeSemId);

      final res = await _gmail.syncAcademic(
        accessToken: token,
        schedule: ScheduleData(courses: courses, slots: slots),
        nowUtc: nowUtc,
        studentEmail: auth.gmailEmail,
        lastCheckedEpoch: lastEpoch,
        previousSeenIds: seenIds,
        isBaseline: isBaseline,
      );
      if (mutex.mutationEpoch != epochAtStart || !isStillConnected()) return;

      if (res.isAuthExpired) {
        await _recordAuthExpired('gmail', 'Google session expired', 'Reconnect Google in Settings to resume Gmail scanning.', 'Google session expired. Reconnect in Settings.', runId, startedIso, nowUtc, errors, newChanges);
        return;
      }
      if (res.errorKind == ConnectorErrorKind.offline) {
        await _health.recordSkippedOffline(source: 'gmail', nowUtc: nowUtc);
        return;
      }

      final safeErrors = [for (final e in res.payload.errors) SyncRun.sanitizeErrorMessage(e) ?? e];
      errors.addAll(safeErrors);
      final rec = await _reconciler.reconcileAndPersist(
        db: db, semesterId: activeSemId, incoming: res.payload.assessments, nowUtc: nowUtc,
      );
      newChanges..addAll(res.newChangeEvents)..addAll(rec.conflictChanges);
      await db.setConfig('gmail_seen_ids', jsonEncode(res.seenIds));

      if (res.advanceCursor) {
        await db.setConfig('gmail_last_epoch', res.checkedEpoch.toString());
        await db.setConfig('gmail_baseline_done', '1');
        await _health.clearAuthExpired('gmail');
      } else if (safeErrors.isNotEmpty) {
        await _health.recordTransientFailure('gmail', nowUtc);
      }
      await _recordRun(runId, 'gmail', startedIso, safeErrors, res.payload.assessments.length, res.newChangeEvents.length + rec.conflictChanges.length);
    } catch (e) {
      final msg = e.toString().toLowerCase();
      if (msg.contains('expired') || msg.contains('invalid_grant')) {
        await _recordAuthExpired('gmail', 'Google session expired', 'Reconnect Google in Settings to resume Gmail scanning.', 'Google session expired. Reconnect in Settings.', runId, startedIso, nowUtc, errors, newChanges);
        return;
      }
      await _recordFailure('gmail', 'Gmail', runId, startedIso, nowUtc, e, errors);
    }
  }

  Future<List<IcsFeedSubscription>> syncIcs({
    required String activeSemId,
    required List<IcsFeedSubscription> subscriptions,
    required DateTime nowUtc,
    required int epochAtStart,
    required List<String> errors,
    required List<ChangeEvent> newChanges,
  }) async {
    if (!subscriptions.any((s) => s.enabled)) return subscriptions;
    final startedIso = nowUtc.toIso8601String();
    final runId = 'run_ics_${nowUtc.microsecondsSinceEpoch}';
    try {
      final courses = await db.loadCourses(semesterId: activeSemId);
      final slots = await db.loadSlots(semesterId: activeSemId);
      final res = await _ics.syncSubscriptions(
        subscriptions: subscriptions,
        schedule: ScheduleData(courses: courses, slots: slots),
      );
      if (mutex.mutationEpoch != epochAtStart) return subscriptions;

      final safeErrors = [for (final e in res.payload.errors) SyncRun.sanitizeErrorMessage(e) ?? e];
      errors.addAll(safeErrors);
      final rec = await _reconciler.reconcileAndPersist(
        db: db, semesterId: activeSemId, incoming: res.payload.assessments,
        nowUtc: nowUtc, cancelledExternalIds: res.payload.cancelledExternalIds,
      );
      newChanges.addAll(rec.conflictChanges);
      if (res.recurringSlots.isNotEmpty) {
        final sigs = slots.map((s) => '${s.courseId}|${s.dedupeSignature}').toSet();
        for (final slot in res.recurringSlots) {
          if (sigs.add('${slot.courseId}|${slot.dedupeSignature}')) await db.saveSlot(slot);
        }
      }
      await _recordRun(runId, 'ics', startedIso, safeErrors, res.payload.assessments.length, rec.conflictChanges.length);
      return res.updatedSubscriptions;
    } catch (e) {
      await _recordFailure('ics', 'Calendar feed', runId, startedIso, nowUtc, e, errors);
      return subscriptions;
    }
  }

  Future<void> _recordAuthExpired(
    String source, String title, String summary, String errMsg,
    String runId, String startedIso, DateTime nowUtc,
    List<String> errors, List<ChangeEvent> newChanges,
  ) async {
    final alert = await _health.markAuthExpired(
      source: source, title: title, summary: summary, nowUtc: nowUtc,
    );
    if (alert != null) newChanges.add(alert);
    errors.add(errMsg);
    await db.recordSyncRun(SyncRun(
      id: runId, source: source, status: SyncRunStatus.authExpired,
      startedAtIso: startedIso, finishedAtIso: DateTime.now().toUtc().toIso8601String(),
      errorMessage: errMsg,
    ));
  }

  Future<void> _recordRun(
    String runId, String source, String startedIso,
    List<String> safeErrors, int fetched, int changes,
  ) => db.recordSyncRun(SyncRun(
    id: runId, source: source,
    status: safeErrors.isEmpty ? SyncRunStatus.succeeded : SyncRunStatus.partialSuccess,
    startedAtIso: startedIso, finishedAtIso: DateTime.now().toUtc().toIso8601String(),
    itemsFetched: fetched, changesEmitted: changes,
    errorMessage: safeErrors.isEmpty ? null : safeErrors.join('; '),
  ));

  Future<void> _recordFailure(
    String source, String label, String runId, String startedIso,
    DateTime nowUtc, Object error, List<String> errors,
  ) async {
    if (source != 'ics') await _health.recordTransientFailure(source, nowUtc);
    final safe = SyncRun.sanitizeErrorMessage(error.toString()) ?? 'Unknown error';
    errors.add('$label sync failed: $safe');
    await db.recordSyncRun(SyncRun(
      id: runId, source: source, status: SyncRunStatus.failedTransient,
      startedAtIso: startedIso, finishedAtIso: DateTime.now().toUtc().toIso8601String(),
      errorMessage: safe,
    ));
  }
}
