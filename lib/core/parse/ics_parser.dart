import '../models/models.dart';
import '../perf/perf_monitor.dart';
import 'course_matcher.dart';
import 'ics_format_utils.dart';
import 'ics_timezone_rrule.dart';

/// Detailed result of parsing an RFC 5545 `.ics` feed (`UC-06.4`–`06.6`).
class IcsParseResult {
  const IcsParseResult({
    this.assessments = const [],
    this.cancelledUids = const [],
    this.recurringSlots = const [],
    this.warnings = const [],
    this.isValidCalendar = true,
  });

  final List<Assessment> assessments;
  final List<String> cancelledUids;
  final List<ScheduleSlot> recurringSlots;
  final List<String> warnings;
  final bool isValidCalendar;
}

/// RFC 5545 `.ics` parser & exporter with TZID/DST, bounded RRULE, `VALUE=DATE`
/// all-day honesty, and `STATUS:CANCELLED` handling.
class IcsParser {
  const IcsParser();

  static final _academicKeywords = RegExp(
    r'(\b(quiz|exam|midterm|final|test|assignment|lab|project|homework|submission|deadline|due|viva|presentation)\b|كويز|امتحان|اختبار|ميدتيرم|فاينل|تسليم|معمل)',
    caseSensitive: false,
  );

  static final _classKeywords = RegExp(
    r'\b(lecture|lec|tutorial|tut|section|seminar|class)\b',
    caseSensitive: false,
  );

  static final _courseCodeRe = RegExp(r'\b([A-Z]{2,5})\s?-?\s?(\d{3,4}[A-Z]?)\b');

  /// Backwards-compatible wrapper returning assessments only.
  List<Assessment> parse(
    String rawIcs, {
    required ScheduleData schedule,
    AssessmentSource source = AssessmentSource.ics,
    String? fallbackUrl,
    DateTime? windowStart,
    DateTime? windowEnd,
  }) => parseDetailed(
    rawIcs,
    schedule: schedule,
    source: source,
    fallbackUrl: fallbackUrl,
    windowStart: windowStart,
    windowEnd: windowEnd,
  ).assessments;

  IcsParseResult parseDetailed(
    String rawIcs, {
    required ScheduleData schedule,
    AssessmentSource source = AssessmentSource.ics,
    String? fallbackUrl,
    bool importRecurringSlots = false,
    DateTime? windowStart,
    DateTime? windowEnd,
  }) => PerfMonitor.instance.measureSync('parse.ics.detailed', PerfCategory.parse, () {
    final unfolded = IcsFormatUtils.unfold(rawIcs);
    if (!unfolded.contains('BEGIN:VCALENDAR')) {
      return const IcsParseResult(
        isValidCalendar: false,
        warnings: ['This feed did not contain a valid VCALENDAR header.'],
      );
    }

    final results = <Assessment>[];
    final cancelledUids = <String>[];
    final recurringSlots = <ScheduleSlot>[];
    final effectiveEnd = windowEnd ?? DateTime.now().add(const Duration(days: 180));

    final blocks = unfolded.split('BEGIN:VEVENT');
    for (var i = 1; i < blocks.length; i++) {
      final endIdx = blocks[i].indexOf('END:VEVENT');
      final body = endIdx == -1 ? blocks[i] : blocks[i].substring(0, endIdx);
      final parsedProps = IcsFormatUtils.parseProps(body);
      final props = parsedProps.single;

      final summary = IcsFormatUtils.unescape(props['SUMMARY']?.value ?? '').trim();
      if (summary.isEmpty) continue;
      final description = IcsFormatUtils.unescape(props['DESCRIPTION']?.value ?? '').trim();
      final isCancelled = (props['STATUS']?.value ?? '').trim().toUpperCase() == 'CANCELLED';
      final rrule = props['RRULE']?.value.trim();

      final combined = description.isEmpty ? summary : '$summary $description';
      final isAcademic = _academicKeywords.hasMatch(combined);
      if (!isAcademic && !isCancelled && (!importRecurringSlots || rrule == null || rrule.isEmpty)) {
        continue;
      }

      final location = IcsFormatUtils.unescape(props['LOCATION']?.value ?? '').trim();
      final rawUid = props['UID']?.value.trim() ?? '';
      final uid = rawUid.isNotEmpty
          ? rawUid
          : _stableFallbackUid(summary, props['DTSTART']?.value ?? '', location);
      final url = (props['URL']?.value ?? '').trim();

      final resolvedCourse = _resolveCourseAndCode(combined, schedule);
      final matchedCourse = resolvedCourse.course;
      final courseId = resolvedCourse.courseId;

      final start = IcsTimezoneRrule.parseDateTime(
        props['DTSTART']?.value,
        params: props['DTSTART']?.params ?? const {},
      );
      final end = IcsTimezoneRrule.parseDateTime(
        props['DTEND']?.value,
        params: props['DTEND']?.params ?? const {},
      );
      if (start == null) continue;

      final isRecurringClass =
          importRecurringSlots &&
          rrule != null &&
          rrule.isNotEmpty &&
          !isAcademic &&
          (_classKeywords.hasMatch(combined) || matchedCourse != null);

      if (isRecurringClass && !isCancelled && !start.isDateOnly && courseId != null) {
        final days = IcsTimezoneRrule.extractWeeklyDayIndices(
          rrule,
          start.localDt.weekday,
        );
        final endHm = (end != null && !end.isDateOnly)
            ? IcsFormatUtils.hm(end.localDt)
            : IcsFormatUtils.hm(start.localDt.add(const Duration(hours: 1)));
        for (final dayIdx in days) {
          recurringSlots.add(
            ScheduleSlot(
              id: 'ics_slot:${uid}_$dayIdx',
              courseId: courseId,
              dayIndex: dayIdx,
              startTime: IcsFormatUtils.hm(start.localDt),
              endTime: endHm,
              slotType: _inferSlotType(combined),
              room: location.isNotEmpty ? location : null,
            ),
          );
        }
        continue;
      }

      if (!isAcademic && !isCancelled) continue;

      final baseId = '${source.name}:$uid';
      if (isCancelled) cancelledUids.add(baseId);

      final exDates = <String>{};
      for (final ex in parsedProps.exDates) {
        for (final part in ex.value.split(',')) {
          final parsedEx = IcsTimezoneRrule.parseDateTime(
            part.trim(),
            params: ex.params,
          );
          if (parsedEx != null) exDates.add(IcsFormatUtils.isoDate(parsedEx.localDt));
        }
      }

      final duration = (end != null && !start.isDateOnly && !end.isDateOnly)
          ? end.localDt.difference(start.localDt)
          : null;

      final occurrences = (rrule != null && rrule.isNotEmpty && !isCancelled)
          ? IcsTimezoneRrule.expandRrule(
              start: start.localDt,
              rrule: rrule,
              windowStart: windowStart,
              windowEnd: effectiveEnd,
              excludedDateIsos: exDates,
              wallClockUtc: true,
            )
          : <DateTime>[start.localDt];

      final type = _classifyType(summary, description);
      final note = isCancelled
          ? 'Cancelled in calendar feed (.ics).'
          : 'Imported from calendar feed (.ics).';
      final startHm = start.isDateOnly ? null : IcsFormatUtils.hm(start.localDt);
      final endHm = (start.isDateOnly || duration == null || duration.isNegative)
          ? null
          : IcsFormatUtils.hm(
              DateTime.utc(2000, 1, 1, start.localDt.hour, start.localDt.minute, start.localDt.second)
                  .add(duration),
            );
      final singleOcc = occurrences.length == 1;
      final roomOrNull = location.isNotEmpty ? location : null;
      final urlOrNull = url.isNotEmpty ? url : fallbackUrl;
      final snippetOrNull = description.isNotEmpty ? description : null;
      final lifecycle = isCancelled
          ? AssessmentLifecycleState.dismissed
          : AssessmentLifecycleState.scheduled;

      for (final occStart in occurrences) {
        final dateIso = IcsFormatUtils.isoDate(occStart);
        final occId = singleOcc ? baseId : '$baseId#$dateIso';
        results.add(
          Assessment(
            id: occId,
            courseId: courseId,
            courseName: matchedCourse?.displayName,
            title: summary,
            type: type,
            source: source,
            confidence: ConfidenceTier.verified,
            lifecycleState: lifecycle,
            dateIso: dateIso,
            startTime: startHm,
            endTime: endHm,
            room: roomOrNull,
            sourceUrl: urlOrNull,
            sourceSnippet: snippetOrNull,
            provenanceNote: note,
          ),
        );
      }
    }

    return IcsParseResult(
      assessments: results,
      cancelledUids: cancelledUids,
      recurringSlots: recurringSlots,
    );
  });

  /// Exports assessments into a standards-compliant `.ics` string.
  String export(List<Assessment> assessments) =>
      IcsFormatUtils.exportAssessments(assessments);

  ({Course? course, String? courseId}) _resolveCourseAndCode(
    String text,
    ScheduleData schedule,
  ) {
    String? rawCode;
    for (final m in _courseCodeRe.allMatches(text.toUpperCase())) {
      final prefix = m.group(1)!;
      final code = '$prefix${m.group(2)}';
      final found = schedule.findCourse(code);
      if (found != null) return (course: found, courseId: found.id);
      if (rawCode == null && !CourseMatcher.nonCourseCodePrefixes.contains(prefix)) {
        rawCode = code;
      }
    }
    return (course: null, courseId: rawCode);
  }

  static String _stableFallbackUid(String summary, String dtStart, String loc) {
    var h = 2166136261;
    for (final u in '$summary|$dtStart|$loc'.toLowerCase().codeUnits) {
      h ^= u;
      h = (h * 16777619) & 0x7fffffff;
    }
    return 'ics-${h.toRadixString(16)}';
  }

  String _inferSlotType(String text) {
    final l = text.toLowerCase();
    if (l.contains('lab')) return 'Lab';
    if (l.contains('tut') || l.contains('section')) return 'Tutorial';
    return 'Lecture';
  }

  AssessmentType _classifyType(String summary, String desc) {
    final s = summary.toLowerCase();
    if (s.contains('final') || s.contains('فاينل')) return AssessmentType.finalExam;
    if (s.contains('midterm') || s.contains('ميدتيرم')) {
      return AssessmentType.midtermExam;
    }
    if (s.contains('online') && s.contains('quiz')) return AssessmentType.onlineQuiz;
    if (s.contains('quiz') || s.contains('كويز')) return AssessmentType.classQuiz;
    if (s.contains('lab') || s.contains('معمل')) return AssessmentType.labAssessment;
    if (s.contains('assignment') ||
        s.contains('homework') ||
        s.contains('project') ||
        s.contains('تسليم')) {
      return AssessmentType.assignment;
    }
    return desc.toLowerCase().contains('quiz')
        ? AssessmentType.classQuiz
        : AssessmentType.assignment;
  }
}
