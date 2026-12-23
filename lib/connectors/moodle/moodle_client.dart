import 'package:dio/dio.dart';

import '../../core/models/models.dart';
import '../connector.dart';

class MoodleSiteInfo {
  const MoodleSiteInfo({
    required this.siteName,
    required this.userId,
    required this.fullName,
    required this.username,
    required this.siteUrl,
  });

  final String siteName;
  final int userId;
  final String fullName;
  final String username;
  final String siteUrl;
}

class MoodleException implements Exception {
  const MoodleException(this.message);
  final String message;
  @override
  String toString() => 'MoodleException: $message';
}

/// First-class Moodle Mobile Web Services client (`POST /webservice/rest/server.php`).
///
/// Handles real-world quirks observed on university Moodle servers:
/// - Direct username/password login via `/login/token.php?service=moodle_mobile_app`
/// - Dynamic course discovery + alias matching for dual registration/Moodle codes
/// - Skips distorted `itemtype == "course"` totals while keeping item scores,
///   TA feedback text, and gradebook attendance percentages
/// - Normalizes untouched submission statuses (`""`, `"none"`, `"new"`) to
///   [SubmissionStatus.notSubmitted]
/// - Catches per-endpoint failures cleanly into `errors[]` so partial failures
///   never wipe or falsely diff existing state
class MoodleClient {
  MoodleClient({Dio? dio})
    : _dio = dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 15),
              receiveTimeout: const Duration(seconds: 25),
              contentType: Headers.formUrlEncodedContentType,
            ),
          );

  final Dio _dio;

  static String normalizeBaseUrl(String raw) {
    var u = raw.trim();
    if (u.toLowerCase().startsWith('http://')) {
      throw const MoodleException(
        'Refusing insecure http:// Moodle URL. Use https://.',
      );
    }
    if (!u.toLowerCase().startsWith('https://')) {
      u = 'https://$u';
    }
    final uri = Uri.tryParse(u);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      throw const MoodleException('Enter a valid HTTPS Moodle URL.');
    }
    return u.replaceAll(RegExp(r'/+$'), '');
  }

  /// Exchanges username + password for a Moodle Mobile `wstoken`.
  /// Password is never stored by QuizRadar.
  Future<String> loginWithPassword({
    required String baseUrl,
    required String username,
    required String password,
    String service = 'moodle_mobile_app',
  }) async {
    final url = '${normalizeBaseUrl(baseUrl)}/login/token.php';
    final res = await _dio.post<dynamic>(
      url,
      data: {
        'username': username.trim(),
        'password': password,
        'service': service,
      },
    );
    final data = res.data;
    if (data is! Map<String, dynamic>) {
      throw const MoodleException('Unexpected response from Moodle login.');
    }
    if (data['error'] != null) {
      throw MoodleException(data['error'].toString());
    }
    final token = (data['token'] as String?)?.trim() ?? '';
    if (token.isEmpty) {
      throw const MoodleException('Moodle did not return an access token.');
    }
    return token;
  }

  Future<dynamic> callWs({
    required String baseUrl,
    required String token,
    required String function,
    Map<String, dynamic> params = const {},
  }) async {
    final url = '${normalizeBaseUrl(baseUrl)}/webservice/rest/server.php';
    final body = <String, dynamic>{
      'wstoken': token,
      'wsfunction': function,
      'moodlewsrestformat': 'json',
      ...params,
    };
    final res = await _dio.post<dynamic>(url, data: body);
    final data = res.data;
    if (data is Map<String, dynamic> && data['exception'] != null) {
      final msg = data['message'] ?? data['errorcode'] ?? data['exception'];
      throw MoodleException('$function failed: $msg');
    }
    return data;
  }

  Future<MoodleSiteInfo> fetchSiteInfo({
    required String baseUrl,
    required String token,
  }) async {
    final raw = await callWs(
      baseUrl: baseUrl,
      token: token,
      function: 'core_webservice_get_site_info',
    ) as Map<String, dynamic>;

    return MoodleSiteInfo(
      siteName: (raw['sitename'] as String? ?? 'Moodle').trim(),
      userId: (raw['userid'] as num).toInt(),
      fullName: (raw['fullname'] as String? ?? '').trim(),
      username: (raw['username'] as String? ?? '').trim(),
      siteUrl: normalizeBaseUrl((raw['siteurl'] as String?) ?? baseUrl),
    );
  }

  Future<SyncPayload> syncAll({
    required String baseUrl,
    required String token,
    required ScheduleData existingSchedule,
    required DateTime nowUtc,
    int? cachedUserId,
    Map<String, SubmissionStatus> previousSubmissionStatuses = const {},
  }) async {
    final cleanBase = normalizeBaseUrl(baseUrl);
    final errors = <String>[];
    final nowIso = nowUtc.toUtc().toIso8601String();

    final userId = cachedUserId ??
        (await fetchSiteInfo(baseUrl: cleanBase, token: token)).userId;

    // 1. Enrolled courses
    final courses = <Course>[];
    final moodleIdToCourse = <int, Course>{};
    try {
      final rawCourses = await callWs(
        baseUrl: cleanBase,
        token: token,
        function: 'core_enrol_get_users_courses',
        params: {'userid': userId},
      );
      if (rawCourses is List) {
        var colorIdx = 0;
        for (final item in rawCourses.whereType<Map<String, dynamic>>()) {
          final mId = (item['id'] as num?)?.toInt();
          if (mId == null) continue;
          final shortName = _stripHtml(item['shortname']?.toString() ?? '');
          final fullName = _stripHtml(item['fullname']?.toString() ?? '');
          final extractedCode = _extractCourseCode('$shortName $fullName') ??
              (shortName.isNotEmpty ? shortName : 'MOODLE-$mId');

          // Preserve user's canonical course & aliases if already known.
          final existing = existingSchedule.courses.cast<Course?>().firstWhere(
                (c) =>
                    c != null &&
                    (c.moodleId == mId || c.matchesCode(extractedCode)),
                orElse: () => null,
              );
          final course = existing != null
              ? existing.copyWith(
                  moodleId: mId,
                  name: existing.name.isNotEmpty ? existing.name : fullName,
                  aliases: {
                    ...existing.aliases,
                    if (!existing.matchesCode(extractedCode)) extractedCode,
                  }.toList(),
                )
              : Course(
                  id: extractedCode,
                  name: fullName.isNotEmpty ? fullName : extractedCode,
                  moodleId: mId,
                  colorHex: _palette[colorIdx++ % _palette.length],
                );
          courses.add(course);
          moodleIdToCourse[mId] = course;
        }
      }
    } catch (e) {
      errors.add('Courses: $e');
    }

    if (moodleIdToCourse.isEmpty) {
      return SyncPayload(courses: courses, errors: errors);
    }

    final courseIds = moodleIdToCourse.keys.toList();
    final courseIdParams = {
      for (var i = 0; i < courseIds.length; i++) 'courseids[$i]': courseIds[i],
    };

    final assessments = <Assessment>[];
    final grades = <GradeItem>[];
    final forumPosts = <ForumPost>[];

    // 2. Assignments + submission statuses
    try {
      final rawAssign = await callWs(
        baseUrl: cleanBase,
        token: token,
        function: 'mod_assign_get_assignments',
        params: courseIdParams,
      ) as Map<String, dynamic>;

      final assignCourses =
          (rawAssign['courses'] as List<dynamic>? ?? const [])
              .whereType<Map<String, dynamic>>();

      final pendingStatusFutures = <Future<Assessment>>[];
      for (final cObj in assignCourses) {
        final mCourseId = (cObj['id'] as num?)?.toInt();
        final course = moodleIdToCourse[mCourseId];
        if (course == null) continue;
        final list = (cObj['assignments'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>();
        for (final a in list) {
          final assignId = (a['id'] as num?)?.toInt();
          if (assignId == null) continue;
          final cmid = (a['cmid'] as num?)?.toInt();
          final name = _stripHtml(a['name']?.toString() ?? 'Assignment');
          final dueEpoch = (a['duedate'] as num?)?.toInt() ?? 0;
          final cutoffEpoch = (a['cutoffdate'] as num?)?.toInt() ?? 0;
          final intro = _stripHtml(a['intro']?.toString() ?? '');

          final baseAssessment = Assessment(
            id: 'moodle:assign:$assignId',
            courseId: course.id,
            courseName: course.name,
            title: name,
            type: _inferMoodleType(name),
            source: AssessmentSource.moodle,
            dateIso: dueEpoch > 0 ? _epochToDateIso(dueEpoch) : null,
            cutoffIso: cutoffEpoch > 0 ? _epochToUtcIso(cutoffEpoch) : null,
            startTime: dueEpoch > 0 ? _epochToLocalHm(dueEpoch) : null,
            moodleAssignId: assignId,
            moodleCmid: cmid,
            sourceUrl: cmid != null
                ? '$cleanBase/mod/assign/view.php?id=$cmid'
                : null,
            sourceSnippet: intro.isNotEmpty ? _truncate(intro, 400) : null,
            provenanceNote: 'Synced directly from Moodle assignment.',
            updatedAtIso: nowIso,
          );

          pendingStatusFutures.add(
            _enrichSubmissionStatus(
              baseUrl: cleanBase,
              token: token,
              userId: userId,
              assessment: baseAssessment,
              previousStatus: previousSubmissionStatuses[baseAssessment.id],
              errors: errors,
            ),
          );
        }
      }
      assessments.addAll(await Future.wait(pendingStatusFutures));
    } catch (e) {
      errors.add('Assignments: $e');
    }

    // 3. Quizzes (best-effort)
    try {
      final rawQuizzes = await callWs(
        baseUrl: cleanBase,
        token: token,
        function: 'mod_quiz_get_quizzes_by_courses',
        params: courseIdParams,
      ) as Map<String, dynamic>;

      for (final q in (rawQuizzes['quizzes'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()) {
        final qid = (q['id'] as num?)?.toInt();
        final mCourseId = (q['course'] as num?)?.toInt();
        final course = moodleIdToCourse[mCourseId];
        if (qid == null || course == null) continue;
        final cmid = (q['coursemodule'] as num?)?.toInt();
        final closeEpoch = (q['timeclose'] as num?)?.toInt() ?? 0;
        final openEpoch = (q['timeopen'] as num?)?.toInt() ?? 0;
        final refEpoch = closeEpoch > 0 ? closeEpoch : openEpoch;
        assessments.add(
          Assessment(
            id: 'moodle:quiz:$qid',
            courseId: course.id,
            courseName: course.name,
            title: _stripHtml(q['name']?.toString() ?? 'Online Quiz'),
            type: AssessmentType.onlineQuiz,
            source: AssessmentSource.moodle,
            dateIso: refEpoch > 0 ? _epochToDateIso(refEpoch) : null,
            startTime: openEpoch > 0 ? _epochToLocalHm(openEpoch) : null,
            endTime: closeEpoch > 0 ? _epochToLocalHm(closeEpoch) : null,
            moodleCmid: cmid,
            sourceUrl: cmid != null
                ? '$cleanBase/mod/quiz/view.php?id=$cmid'
                : null,
            provenanceNote: 'Synced directly from Moodle quiz.',
            updatedAtIso: nowIso,
          ),
        );
      }
    } catch (_) {
      // Some Moodle sites disable mod_quiz webservices; silently continue.
    }

    // 4. Gradebook items (includes TA feedback & attendance percentages; skips distorted course totals)
    await Future.wait(
      courseIds.map((mCourseId) async {
        final course = moodleIdToCourse[mCourseId]!;
        try {
          final rawGrades = await callWs(
            baseUrl: cleanBase,
            token: token,
            function: 'gradereport_user_get_grade_items',
            params: {'courseid': mCourseId, 'userid': userId},
          ) as Map<String, dynamic>;

          final userGrades =
              (rawGrades['usergrades'] as List<dynamic>? ?? const [])
                  .whereType<Map<String, dynamic>>();
          if (userGrades.isEmpty) return;

          final items =
              (userGrades.first['gradeitems'] as List<dynamic>? ?? const [])
                  .whereType<Map<String, dynamic>>();
          for (final item in items) {
            final itemType = item['itemtype']?.toString() ?? '';
            // Skip course & category subtotals to avoid distorted totals and double-counting.
            if (itemType == 'course' || itemType == 'category') continue;
            final itemId = (item['id'] as num?)?.toInt();
            if (itemId == null) continue;
            final module = item['itemmodule']?.toString();
            final rawName = _stripHtml(item['itemname']?.toString() ?? '');
            final fallbackName = (module != null && module.isNotEmpty)
                ? '${module[0].toUpperCase()}${module.substring(1)}'
                : 'Grade item';
            final name = rawName.isNotEmpty ? rawName : fallbackName;
            final feedback = _truncate(
              _stripHtml(item['feedback']?.toString() ?? ''),
              400,
            );
            final rawScore = (item['graderaw'] as num?)?.toDouble();
            final maxScore = (item['grademax'] as num?)?.toDouble();
            final pctStr = _stripHtml(
              item['percentageformatted']?.toString() ?? '',
            );
            final pct = double.tryParse(pctStr.replaceAll('%', '').trim());

            grades.add(
              GradeItem(
                id: 'moodle:grade:$itemId',
                courseId: course.id,
                moodleItemId: itemId,
                name: name,
                itemModule: module,
                isAttendance: GradeItem.detectAttendance(name, module),
                rawScore: rawScore,
                maxScore: maxScore,
                formattedGrade: _stripHtml(
                  item['gradeformatted']?.toString() ?? '',
                ),
                percentage: pct,
                feedback: feedback.isNotEmpty ? feedback : null,
                updatedAtIso: nowIso,
              ),
            );
          }
        } catch (e) {
          errors.add('Grades (${course.id}): $e');
        }
      }),
    );

    // 5. Course forum announcements (perpage = 15 to avoid missing bursts)
    try {
      final rawForums = await callWs(
        baseUrl: cleanBase,
        token: token,
        function: 'mod_forum_get_forums_by_courses',
        params: courseIdParams,
      );
      if (rawForums is List) {
        final forums = rawForums.whereType<Map<String, dynamic>>().toList();
        await Future.wait(
          forums.map((f) async {
            final forumId = (f['id'] as num?)?.toInt();
            final mCourseId = (f['course'] as num?)?.toInt();
            final course = moodleIdToCourse[mCourseId];
            if (forumId == null || course == null) return;
            final forumName = _stripHtml(f['name']?.toString() ?? 'Forum');
            try {
              final rawDisc = await callWs(
                baseUrl: cleanBase,
                token: token,
                function: 'mod_forum_get_forum_discussions',
                params: {'forumid': forumId, 'perpage': 15},
              ) as Map<String, dynamic>;
              for (final d
                  in (rawDisc['discussions'] as List<dynamic>? ?? const [])
                      .whereType<Map<String, dynamic>>()) {
                final discId =
                    (d['discussion'] as num? ?? d['id'] as num?)?.toInt();
                if (discId == null) continue;
                forumPosts.add(
                  ForumPost(
                    id: 'moodle:forum:$discId',
                    courseId: course.id,
                    forumName: forumName,
                    subject: _stripHtml(
                      d['subject']?.toString() ?? d['name']?.toString() ?? '',
                    ),
                    author: d['userfullname']?.toString(),
                    message: _truncate(
                      _stripHtml(d['message']?.toString() ?? ''),
                      400,
                    ),
                    modifiedEpoch: (d['timemodified'] as num?)?.toInt() ?? 0,
                    replyCount: (d['numreplies'] as num?)?.toInt() ?? 0,
                    url: '$cleanBase/mod/forum/discuss.php?d=$discId',
                  ),
                );
              }
            } catch (e) {
              errors.add('Forum $forumId: $e');
            }
          }),
        );
      }
    } catch (e) {
      errors.add('Forums: $e');
    }

    return SyncPayload(
      courses: courses,
      assessments: assessments,
      grades: grades,
      forumPosts: forumPosts,
      errors: errors,
    );
  }

  Future<Assessment> _enrichSubmissionStatus({
    required String baseUrl,
    required String token,
    required int userId,
    required Assessment assessment,
    SubmissionStatus? previousStatus,
    required List<String> errors,
  }) async {
    if (assessment.moodleAssignId == null) return assessment;
    try {
      final raw = await callWs(
        baseUrl: baseUrl,
        token: token,
        function: 'mod_assign_get_submission_status',
        params: {'assignid': assessment.moodleAssignId, 'userid': userId},
      ) as Map<String, dynamic>;
      final lastAttempt = raw['lastattempt'] as Map<String, dynamic>?;
      final submission = lastAttempt?['submission'] as Map<String, dynamic>?;
      final subStatusRaw = submission?['status']?.toString();
      final gradingStatus = lastAttempt?['gradingstatus']?.toString();
      return assessment.copyWith(
        submissionStatus: SubmissionStatus.fromMoodle(
          subStatusRaw,
          gradingStatus: gradingStatus,
          hasSubmissionBlock: submission != null,
        ),
        gradingStatus: gradingStatus,
      );
    } catch (e) {
      errors.add('Submission ${assessment.moodleAssignId}: $e');
      return previousStatus != null
          ? assessment.copyWith(submissionStatus: previousStatus)
          : assessment;
    }
  }

  static const _palette = [
    '#2563EB',
    '#0D9488',
    '#D97706',
    '#E11D48',
    '#7C3AED',
    '#0284C7',
    '#EA580C',
    '#4F46E5',
  ];

  static String? _extractCourseCode(String text) {
    final m = RegExp(r'\b([A-Z]{2,5})\s?-?\s?(\d{3,4}[A-Z]?)\b')
        .firstMatch(text.toUpperCase());
    return m == null ? null : '${m.group(1)}${m.group(2)}';
  }

  static AssessmentType _inferMoodleType(String name) {
    final l = name.toLowerCase();
    if (l.contains('final')) return AssessmentType.finalExam;
    if (l.contains('midterm')) return AssessmentType.midtermExam;
    if (l.contains('quiz')) return AssessmentType.onlineQuiz;
    if (l.contains('lab') || l.contains('experiment')) {
      return AssessmentType.labAssessment;
    }
    return AssessmentType.assignment;
  }

  static String _epochToDateIso(int epoch) {
    final d = DateTime.fromMillisecondsSinceEpoch(epoch * 1000).toLocal();
    return '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }

  static String _epochToLocalHm(int epoch) {
    final d = DateTime.fromMillisecondsSinceEpoch(epoch * 1000).toLocal();
    return '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }

  static String _epochToUtcIso(int epoch) =>
      DateTime.fromMillisecondsSinceEpoch(epoch * 1000, isUtc: true)
          .toIso8601String();

  static String _stripHtml(String input) => input
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'</p>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'<[^>]+>'), ' ')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll(RegExp(r'[ \t]+'), ' ')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n')
      .trim();

  static String _truncate(String s, int max) =>
      s.length <= max ? s : '${s.substring(0, max)}…';
}
