import 'dart:convert';

import 'package:dio/dio.dart';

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
import 'sync_run_recorder.dart';

/// Per-source sync runners executing remote network fetches concurrently while
/// serializing local SQLite reconciliation/commits via [_commitLock] (`UC-10.1`).
class SyncSourceRunners {
  SyncSourceRunners({
    required this.db,
    required this.secrets,
    required this.mutex,
    AsyncMutex? commitLock,
    MoodleClient? moodle,
    GmailClient? gmail,
    IcsFeedClient? ics,
  }) : _commitLock = commitLock ?? AsyncMutex(),
       _moodle = moodle ?? MoodleClient(),
       _gmail = gmail ?? GmailClient(),
       _ics = ics ?? IcsFeedClient(),
       _health = SyncHealthPolicy(db) {
    _recorder = SyncRunRecorder(db, _health);
  }

  final AppStore db;
  final SecureSecretStore secrets;
  final AsyncMutex mutex;
  final AsyncMutex _commitLock;
  final MoodleClient _moodle;
  final GmailClient _gmail;
  final IcsFeedClient _ics;
  final SyncHealthPolicy _health;
  late final SyncRunRecorder _recorder;
  final _diff = const DiffEngine();
  final _reconciler = const SyncReconcileHelper();

  bool _canCommit(CancelToken? tok, int epoch, [bool Function()? connected]) =>
      !(tok?.isCancelled ?? false) &&
      mutex.mutationEpoch == epoch &&
      (connected?.call() ?? true);

  Future<bool> syncMoodle({
    required String activeSemId,
    required AuthState auth,
    required bool Function() isStillConnected,
    required DateTime nowUtc,
    required int epochAtStart,
    required bool manual,
    required List<String> errors,
    required List<ChangeEvent> newChanges,
    CancelToken? cancelToken,
  }) async {
    final startedIso = nowUtc.toIso8601String();
    final runId = 'run_moodle_${nowUtc.microsecondsSinceEpoch}';
    try {
      final token = await secrets.readMoodleToken();
      final moodleUrl = auth.moodleUrl;
      if (token == null || token.isEmpty || moodleUrl == null || !_canCommit(cancelToken, epochAtStart, isStillConnected)) {
        return false;
      }
      if (!manual && await _health.isAuthExpired('moodle')) return false;
      if (await _health.shouldSkipForBackoff('moodle', nowUtc, manual: manual)) return false;

      final (baselineVal, uidStr, ignoredIds, existingCourses, existingSlots, allAssess, prevGrades, prevPosts) = await (
        db.getConfig('moodle_baseline_done'), db.getConfig('moodle_user_id'), db.loadIgnoredMoodleCourseIds(),
        db.loadCourses(semesterId: activeSemId), db.loadSlots(semesterId: activeSemId),
        db.loadAssessments(semesterId: activeSemId), db.loadGradeItems(semesterId: activeSemId), db.loadForumPosts(semesterId: activeSemId),
      ).wait;
      final isBaseline = baselineVal != '1';
      final prevAssess = allAssess.where((a) => a.source == AssessmentSource.moodle).toList();

      final payload = await _moodle.syncAll(
        baseUrl: moodleUrl,
        token: token,
        existingSchedule: ScheduleData(courses: existingCourses, slots: existingSlots),
        nowUtc: nowUtc,
        cachedUserId: int.tryParse(uidStr ?? ''),
        previousSubmissionStatuses: {for (final a in prevAssess) a.id: a.submissionStatus},
        ignoredMoodleCourseIds: ignoredIds,
        parseForumAnnouncements: true,
        cancelToken: cancelToken,
      );
      if (!_canCommit(cancelToken, epochAtStart, isStillConnected)) return false;

      return await _commitLock.runExclusive(() async {
        if (!_canCommit(cancelToken, epochAtStart, isStillConnected)) return false;
        if (payload.isAuthExpired) {
          final msg = payload.errors.isNotEmpty
              ? payload.errors.first
              : 'Moodle session expired. Reconnect in Settings.';
          await _recorder.recordAuthExpired(
            source: 'moodle', title: 'Moodle session expired',
            summary: 'Reconnect Moodle in Settings to resume syncing.',
            errMsg: msg, runId: runId, startedIso: startedIso, nowUtc: nowUtc,
            errors: errors, newChanges: newChanges,
          );
          return newChanges.isNotEmpty;
        }
        if (payload.errorKind == ConnectorErrorKind.offline) {
          await _health.recordSkippedOffline(source: 'moodle', nowUtc: nowUtc);
          return false;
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

        if (!_canCommit(cancelToken, epochAtStart, isStillConnected)) return false;
        if (filteredCourses.isNotEmpty) await db.saveCourses(assignDistinctCourseColors(filteredCourses));
        final diffs = _diff.diffMoodle(
          isBaseline: isBaseline, nowUtc: nowUtc,
          previousAssessments: prevAssess, nextAssessments: scopedAssess,
          previousGrades: prevGrades, nextGrades: scopedGrades,
          previousPosts: prevPosts, nextPosts: scopedPosts,
        );
        if (!_canCommit(cancelToken, epochAtStart, isStillConnected)) return false;
        final rec = await _reconciler.reconcileAndPersist(
          db: db, semesterId: activeSemId, incoming: scopedAssess, nowUtc: nowUtc,
        );
        if (!_canCommit(cancelToken, epochAtStart, isStillConnected)) return false;
        newChanges..addAll(diffs)..addAll(rec.conflictChanges);
        await db.upsertGradeItems(scopedGrades);
        await db.upsertForumPosts(scopedPosts);

        if (filteredCourses.isNotEmpty) {
          await _health.clearAuthExpired('moodle');
          if (safeErrors.isEmpty) await db.setConfig('moodle_baseline_done', '1');
        } else if (safeErrors.isEmpty) {
          await _health.clearAuthExpired('moodle');
        }
        if (safeErrors.isNotEmpty) await _health.recordTransientFailure('moodle', nowUtc);
        await _recorder.recordRun(
          runId: runId, source: 'moodle', startedIso: startedIso,
          safeErrors: safeErrors, notes: payload.notes,
          fetched: scopedAssess.length,
          changes: diffs.length + rec.conflictChanges.length,
        );
        return filteredCourses.isNotEmpty || scopedAssess.isNotEmpty || scopedGrades.isNotEmpty || scopedPosts.isNotEmpty || newChanges.isNotEmpty;
      });
    } catch (e) {
      if (SyncRunRecorder.isCancelled(e, cancelToken)) return false;
      if (!_canCommit(cancelToken, epochAtStart, isStillConnected)) return false;
      await _commitLock.runExclusive(() async {
        if (!_canCommit(cancelToken, epochAtStart, isStillConnected)) return;
        await _recorder.recordFailure(
          source: 'moodle', label: 'Moodle', runId: runId, startedIso: startedIso,
          nowUtc: nowUtc, error: e, errors: errors,
        );
      });
      return false;
    }
  }

  Future<bool> syncGmail({
    required String activeSemId,
    required AuthState auth,
    required Future<String> Function() getAccessToken,
    required bool Function() isStillConnected,
    required DateTime nowUtc,
    required int epochAtStart,
    required bool manual,
    required List<String> errors,
    required List<ChangeEvent> newChanges,
    CancelToken? cancelToken,
  }) async {
    if (!_canCommit(cancelToken, epochAtStart, isStillConnected)) return false;
    if (!manual && await _health.isAuthExpired('gmail')) return false;
    if (await _health.shouldSkipForBackoff('gmail', nowUtc, manual: manual)) return false;

    final startedIso = nowUtc.toIso8601String();
    final runId = 'run_gmail_${nowUtc.microsecondsSinceEpoch}';
    try {
      final token = await getAccessToken();
      if (!_canCommit(cancelToken, epochAtStart, isStillConnected)) return false;
      final (baselineVal, lastEpochRaw, seenRaw, courses, slots) = await (
        db.getConfig('gmail_baseline_done'), db.getConfig('gmail_last_epoch'),
        db.getConfig('gmail_seen_ids'), db.loadCourses(semesterId: activeSemId), db.loadSlots(semesterId: activeSemId),
      ).wait;
      if (!_canCommit(cancelToken, epochAtStart, isStillConnected)) return false;

      final res = await _gmail.syncAcademic(
        accessToken: token,
        schedule: ScheduleData(courses: courses, slots: slots),
        nowUtc: nowUtc,
        studentEmail: auth.gmailEmail,
        lastCheckedEpoch: int.tryParse(lastEpochRaw ?? ''),
        previousSeenIds: SyncReconcileHelper.safeStringList(seenRaw),
        isBaseline: baselineVal != '1',
        cancelToken: cancelToken,
      );
      if (!_canCommit(cancelToken, epochAtStart, isStillConnected)) return false;

      return await _commitLock.runExclusive(() async {
        if (!_canCommit(cancelToken, epochAtStart, isStillConnected)) return false;
        if (res.isAuthExpired) {
          await _recorder.recordAuthExpired(
            source: 'gmail', title: 'Google session expired',
            summary: 'Reconnect Google in Settings to resume Gmail scanning.',
            errMsg: 'Google session expired. Reconnect in Settings.',
            runId: runId, startedIso: startedIso, nowUtc: nowUtc,
            errors: errors, newChanges: newChanges,
          );
          return newChanges.isNotEmpty;
        }
        if (res.errorKind == ConnectorErrorKind.offline) {
          await _health.recordSkippedOffline(source: 'gmail', nowUtc: nowUtc);
          return false;
        }

        final safeErrors = [for (final e in res.payload.errors) SyncRun.sanitizeErrorMessage(e) ?? e];
        errors.addAll(safeErrors);
        final rec = await _reconciler.reconcileAndPersist(
          db: db, semesterId: activeSemId, incoming: res.payload.assessments, nowUtc: nowUtc,
        );
        if (!_canCommit(cancelToken, epochAtStart, isStillConnected)) return false;
        newChanges..addAll(res.newChangeEvents)..addAll(rec.conflictChanges);
        await db.setConfig('gmail_seen_ids', jsonEncode(res.seenIds));

        if (res.advanceCursor) {
          await db.setConfig('gmail_last_epoch', res.checkedEpoch.toString());
          await db.setConfig('gmail_baseline_done', '1');
          await _health.clearAuthExpired('gmail');
        } else if (safeErrors.isNotEmpty) {
          await _health.recordTransientFailure('gmail', nowUtc);
        }
        await _recorder.recordRun(
          runId: runId, source: 'gmail', startedIso: startedIso,
          safeErrors: safeErrors, fetched: res.payload.assessments.length,
          changes: res.newChangeEvents.length + rec.conflictChanges.length,
        );
        return res.payload.assessments.isNotEmpty || newChanges.isNotEmpty;
      });
    } catch (e) {
      if (SyncRunRecorder.isCancelled(e, cancelToken)) return false;
      if (!_canCommit(cancelToken, epochAtStart, isStillConnected)) return false;
      return await _commitLock.runExclusive(() async {
        if (!_canCommit(cancelToken, epochAtStart, isStillConnected)) return false;
        final msg = e.toString().toLowerCase();
        if (msg.contains('expired') || msg.contains('invalid_grant')) {
          await _recorder.recordAuthExpired(
            source: 'gmail', title: 'Google session expired',
            summary: 'Reconnect Google in Settings to resume Gmail scanning.',
            errMsg: 'Google session expired. Reconnect in Settings.',
            runId: runId, startedIso: startedIso, nowUtc: nowUtc,
            errors: errors, newChanges: newChanges,
          );
          return newChanges.isNotEmpty;
        }
        await _recorder.recordFailure(
          source: 'gmail', label: 'Gmail', runId: runId, startedIso: startedIso,
          nowUtc: nowUtc, error: e, errors: errors,
        );
        return false;
      });
    }
  }

  Future<({bool changed, List<IcsFeedSubscription> updatedSubscriptions})> syncIcs({
    required String activeSemId,
    required List<IcsFeedSubscription> subscriptions,
    required DateTime nowUtc,
    required int epochAtStart,
    required List<String> errors,
    required List<ChangeEvent> newChanges,
    CancelToken? cancelToken,
  }) => _recorder.runIcsSync(
    ics: _ics, mutex: mutex, commitLock: _commitLock, reconciler: _reconciler,
    activeSemId: activeSemId, subscriptions: subscriptions,
    nowUtc: nowUtc, epochAtStart: epochAtStart,
    errors: errors, newChanges: newChanges, cancelToken: cancelToken,
  );
}
