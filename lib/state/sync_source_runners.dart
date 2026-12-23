import 'dart:convert';

import '../connectors/gmail/gmail_client.dart';
import '../connectors/ics/ics_client.dart';
import '../connectors/moodle/moodle_client.dart';
import '../core/db/app_store.dart';
import '../core/diff/diff_engine.dart';
import '../core/models/models.dart';
import '../core/util/async_mutex.dart';
import '../platform/secure_store.dart';
import 'auth_notifier.dart';

/// Per-source sync execution helpers invoked exclusively under `AsyncMutex`
/// by `SyncNotifier`, recording `SyncRun` audit entries cleanly.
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
       _ics = ics ?? IcsFeedClient();

  final AppStore db;
  final SecureSecretStore secrets;
  final AsyncMutex mutex;
  final MoodleClient _moodle;
  final GmailClient _gmail;
  final IcsFeedClient _ics;
  final _diff = const DiffEngine();

  Future<void> syncMoodle({
    required String activeSemId,
    required AuthState auth,
    required bool Function() isStillConnected,
    required DateTime nowUtc,
    required int epochAtStart,
    required List<String> errors,
    required List<ChangeEvent> newChanges,
  }) async {
    final token = await secrets.readMoodleToken();
    final moodleUrl = auth.moodleUrl;
    if (token == null || token.isEmpty || moodleUrl == null || !isStillConnected()) {
      return;
    }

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
      );
      if (mutex.mutationEpoch != epochAtStart || !isStillConnected()) return;

      final safeErrors = payload.errors
          .map((e) => SyncRun.sanitizeErrorMessage(e) ?? e)
          .toList();
      errors.addAll(safeErrors);
      final existingById = {for (final c in existingCourses) c.id: c};
      final filteredCourses = [
        for (final c in payload.courses)
          if (c.moodleId == null || !ignoredIds.contains(c.moodleId))
            _preserveCourseOverrides(c.copyWith(semesterId: activeSemId), existingById[c.id]),
      ];
      final ignoredCourseIds = {
        for (final c in payload.courses)
          if (c.moodleId != null && ignoredIds.contains(c.moodleId)) c.id,
      };
      final scopedAssess = [
        for (final a in payload.assessments)
          if (a.courseId == null || !ignoredCourseIds.contains(a.courseId))
            a.copyWith(semesterId: activeSemId),
      ];
      final scopedGrades = [
        for (final g in payload.grades)
          if (!ignoredCourseIds.contains(g.courseId)) g,
      ];
      final scopedPosts = [
        for (final p in payload.forumPosts)
          if (!ignoredCourseIds.contains(p.courseId)) p,
      ];
      if (filteredCourses.isNotEmpty) {
        await db.saveCourses(assignDistinctCourseColors(filteredCourses));
      }
      final diffs = _diff.diffMoodle(
        isBaseline: isBaseline,
        nowUtc: nowUtc,
        previousAssessments: prevAssess,
        nextAssessments: scopedAssess,
        previousGrades: prevGrades,
        nextGrades: scopedGrades,
        previousPosts: prevPosts,
        nextPosts: scopedPosts,
      );
      newChanges.addAll(diffs);

      await db.upsertAssessments(scopedAssess);
      await db.upsertGradeItems(scopedGrades);
      await db.upsertForumPosts(scopedPosts);
      if (filteredCourses.isNotEmpty && safeErrors.isEmpty) {
        await db.setConfig('moodle_baseline_done', '1');
      }
      await db.recordSyncRun(SyncRun(
        id: runId,
        source: 'moodle',
        status: safeErrors.isEmpty ? SyncRunStatus.succeeded : SyncRunStatus.partialSuccess,
        startedAtIso: startedIso,
        finishedAtIso: DateTime.now().toUtc().toIso8601String(),
        itemsFetched: scopedAssess.length,
        changesEmitted: diffs.length,
        errorMessage: safeErrors.isEmpty ? null : safeErrors.join('; '),
      ));
    } catch (e) {
      final safe = SyncRun.sanitizeErrorMessage(e.toString()) ?? 'Unknown error';
      errors.add('Moodle sync failed: $safe');
      await db.recordSyncRun(SyncRun(
        id: runId,
        source: 'moodle',
        status: SyncRunStatus.failedTransient,
        startedAtIso: startedIso,
        finishedAtIso: DateTime.now().toUtc().toIso8601String(),
        errorMessage: safe,
      ));
    }
  }

  Future<void> syncGmail({
    required String activeSemId,
    required AuthState auth,
    required Future<String> Function() getAccessToken,
    required bool Function() isStillConnected,
    required DateTime nowUtc,
    required int epochAtStart,
    required List<String> errors,
    required List<ChangeEvent> newChanges,
  }) async {
    if (!isStillConnected()) return;
    final startedIso = nowUtc.toIso8601String();
    final runId = 'run_gmail_${nowUtc.microsecondsSinceEpoch}';
    try {
      final token = await getAccessToken();
      final isBaseline = (await db.getConfig('gmail_baseline_done')) != '1';
      final lastEpoch = int.tryParse(await db.getConfig('gmail_last_epoch') ?? '');
      final seenIds = _safeList(await db.getConfig('gmail_seen_ids'));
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

      final safeErrors = res.payload.errors
          .map((e) => SyncRun.sanitizeErrorMessage(e) ?? e)
          .toList();
      errors.addAll(safeErrors);
      final scoped = [for (final a in res.payload.assessments) a.copyWith(semesterId: activeSemId)];
      await db.upsertAssessments(scoped);
      newChanges.addAll(res.newChangeEvents);
      if (safeErrors.isEmpty) {
        await db.setConfig('gmail_last_epoch', res.checkedEpoch.toString());
        await db.setConfig('gmail_seen_ids', jsonEncode(res.seenIds));
        await db.setConfig('gmail_baseline_done', '1');
      }
      await db.recordSyncRun(SyncRun(
        id: runId,
        source: 'gmail',
        status: safeErrors.isEmpty ? SyncRunStatus.succeeded : SyncRunStatus.partialSuccess,
        startedAtIso: startedIso,
        finishedAtIso: DateTime.now().toUtc().toIso8601String(),
        itemsFetched: scoped.length,
        changesEmitted: res.newChangeEvents.length,
        errorMessage: safeErrors.isEmpty ? null : safeErrors.join('; '),
      ));
    } catch (e) {
      final safe = SyncRun.sanitizeErrorMessage(e.toString()) ?? 'Unknown error';
      errors.add('Gmail sync failed: $safe');
      await db.recordSyncRun(SyncRun(
        id: runId,
        source: 'gmail',
        status: SyncRunStatus.failedTransient,
        startedAtIso: startedIso,
        finishedAtIso: DateTime.now().toUtc().toIso8601String(),
        errorMessage: safe,
      ));
    }
  }

  Future<void> syncIcs({
    required String activeSemId,
    required List<String> feedUrls,
    required DateTime nowUtc,
    required int epochAtStart,
    required List<String> errors,
  }) async {
    if (feedUrls.isEmpty) return;
    final startedIso = nowUtc.toIso8601String();
    final runId = 'run_ics_${nowUtc.microsecondsSinceEpoch}';
    try {
      final courses = await db.loadCourses(semesterId: activeSemId);
      final slots = await db.loadSlots(semesterId: activeSemId);
      final payload = await _ics.syncFeeds(
        feedUrls: feedUrls,
        schedule: ScheduleData(courses: courses, slots: slots),
      );
      if (mutex.mutationEpoch != epochAtStart) return;
      final safeErrors = payload.errors
          .map((e) => SyncRun.sanitizeErrorMessage(e) ?? e)
          .toList();
      errors.addAll(safeErrors);
      final scoped = [for (final a in payload.assessments) a.copyWith(semesterId: activeSemId)];
      await db.upsertAssessments(scoped);
      await db.recordSyncRun(SyncRun(
        id: runId,
        source: 'ics',
        status: safeErrors.isEmpty ? SyncRunStatus.succeeded : SyncRunStatus.partialSuccess,
        startedAtIso: startedIso,
        finishedAtIso: DateTime.now().toUtc().toIso8601String(),
        itemsFetched: scoped.length,
        errorMessage: safeErrors.isEmpty ? null : safeErrors.join('; '),
      ));
    } catch (e) {
      final safe = SyncRun.sanitizeErrorMessage(e.toString()) ?? 'Unknown error';
      errors.add('Calendar feed sync failed: $safe');
      await db.recordSyncRun(SyncRun(
        id: runId,
        source: 'ics',
        status: SyncRunStatus.failedTransient,
        startedAtIso: startedIso,
        finishedAtIso: DateTime.now().toUtc().toIso8601String(),
        errorMessage: safe,
      ));
    }
  }

  static Course _preserveCourseOverrides(Course incoming, Course? existing) {
    if (existing == null) return incoming;
    return incoming.copyWith(
      name: existing.nameOverridden ? existing.name : incoming.name,
      nameOverridden: existing.nameOverridden,
      studentSection: existing.studentSection ?? incoming.studentSection,
      attendanceTargetPercent: existing.attendanceTargetPercent,
      syllabusWeights: existing.syllabusWeights,
      colorHex: existing.colorHex != kDefaultCourseColorHex ? existing.colorHex : incoming.colorHex,
    );
  }

  static List<String> _safeList(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      final d = jsonDecode(raw);
      if (d is List) return d.map((e) => e.toString()).toList();
    } catch (_) {}
    return const [];
  }
}
