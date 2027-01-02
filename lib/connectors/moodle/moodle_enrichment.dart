import 'package:dio/dio.dart';

import '../../core/models/models.dart';
import '../../core/reconcile/reconciliation_matcher.dart';
import 'moodle_errors.dart';
import 'moodle_mappers.dart';
import 'moodle_sync_tasks.dart';

/// Assignment submission enrichment, quiz attempt enrichment, gradebook-to-
/// assessment score/status linking, and same-source forum deduplication (`UC-05.4`).
class MoodleEnrichment {
  static final RegExp _nonWordRe = RegExp(r'[^a-z\u0600-\u06FF\s]+');
  static final RegExp _wsRe = RegExp(r'\s+');

  static Future<Assessment> enrichSubmission({
    required MoodleWsCaller callWs,
    required String baseUrl,
    required String token,
    required int userId,
    required Assessment assessment,
    required SubmissionStatus? previousStatus,
    required List<String> errors,
    void Function(int extensionEpoch)? onExtensionEpoch,
    CancelToken? cancelToken,
  }) async {
    if (assessment.moodleAssignId == null) return assessment;
    try {
      final raw = await callWs(
        baseUrl: baseUrl,
        token: token,
        function: 'mod_assign_get_submission_status',
        params: {'assignid': assessment.moodleAssignId, 'userid': userId},
        cancelToken: cancelToken,
      );
      if (raw is! Map<String, dynamic>) {
        return _preservePrevious(assessment, previousStatus);
      }
      onExtensionEpoch?.call(MoodleMappers.extractExtensionEpoch(raw));
      return MoodleMappers.applySubmissionStatus(assessment, raw);
    } on MoodleException {
      rethrow;
    } catch (e) {
      if (MoodleSyncTasks.isCancelled(e, cancelToken)) return assessment;
      MoodleSyncTasks.addUnique(
        errors,
        'Could not check submission status for ${assessment.title}.',
      );
      return _preservePrevious(assessment, previousStatus);
    }
  }

  static int? extractQuizId(Assessment quiz) {
    const prefix = 'moodle:quiz:';
    if (!quiz.id.startsWith(prefix)) return null;
    return int.tryParse(quiz.id.substring(prefix.length));
  }

  static bool shouldEnrichQuiz(Assessment quiz, DateTime nowUtc) {
    if (extractQuizId(quiz) == null) return false;
    return MoodleSyncTasks.isWithinSubmissionLookback(quiz.dateIso, nowUtc);
  }

  /// Fetches `mod_quiz_get_user_attempts` for one Moodle quiz and maps multi-
  /// attempt status deterministically (`graded` > `submitted` > `draft` > `notSubmitted`).
  static Future<Assessment> enrichQuizAttempt({
    required MoodleWsCaller callWs,
    required String baseUrl,
    required String token,
    required int userId,
    required Assessment quiz,
    required SubmissionStatus? previousStatus,
    CancelToken? cancelToken,
  }) async {
    final quizId = extractQuizId(quiz);
    if (quizId == null) return quiz;
    try {
      final raw = await callWs(
        baseUrl: baseUrl,
        token: token,
        function: 'mod_quiz_get_user_attempts',
        params: {'quizid': quizId, 'userid': userId, 'status': 'all'},
        cancelToken: cancelToken,
      );
      if (raw is! Map<String, dynamic>) {
        return _preservePrevious(quiz, previousStatus);
      }
      final attempts = (raw['attempts'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .toList();
      final status = classifyQuizAttempts(attempts);
      return quiz.copyWith(
        submissionStatus: status,
        gradingStatus: status == SubmissionStatus.graded ? 'graded' : null,
      );
    } on MoodleException catch (e) {
      if (e.isAuthExpired) rethrow;
      // Gracefully tolerate disabled quiz-attempts capability or server bugs.
      return _preservePrevious(quiz, previousStatus);
    } catch (e) {
      if (MoodleSyncTasks.isCancelled(e, cancelToken)) return quiz;
      return _preservePrevious(quiz, previousStatus);
    }
  }

  static SubmissionStatus classifyQuizAttempts(List<Map<String, dynamic>> attempts) {
    var hasFinished = false;
    var hasGraded = false;
    var hasInProgress = false;
    for (final a in attempts) {
      final state = (a['state']?.toString() ?? '').trim().toLowerCase();
      if (state == 'finished') {
        hasFinished = true;
        if (a['sumgrades'] != null) hasGraded = true;
      } else if (state == 'inprogress') {
        hasInProgress = true;
      }
    }
    if (hasGraded) return SubmissionStatus.graded;
    if (hasFinished) return SubmissionStatus.submitted;
    if (hasInProgress) return SubmissionStatus.draft;
    return SubmissionStatus.notSubmitted;
  }

  /// Cross-enriches Moodle assignments & quizzes using already-fetched gradebook
  /// items (`itemmodule == 'assign'|'quiz'`, `iteminstance == id`) when graded.
  static List<Assessment> applyGradebookToAssessments({
    required List<Assessment> assessments,
    required List<GradeItem> grades,
  }) {
    if (assessments.isEmpty || grades.isEmpty) return assessments;
    final byModuleInstance = <String, GradeItem>{};
    for (final g in grades) {
      final mod = g.itemModule?.trim().toLowerCase();
      final inst = g.moodleItemInstance;
      if (mod == null || inst == null) continue;
      if (mod != 'assign' && mod != 'quiz') continue;
      byModuleInstance['${Course.normalizeCourseCode(g.courseId)}|$mod|$inst'] = g;
    }
    if (byModuleInstance.isEmpty) return assessments;

    return [
      for (final a in assessments) _enrichOneFromGradebook(a, byModuleInstance),
    ];
  }

  static Assessment _enrichOneFromGradebook(
    Assessment a,
    Map<String, GradeItem> lookup,
  ) {
    final cid = a.courseId;
    if (cid == null) return a;
    final normCid = Course.normalizeCourseCode(cid);
    GradeItem? grade;
    if (a.moodleAssignId != null) {
      grade = lookup['$normCid|assign|${a.moodleAssignId}'];
    } else {
      final qid = extractQuizId(a);
      if (qid != null) grade = lookup['$normCid|quiz|$qid'];
    }
    if (grade == null) return a;

    final hasScore = grade.rawScore != null;
    final hasFb = grade.feedback != null && grade.feedback!.trim().isNotEmpty;
    if (!hasScore && !hasFb) return a;

    final promoteGraded = hasScore && a.submissionStatus != SubmissionStatus.graded;
    final curState = a.effectiveLifecycleState;
    final nextState = (promoteGraded &&
            curState != AssessmentLifecycleState.archived &&
            curState != AssessmentLifecycleState.dismissed)
        ? AssessmentLifecycleState.graded
        : null;

    return a.copyWith(
      rawScore: grade.rawScore ?? a.rawScore,
      maxScore: grade.maxScore ?? a.maxScore,
      feedback: hasFb ? grade.feedback : a.feedback,
      submissionStatus: promoteGraded ? SubmissionStatus.graded : null,
      gradingStatus: hasScore ? 'graded' : a.gradingStatus,
      lifecycleState: nextState,
    );
  }

  /// Drops forum-parsed announcements that duplicate an authoritative Moodle
  /// assignment or quiz in the same course (`UC-05.4` Step 5).
  static List<Assessment> deduplicateForumAssessments({
    required List<Assessment> forumAssessments,
    required List<Assessment> authoritative,
  }) {
    if (forumAssessments.isEmpty || authoritative.isEmpty) return forumAssessments;
    final indexed = <String, List<Assessment>>{};
    for (final auth in authoritative) {
      final cid = auth.courseId;
      if (cid == null) continue;
      final key = '${Course.normalizeCourseCode(cid)}|${auth.type.name}';
      (indexed[key] ??= []).add(auth);
    }
    if (indexed.isEmpty) return forumAssessments;
    return [
      for (final f in forumAssessments)
        if (!_matchesAnyAuthoritative(f, indexed)) f,
    ];
  }

  static bool _matchesAnyAuthoritative(
    Assessment forumItem,
    Map<String, List<Assessment>> indexed,
  ) {
    final fCourse = forumItem.courseId;
    if (fCourse == null) return false;
    final candidates =
        indexed['${Course.normalizeCourseCode(fCourse)}|${forumItem.type.name}'];
    if (candidates == null) return false;
    final fSeq = ReconciliationMatcher.extractSequenceNumber(forumItem.title);

    for (final auth in candidates) {
      if (!_withinDays(auth.dateIso, forumItem.dateIso, 14)) continue;

      final aSeq = ReconciliationMatcher.extractSequenceNumber(auth.title);
      if (fSeq != null && aSeq != null && fSeq != aSeq) continue;

      final sim = ReconciliationMatcher.titleTokenSimilarity(auth.title, forumItem.title);
      final seqExact = fSeq != null && aSeq != null && fSeq == aSeq;
      if (sim >= 0.65 || (seqExact && _sharesNonNumericKeyword(auth.title, forumItem.title))) {
        return true;
      }
    }
    return false;
  }

  static bool _sharesNonNumericKeyword(String a, String b) {
    const stop = {'the', 'of', 'in', 'on', 'for', 'and', 'to', 'a', 'an', 'course', 'class', 'online', 'upload'};
    Set<String> words(String s) => s
        .toLowerCase()
        .replaceAll(_nonWordRe, ' ')
        .split(_wsRe)
        .where((w) => w.length >= 2 && !stop.contains(w))
        .toSet();
    return words(a).intersection(words(b)).isNotEmpty;
  }

  static bool _withinDays(String? isoA, String? isoB, int maxDays) {
    if (isoA == null || isoB == null) return true;
    final a = DateTime.tryParse(isoA);
    final b = DateTime.tryParse(isoB);
    if (a == null || b == null) return true;
    return a.difference(b).inDays.abs() <= maxDays;
  }

  static Assessment _preservePrevious(Assessment item, SubmissionStatus? prev) =>
      prev != null ? item.copyWith(submissionStatus: prev) : item;
}
