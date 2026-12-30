import 'package:dio/dio.dart';

import '../../core/models/models.dart';
import 'moodle_enrichment.dart';
import 'moodle_errors.dart';
import 'moodle_grade_mapper.dart';
import 'moodle_mappers.dart';
import 'moodle_sync_cache.dart';
import 'moodle_sync_tasks.dart';

/// Wave 2 incremental enrichment: gradebook-first short-circuiting + delta
/// watermarks for assignments, quizzes, and forums (`UC-05.4`).
class MoodleIncrementalWaves {
  /// Wave 2: runs gradebook-first pre-enrichment, then enriches only uncached /
  /// ungraded assignments, quizzes, and changed forums in a bounded task pool.
  static Future<({
    List<Assessment> authoritative,
    List<ForumPost> forumPosts,
    MoodleSyncCache nextCache,
    MoodleException? authEx,
  })> runWave2Incremental({
    required MoodleWsCaller callWs,
    required String cleanBase,
    required String token,
    required int userId,
    required DateTime nowUtc,
    required Map<int, Course> byMoodleId,
    required Map<String, int> moodleIdByCourseId,
    required List<Assessment> baseAssignments,
    required List<Assessment> quizzes,
    required List<Map<String, dynamic>> rawForums,
    required List<GradeItem> grades,
    required Set<int> wave1BrokenCourses,
    required Map<int, AssignmentCacheEntry> assignWatermarks,
    required Map<int, QuizCacheEntry> quizWatermarks,
    required Map<String, SubmissionStatus> previousSubmissionStatuses,
    required List<ForumPost> previousForumPosts,
    required MoodleSyncCache? previousCache,
    required List<String> errors,
    required List<String> notes,
    CancelToken? cancelToken,
  }) async {
    final preAssign = MoodleEnrichment.applyGradebookToAssessments(
      assessments: baseAssignments, grades: grades,
    );
    final preQuizzes = MoodleEnrichment.applyGradebookToAssessments(
      assessments: quizzes, grades: grades,
    );

    MoodleException? authEx;
    final brokenCourses = Set<int>.from(wave1BrokenCourses);
    final enrichedAssign = List<Assessment>.from(preAssign);
    final enrichedQuizzes = List<Assessment>.from(preQuizzes);
    final postsByForum = List<List<ForumPost>>.generate(rawForums.length, (_) => const []);
    final nextAssignCache = Map<int, AssignmentCacheEntry>.from(assignWatermarks);
    final nextQuizCache = Map<int, QuizCacheEntry>.from(quizWatermarks);
    final nextForumCache = <int, ForumCacheEntry>{};
    final prevPostsById = {for (final p in previousForumPosts) p.id: p};
    final tasks = <Future<void> Function()>[];

    for (var i = 0; i < preAssign.length; i++) {
      final a = preAssign[i];
      final aid = a.moodleAssignId;
      final mCid = a.courseId != null ? moodleIdByCourseId[a.courseId!] : null;
      final prevStatus = previousSubmissionStatuses[a.id];
      final prevEntry = aid != null ? previousCache?.assignments[aid] : null;
      final curEntry = aid != null ? assignWatermarks[aid] : null;
      final unchanged = prevEntry != null && curEntry != null && prevEntry.matchesMetadata(curEntry);
      final cachedExt = unchanged ? prevEntry.extensionDueEpoch : 0;
      final hasUnverifiedExt = (prevEntry?.extensionDueEpoch ?? 0) > 0 && !unchanged;

      void applyCachedFallback(int idx) {
        var next = cachedExt > 0 ? MoodleMappers.applyExtensionEpoch(a, cachedExt) : a;
        if (a.rawScore == null && prevStatus != null) next = next.copyWith(submissionStatus: prevStatus);
        enrichedAssign[idx] = next;
        if (aid != null && curEntry != null && cachedExt > 0) {
          nextAssignCache[aid] = curEntry.withExtension(cachedExt);
        }
      }

      final gradedSkip = a.rawScore != null &&
          !hasUnverifiedExt &&
          (a.cutoffIso == null || prevStatus == SubmissionStatus.graded);
      if (gradedSkip ||
          (mCid != null && brokenCourses.contains(mCid)) ||
          !MoodleSyncTasks.shouldEnrichSubmission(a, nowUtc) ||
          (prevStatus == SubmissionStatus.graded && unchanged)) {
        applyCachedFallback(i);
        continue;
      }
      final idx = i;
      tasks.add(() async {
        if (mCid != null && brokenCourses.contains(mCid)) {
          applyCachedFallback(idx);
          return;
        }
        try {
          enrichedAssign[idx] = await MoodleEnrichment.enrichSubmission(
            callWs: callWs, baseUrl: cleanBase, token: token, userId: userId,
            assessment: a, previousStatus: prevStatus, errors: errors,
            onExtensionEpoch: (ext) {
              if (aid != null && curEntry != null && ext > 0) {
                nextAssignCache[aid] = curEntry.withExtension(ext);
              }
            },
            cancelToken: cancelToken,
          );
        } on MoodleException catch (e) {
          if (e.isAuthExpired) { authEx ??= e; return; }
          if (e.isServerError) {
            if (mCid != null && brokenCourses.add(mCid)) {
              final label = byMoodleId[mCid]?.displayName ?? a.courseName ?? 'this course';
              MoodleSyncTasks.addUnique(notes, MoodleSyncTasks.brokenGradebookNote(label));
            }
          } else if (e.isModuleDisabled) { MoodleSyncTasks.addUnique(notes, e.message); }
          else { MoodleSyncTasks.addUnique(errors, e.message); }
          applyCachedFallback(idx);
        }
      });
    }

    for (var i = 0; i < preQuizzes.length; i++) {
      final q = preQuizzes[i];
      final qid = MoodleEnrichment.extractQuizId(q);
      final prevStatus = previousSubmissionStatuses[q.id];
      final prevEntry = qid != null ? previousCache?.quizzes[qid] : null;
      final curEntry = qid != null ? quizWatermarks[qid] : null;
      final unchanged = prevEntry != null && curEntry != null && prevEntry.matchesMetadata(curEntry);
      final closedLongAgo = curEntry != null && curEntry.closedMoreThanDaysAgo(nowUtc, 14);

      if (q.rawScore != null ||
          !MoodleEnrichment.shouldEnrichQuiz(q, nowUtc) ||
          (prevStatus == SubmissionStatus.graded && unchanged) ||
          (prevStatus == SubmissionStatus.submitted && unchanged && closedLongAgo)) {
        if (q.rawScore == null && prevStatus != null) {
          enrichedQuizzes[i] = q.copyWith(submissionStatus: prevStatus);
        }
        continue;
      }
      final idx = i;
      tasks.add(() async {
        try {
          enrichedQuizzes[idx] = await MoodleEnrichment.enrichQuizAttempt(
            callWs: callWs, baseUrl: cleanBase, token: token, userId: userId,
            quiz: q, previousStatus: prevStatus, cancelToken: cancelToken,
          );
        } on MoodleException catch (e) {
          if (e.isAuthExpired) authEx ??= e;
        }
      });
    }

    for (var i = 0; i < rawForums.length; i++) {
      final idx = i;
      final f = rawForums[i];
      final forumId = (f['id'] as num?)?.toInt();
      final course = byMoodleId[(f['course'] as num?)?.toInt()];
      if (forumId == null || course == null) continue;
      final rawTm = (f['timemodified'] as num?)?.toInt();
      final rawNd = (f['numdiscussions'] as num?)?.toInt();
      final hasWatermark = rawTm != null || rawNd != null;
      final prevForum = previousCache?.forums[forumId];
      if (hasWatermark &&
          prevForum != null &&
          prevForum.matches(timeModified: rawTm ?? -1, numDiscussions: rawNd ?? -1, courseId: course.id) &&
          prevForum.postIds.every(prevPostsById.containsKey)) {
        postsByForum[idx] = [for (final pid in prevForum.postIds) prevPostsById[pid]!];
        nextForumCache[forumId] = prevForum;
        continue;
      }
      final fName = MoodleGradeMapper.stripHtml(f['name']?.toString() ?? 'Forum');
      tasks.add(() async {
        try {
          final rawDisc = await callWs(
            baseUrl: cleanBase, token: token,
            function: 'mod_forum_get_forum_discussions',
            params: {'forumid': forumId, 'perpage': 15},
            cancelToken: cancelToken,
          );
          if (rawDisc is Map<String, dynamic>) {
            final mapped = MoodleMappers.mapDiscussions(
              rawDisc: rawDisc, course: course, forumName: fName, cleanBase: cleanBase,
            );
            postsByForum[idx] = mapped;
            if (hasWatermark) {
              nextForumCache[forumId] = ForumCacheEntry(
                timeModified: rawTm ?? -1, numDiscussions: rawNd ?? -1,
                courseId: course.id, postIds: [for (final p in mapped) p.id],
              );
            }
          }
        } on MoodleException catch (e) {
          if (e.isAuthExpired) { authEx ??= e; }
          else if (e.isModuleDisabled || e.isServerError) { MoodleSyncTasks.addUnique(notes, e.message); }
          else { MoodleSyncTasks.addUnique(errors, e.message); }
        } catch (e) {
          if (!MoodleSyncTasks.isCancelled(e, cancelToken)) {
            MoodleSyncTasks.addUnique(errors, 'Could not load one course forum ($fName).');
          }
        }
      });
    }

    await MoodleSyncTasks.runTaskPool(
      tasks, cancelToken: cancelToken, shouldAbort: () => authEx != null,
    );

    return (
      authoritative: <Assessment>[...enrichedAssign, ...enrichedQuizzes],
      forumPosts: [for (final list in postsByForum) ...list],
      nextCache: MoodleSyncCache(
        forums: nextForumCache,
        assignments: nextAssignCache,
        quizzes: nextQuizCache,
        brokenGradebookEpochSec: MoodleSyncCache.mergeBrokenGradebookEpochs(
          previous: previousCache, brokenCourses: brokenCourses, nowUtc: nowUtc,
        ),
      ),
      authEx: authEx,
    );
  }
}
