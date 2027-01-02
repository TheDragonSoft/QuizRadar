import '../core/models/models.dart';
import '../core/util/external_url_guard.dart';
import 'quiet_hours_config.dart';

export 'quiet_hours_config.dart';

/// Pure-Dart notification planner & copy formatter (zero Flutter/OS plugin imports).
/// Strictly honors Honesty Doctrine (`INV-01`) and Subject Names First (`INV-05`).
class NotificationPlanner {
  static const int maxScheduledReminders = 24;
  static final RegExp _hmRegex = RegExp(r'^(\d{1,2}):(\d{2})$');

  static (int, int)? parseHm(String? raw) {
    if (raw == null) return null;
    final m = _hmRegex.firstMatch(raw.trim());
    if (m == null) return null;
    final h = int.parse(m.group(1)!);
    final min = int.parse(m.group(2)!);
    if (h < 0 || h > 23 || min < 0 || min > 59) return null;
    return (h, min);
  }

  /// Evaluates both overnight wrap (`23:00 -> 07:00`) and same-day (`14:00 -> 16:00`).
  static bool isInQuietHours(DateTime localTime, QuietHoursConfig cfg) {
    if (!cfg.enabled) return false;
    final s = parseHm(cfg.startHm);
    final e = parseHm(cfg.endHm);
    if (s == null || e == null) return false;
    final startMin = s.$1 * 60 + s.$2;
    final endMin = e.$1 * 60 + e.$2;
    if (startMin == endMin) return false;
    final curMin = localTime.hour * 60 + localTime.minute;
    if (startMin < endMin) {
      return curMin >= startMin && curMin < endMin;
    }
    return curMin >= startMin || curMin < endMin;
  }

  /// Computes the next local DateTime when Quiet Hours end (for Morning Digest).
  static DateTime nextQuietEnd(DateTime localNow, QuietHoursConfig cfg) {
    final e = parseHm(cfg.endHm) ?? (7, 0);
    var candidate = DateTime(localNow.year, localNow.month, localNow.day, e.$1, e.$2);
    if (!candidate.isAfter(localNow)) {
      candidate = candidate.add(const Duration(days: 1));
    }
    return candidate;
  }

  static int stableReminderId(String assessmentId, String tag) {
    var hash = 2166136261;
    for (final unit in '$assessmentId:$tag'.codeUnits) {
      hash ^= unit;
      hash = (hash * 16777619) & 0x7fffffff;
    }
    return 10000 + (hash % 10000);
  }

  /// Deterministic schedule fingerprint over `(enabled, id, scheduledAtUtc, title, body)`
  /// so OS cancel/re-schedule churn is skipped whenever reminders are unchanged.
  static String scheduleFingerprint({
    required bool enabled,
    required List<ScheduledReminder> items,
  }) {
    if (!enabled) return 'disabled';
    final buf = StringBuffer('enabled:${items.length}');
    for (final item in items) {
      buf
        ..write('|')
        ..write(item.id)
        ..write('@')
        ..write(item.scheduledAtUtc.microsecondsSinceEpoch)
        ..write(':')
        ..write(item.title)
        ..write('\u001f')
        ..write(item.body);
    }
    return buf.toString();
  }

  /// Deterministic reminder planner supporting 48h (Midterms/Finals), 24h, and
  /// 2h (timed assessments only — never fabricates times on undated items).
  static List<ScheduledReminder> buildExamReminders(
    List<Assessment> assessments, {
    required DateTime nowLocal,
    QuietHoursConfig config = const QuietHoursConfig(),
    List<Course> courses = const [],
  }) {
    final minScheduleInstant = nowLocal.add(const Duration(minutes: 5));
    final courseMap = {for (final c in courses) c.id.toUpperCase(): c.displayName};
    final reminders = <ScheduledReminder>[];

    final upcoming = <(Assessment, DateTime)>[];
    for (final a in assessments) {
      final rawDate = a.dateIso;
      if (rawDate == null || rawDate.isEmpty) continue;
      final parsed = DateTime.tryParse(rawDate);
      if (parsed == null) continue;
      final localDate = rawDate.contains('T') ? parsed.toLocal() : parsed;
      if (a.submissionStatus == SubmissionStatus.submitted ||
          a.submissionStatus == SubmissionStatus.graded ||
          a.effectiveLifecycleState == AssessmentLifecycleState.submitted ||
          a.effectiveLifecycleState == AssessmentLifecycleState.graded ||
          a.effectiveLifecycleState == AssessmentLifecycleState.archived ||
          a.effectiveLifecycleState == AssessmentLifecycleState.dismissed) {
        continue;
      }
      upcoming.add((a, localDate));
    }
    upcoming.sort((a, b) => a.$2.compareTo(b.$2));

    for (final (item, date) in upcoming) {
      final parsedHm = parseHm(item.startTime);
      final targetLocal = DateTime(
        date.year,
        date.month,
        date.day,
        parsedHm?.$1 ?? config.daytimeReminderHour,
        parsedHm?.$2 ?? 0,
      );

      final subject = _resolveSubject(item, courseMap);
      final roomLabel = item.room != null && item.room!.trim().isNotEmpty
          ? ' · ${formatRoomLabel(item.room)}'
          : '';
      final timeSuffix = parsedHm != null ? ' at ${item.startTime!.trim()}' : '';
      final isMajorExam = item.type == AssessmentType.midtermExam ||
          item.type == AssessmentType.finalExam;

      DateTime adjustQuiet(DateTime fireLocal, {required bool isUrgent2h}) {
        if (!isInQuietHours(fireLocal, config)) return fireLocal;
        if (isUrgent2h && config.allowUrgent2hBypass) return fireLocal;
        return nextQuietEnd(fireLocal, config);
      }

      if (config.enable48hExams && isMajorExam) {
        final raw48 = targetLocal.subtract(const Duration(hours: 48));
        final fire48 = adjustQuiet(raw48, isUrgent2h: false);
        if (fire48.isAfter(minScheduleInstant) && fire48.isBefore(targetLocal)) {
          reminders.add(ScheduledReminder(
            id: stableReminderId(item.id, '48h'),
            assessmentId: item.id,
            title: '$subject · ${item.title}',
            body: 'In 2 days$timeSuffix$roomLabel',
            scheduledAtUtc: fire48.toUtc(),
          ));
        }
      }

      if (config.enable24h) {
        final raw24 = targetLocal.subtract(const Duration(hours: 24));
        final fire24 = adjustQuiet(raw24, isUrgent2h: false);
        if (fire24.isAfter(minScheduleInstant) && fire24.isBefore(targetLocal)) {
          reminders.add(ScheduledReminder(
            id: stableReminderId(item.id, '24h'),
            assessmentId: item.id,
            title: '$subject · ${item.title}',
            body: 'Tomorrow$timeSuffix$roomLabel',
            scheduledAtUtc: fire24.toUtc(),
          ));
        }
      }

      // 2-hour heads-up ONLY when a real startTime is known (`INV-01`)
      if (config.enable2h && parsedHm != null) {
        final raw2 = targetLocal.subtract(const Duration(hours: 2));
        final fire2 = adjustQuiet(raw2, isUrgent2h: true);
        if (fire2.isAfter(minScheduleInstant) && fire2.isBefore(targetLocal)) {
          reminders.add(ScheduledReminder(
            id: stableReminderId(item.id, '2h'),
            assessmentId: item.id,
            title: 'In 2 hours · $subject',
            body: '${item.title} (${item.startTime!.trim()}$roomLabel)',
            scheduledAtUtc: fire2.toUtc(),
            isUrgent2h: true,
          ));
        }
      }
    }

    reminders.sort((a, b) => a.scheduledAtUtc.compareTo(b.scheduledAtUtc));
    return reminders.take(maxScheduledReminders).toList();
  }

  /// Grouped change alert formatter with Subject Names First & proper grammar.
  static (String title, String body) formatChangeAlert(
    List<ChangeEvent> changes, {
    List<Course> courses = const [],
  }) {
    final courseMap = {for (final c in courses) c.id.toUpperCase(): c.displayName};
    if (changes.length == 1) {
      final c = changes.first;
      final subject = c.courseId != null
          ? (courseMap[c.courseId!.toUpperCase()] ??
              (c.courseId!.startsWith('course_') ? null : c.courseId))
          : null;
      final prefix = subject != null && subject.isNotEmpty ? '$subject · ' : '';
      return ('$prefix${c.title}', c.summary);
    }
    final distinctCourses = {
      for (final c in changes)
        if (c.courseId != null && c.courseId!.isNotEmpty) c.courseId!.toUpperCase(),
    };
    final summary = _summarizeKinds(changes);
    final coursePart = distinctCourses.isEmpty
        ? ''
        : ' across ${distinctCourses.length} ${distinctCourses.length == 1 ? 'course' : 'courses'}';
    final title = '${changes.length} new QuizRadar updates';
    final body = summary.isNotEmpty
        ? '${changes.length} updates$coursePart — $summary'
        : changes.take(2).map((c) => c.title).join(' · ');
    return (title, body);
  }

  /// Morning Digest copy (`UC-09.4`).
  static (String title, String body) formatMorningDigest(List<ChangeEvent> held) {
    final n = held.length;
    final word = n == 1 ? 'update' : 'updates';
    final detail = _summarizeKinds(held);
    return (
      '$n overnight $word',
      detail.isNotEmpty ? detail : held.first.title,
    );
  }

  static String _summarizeKinds(List<ChangeEvent> list) {
    var grades = 0;
    var deadlines = 0;
    var announcements = 0;
    var conflicts = 0;
    var authAlerts = 0;
    for (final e in list) {
      switch (e.kind) {
        case ChangeKind.gradeAdded || ChangeKind.gradeChanged || ChangeKind.attendanceChanged:
          grades++;
        case ChangeKind.assignmentAdded || ChangeKind.deadlineExtended || ChangeKind.submissionChanged:
          deadlines++;
        case ChangeKind.forumPost || ChangeKind.professorEmail:
          announcements++;
        case ChangeKind.sourceConflict:
          conflicts++;
        case ChangeKind.authExpired:
          authAlerts++;
      }
    }
    final parts = <String>[
      if (grades > 0) '$grades ${grades == 1 ? 'grade posted' : 'grades posted'}',
      if (deadlines > 0) '$deadlines ${deadlines == 1 ? 'deadline update' : 'deadline updates'}',
      if (announcements > 0) '$announcements ${announcements == 1 ? 'announcement' : 'announcements'}',
      if (conflicts > 0) '$conflicts ${conflicts == 1 ? 'conflict' : 'conflicts'}',
      if (authAlerts > 0) '$authAlerts ${authAlerts == 1 ? 'session needs reconnect' : 'sessions need reconnect'}',
    ];
    return parts.join(', ');
  }

  static String _resolveSubject(Assessment item, Map<String, String> courseMap) {
    final fromMap = item.courseId != null ? courseMap[item.courseId!.toUpperCase()] : null;
    if (fromMap != null && fromMap.isNotEmpty) return fromMap;
    if (item.courseName != null && item.courseName!.trim().isNotEmpty) {
      return item.courseName!.trim();
    }
    if (item.courseId != null &&
        item.courseId!.isNotEmpty &&
        !item.courseId!.startsWith('course_')) {
      return item.courseId!;
    }
    return item.type.label;
  }
}
