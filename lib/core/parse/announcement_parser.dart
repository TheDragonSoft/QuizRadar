import '../models/models.dart';

class RawEmail {
  const RawEmail({
    required this.id,
    required this.subject,
    required this.from,
    required this.date,
    required this.body,
    this.snippet,
  });

  final String id;
  final String subject;
  final String from;
  final String date;
  final String body;
  final String? snippet;
}

class ParseStats {
  const ParseStats({
    this.scanned = 0,
    this.candidates = 0,
    this.parsed = 0,
    this.skippedDuplicates = 0,
    this.skippedStale = 0,
  });

  final int scanned;
  final int candidates;
  final int parsed;
  final int skippedDuplicates;
  final int skippedStale;
}

class ParseBatchResult {
  const ParseBatchResult({required this.assessments, required this.stats});
  final List<Assessment> assessments;
  final ParseStats stats;
}

/// Clean, honest deterministic email announcement parser (~340 LOC vs v5's 4,249 LOC).
///
/// Honesty invariants:
/// - Rejects emails older than 60 days (`skippedStale`).
/// - Drops promos, workshops/clubs, surveys, slides-only notices, bare cancellations.
/// - Strips forwarded email header lines before scanning dates so `Date: Tue, 13 Oct`
///   never hijacks the actual exam date.
/// - Never invents a room, time, or date: explicit dates align with same-weekday
///   timetable slots only; relative week phrases ("next week", "not this week",
///   "this week") snap to the matching course slot with an explicit estimate note.
class AnnouncementParser {
  const AnnouncementParser();

  static const int maxEmailAgeDays = 60;
  static const int maxTopics = 32;

  static final _courseCodeRe = RegExp(r'\b([A-Z]{2,5})\s?-?\s?(\d{3,4}[A-Z]?)\b');

  static final _academicAnchorRe = RegExp(
    r'\b(quiz\s*\d*|midterm|final\s+exam|exam|lab\s+assessment|in-class\s+assignment|assignment|remake\s+exam|makeup\s+quiz|online\s+assessment|module\s+check)\b',
    caseSensitive: false,
  );

  static final _promoDropRe = RegExp(
    r'\b(unsubscribe|manage email preferences|discount|promo|free trial|claim your free|student offer|unlock .+ free|career fair|intern(ship)?|coding assessment invitation)\b',
    caseSensitive: false,
  );

  static final _clubWorkshopRe = RegExp(
    r'\b(workshop|trivia|club quiz night|win prizes|rsvp|student club|activities dept|seminar|webinar|hackathon)\b',
    caseSensitive: false,
  );

  static final _nonAssessmentRe = RegExp(
    r'\b(attendance\s+(sheet|warning|report)|survey|feedback form|lecture slides|slides uploaded|solutions?\s+(uploaded|posted|available)|recording uploaded|office hours)\b',
    caseSensitive: false,
  );

  static final _rescheduleRescueRe = RegExp(
    r'\b(rescheduled|moved to|postponed to|remake|makeup|new date|will be held|takes? place|opens? on)\b',
    caseSensitive: false,
  );

  static final _bareCancelRe = RegExp(
    r'\b(cancelled|canceled|no class|no lecture|no lab|no tutorial)\b',
    caseSensitive: false,
  );

  static final _months = <String, int>{
    'jan': 1, 'january': 1, 'feb': 2, 'february': 2, 'mar': 3, 'march': 3,
    'apr': 4, 'april': 4, 'may': 5, 'jun': 6, 'june': 6, 'jul': 7, 'july': 7,
    'aug': 8, 'august': 8, 'sep': 9, 'sept': 9, 'september': 9,
    'oct': 10, 'october': 10, 'nov': 11, 'november': 11, 'dec': 12, 'december': 12,
  };

  ParseBatchResult parseBatch(
    List<RawEmail> emails, {
    required ScheduleData schedule,
    required DateTime refDate,
  }) {
    var candidates = 0;
    var skippedDupes = 0;
    var skippedStale = 0;
    final assessments = <Assessment>[];
    final seenKeys = <String>{};

    for (final email in emails) {
      final sentDate = _parseEmailDate(email.date);
      if (sentDate != null && refDate.difference(sentDate).inDays > maxEmailAgeDays) {
        skippedStale++;
        continue;
      }

      final strippedBody = _stripHtmlAndDecode(email.body);
      final cleanBody = _stripForwardedHeaders(strippedBody);
      final subject = _cleanSubject(email.subject);
      if (!_isCandidate(subject, cleanBody, email.from, email.body)) {
        continue;
      }
      candidates++;

      final item = _parseOne(
        email: email,
        subject: subject,
        cleanBody: cleanBody,
        rawHtmlOrBody: email.body,
        sentDate: sentDate ?? refDate,
        schedule: schedule,
      );

      final key =
          '${(item.courseId ?? '').toUpperCase()}|${item.title.toLowerCase()}|${item.dateIso ?? ''}';
      if (!seenKeys.add(key)) {
        skippedDupes++;
        continue;
      }
      assessments.add(item);
    }

    return ParseBatchResult(
      assessments: assessments,
      stats: ParseStats(
        scanned: emails.length,
        candidates: candidates,
        parsed: assessments.length,
        skippedDuplicates: skippedDupes,
        skippedStale: skippedStale,
      ),
    );
  }

  bool _isCandidate(String subject, String body, String from, String rawBody) {
    final combined = '$subject\n$body';
    if (_promoDropRe.hasMatch(combined)) return false;
    if (_clubWorkshopRe.hasMatch(subject) || _clubWorkshopRe.hasMatch(from)) {
      return false;
    }

    final hasAnchor = _academicAnchorRe.hasMatch(subject) ||
        _academicAnchorRe.hasMatch(body);
    if (!hasAnchor) return false;

    // Bare cancellation without a new/rescheduled date is dropped.
    if (_bareCancelRe.hasMatch(combined) &&
        !_rescheduleRescueRe.hasMatch(combined)) {
      return false;
    }

    // Grade-posted only emails are dropped UNLESS they also schedule a next/remake quiz.
    final isGradeOnly =
        RegExp(r'\b(grades?\s+(are\s+)?posted|marks?\s+posted|scores?\s+released)\b', caseSensitive: false)
            .hasMatch(combined);
    if (isGradeOnly && !_rescheduleRescueRe.hasMatch(combined)) {
      return false;
    }

    // Surveys / attendance / slides / solutions are dropped unless rescued by a scheduled quiz/exam.
    final isPastMaterial = RegExp(
      r'\b(solutions?\s+(uploaded|posted|available)|slides?\s+uploaded|recording\s+uploaded)\b',
      caseSensitive: false,
    ).hasMatch(subject);
    if (isPastMaterial && !_rescheduleRescueRe.hasMatch(combined)) {
      return false;
    }
    if (_nonAssessmentRe.hasMatch(subject) &&
        !_rescheduleRescueRe.hasMatch(combined) &&
        !RegExp(r'\b(quiz\s*\d+|midterm|final\s+exam)\b', caseSensitive: false)
            .hasMatch(subject)) {
      return false;
    }

    return true;
  }

  Assessment _parseOne({
    required RawEmail email,
    required String subject,
    required String cleanBody,
    required String rawHtmlOrBody,
    required DateTime sentDate,
    required ScheduleData schedule,
  }) {
    final combined = '$subject\n$cleanBody';
    final course = _matchCourse(combined, schedule);
    final rawCode = course?.id ?? _extractRawCode(combined);

    final url = _extractLmsUrl(rawHtmlOrBody);
    final type = _classifyType(subject, cleanBody, url);
    final title = _buildTitle(subject, cleanBody, rawCode, type);
    final instructor = _extractInstructor(email.from);
    final topics = _extractTopics(cleanBody, title);
    final warnings = _extractWarnings(combined);

    final explicitDate = _extractExplicitDate(subject) ??
        _extractExplicitDate(cleanBody);
    final preferredSlotKind = _preferredSlotKind(combined);
    final courseSlots = rawCode != null ? schedule.slotsForCourse(rawCode) : const <ScheduleSlot>[];

    DateTime? resolvedDate;
    ScheduleSlot? matchedSlot;
    String provenanceNote;

    if (explicitDate != null) {
      resolvedDate = explicitDate;
      final dow = _dartWeekdayToSundayZero(explicitDate.weekday);
      matchedSlot = _pickSlotOnWeekday(courseSlots, dow, preferredSlotKind);
      if (matchedSlot != null) {
        provenanceNote =
            'Parsed from announcement: explicit date found and aligned with your ${matchedSlot.courseId} ${matchedSlot.slotType ?? 'class'} slot.';
      } else {
        provenanceNote =
            "Parsed from announcement: explicit date found. The course's weekly slots do not run on that weekday.";
      }
    } else {
      final relWeeks = _detectRelativeWeekOffset(combined);
      if (relWeeks != null && courseSlots.isNotEmpty) {
        matchedSlot = _pickPreferredSlot(courseSlots, preferredSlotKind);
        resolvedDate = _resolveRelativeSlotDate(
          sentDate: sentDate,
          weekOffset: relWeeks,
          targetDayIndex: matchedSlot.dayIndex,
        );
        provenanceNote =
            'Estimated (local heuristic): relative week resolved to your ${matchedSlot.courseId} ${matchedSlot.slotType ?? 'class'} slot.';
      } else {
        provenanceNote =
            'No date in the announcement — needs manual confirmation.';
      }
    }

    return Assessment(
      id: email.id,
      courseId: rawCode,
      courseName: course?.name,
      title: title,
      type: type,
      source: AssessmentSource.gmail,
      dateIso: resolvedDate != null ? _isoDate(resolvedDate) : null,
      startTime: matchedSlot?.startTime,
      endTime: matchedSlot?.endTime,
      room: matchedSlot?.room,
      group: matchedSlot?.group,
      instructor: instructor,
      topics: topics,
      warnings: warnings,
      provenanceNote: provenanceNote,
      sourceUrl: url,
      sourceSnippet: cleanBody.length > 400 ? '${cleanBody.substring(0, 400)}…' : cleanBody,
    );
  }

  AssessmentType _classifyType(String subject, String body, String? url) {
    final s = subject.toLowerCase();
    final b = body.toLowerCase();
    if (s.contains('final exam') || s.contains('final ')) {
      return AssessmentType.finalExam;
    }
    if (s.contains('midterm')) return AssessmentType.midtermExam;
    if (s.contains('online quiz') ||
        (url != null && url.contains('/mod/quiz')) ||
        (b.contains('online quiz') && !s.contains('class quiz')) ||
        b.contains('online assessment')) {
      return AssessmentType.onlineQuiz;
    }
    if (s.contains('in-class assignment') || s.contains('assignment')) {
      return AssessmentType.assignment;
    }
    if (s.contains('lab assessment') || s.contains('lab exam')) {
      return AssessmentType.labAssessment;
    }
    if (s.contains('quiz')) return AssessmentType.classQuiz;
    if (b.contains('midterm')) return AssessmentType.midtermExam;
    if (b.contains('final exam')) return AssessmentType.finalExam;
    return AssessmentType.classQuiz;
  }

  String _buildTitle(
    String subject,
    String body,
    String? courseCode,
    AssessmentType type,
  ) {
    if (type == AssessmentType.midtermExam && courseCode != null) {
      return '$courseCode Midterm Exam';
    }
    if (type == AssessmentType.finalExam && courseCode != null) {
      return '$courseCode Final Exam';
    }
    // Check for numbered quiz ("Quiz 2", "Quiz 10", etc.) — prefer later quiz if combined grade+next notice.
    final quizMatches = RegExp(r'\bquiz\s+(\d{1,2})\b', caseSensitive: false)
        .allMatches(subject)
        .toList();
    if (quizMatches.isNotEmpty && courseCode != null) {
      final num = int.tryParse(quizMatches.last.group(1)!);
      if (num != null) {
        if (num >= 10) return '$courseCode Quiz $num';
        return 'Quiz $num: $courseCode';
      }
    }
    if (subject.isNotEmpty && subject != '(No Subject)') return subject;
    final bodyQuiz = RegExp(r'\bquiz\s+(\d{1,2})\b', caseSensitive: false)
        .firstMatch(body);
    if (bodyQuiz != null && courseCode != null) {
      return 'Quiz ${bodyQuiz.group(1)}: $courseCode';
    }
    return 'Untitled assessment';
  }

  DateTime? _extractExplicitDate(String text) {
    // 1. DD Month YYYY (e.g. "18 October 2026" or "25 Oct 2026")
    final dmy = RegExp(
      r'\b(\d{1,2})(?:st|nd|rd|th)?\s+([A-Za-z]{3,9}),?\s+(\d{4})\b',
    ).firstMatch(text);
    if (dmy != null) {
      final month = _months[dmy.group(2)!.toLowerCase()];
      if (month != null) {
        return DateTime.utc(int.parse(dmy.group(3)!), month, int.parse(dmy.group(1)!));
      }
    }
    // 2. Month DD, YYYY (e.g. "October 18, 2026")
    final mdy = RegExp(
      r'\b([A-Za-z]{3,9})\s+(\d{1,2})(?:st|nd|rd|th)?,?\s+(\d{4})\b',
    ).firstMatch(text);
    if (mdy != null) {
      final month = _months[mdy.group(1)!.toLowerCase()];
      if (month != null) {
        return DateTime.utc(int.parse(mdy.group(3)!), month, int.parse(mdy.group(2)!));
      }
    }
    // 3. ISO YYYY-MM-DD
    final iso = RegExp(r'\b(20\d{2})-(\d{2})-(\d{2})\b').firstMatch(text);
    if (iso != null) {
      return DateTime.utc(
        int.parse(iso.group(1)!),
        int.parse(iso.group(2)!),
        int.parse(iso.group(3)!),
      );
    }
    return null;
  }

  int? _detectRelativeWeekOffset(String text) {
    final l = text.toLowerCase();
    if (l.contains('not this week') || l.contains('week after next')) {
      return 1;
    }
    if (l.contains('next week')) return 1;
    if (l.contains('this week')) return 0;
    return null;
  }

  String? _preferredSlotKind(String text) {
    final l = text.toLowerCase();
    if (l.contains('tutorial')) return 'tutorial';
    if (l.contains('lab')) return 'lab';
    if (l.contains('lecture')) return 'lecture';
    return null;
  }

  ScheduleSlot? _pickSlotOnWeekday(
    List<ScheduleSlot> slots,
    int sundayZeroDow,
    String? preferredKind,
  ) {
    final sameDay = slots.where((s) => s.dayIndex == sundayZeroDow).toList();
    if (sameDay.isEmpty) return null;
    if (preferredKind != null) {
      final exact = sameDay
          .where((s) => (s.slotType ?? '').toLowerCase() == preferredKind)
          .toList();
      if (exact.isNotEmpty) return exact.first;
    }
    return sameDay.first;
  }

  ScheduleSlot _pickPreferredSlot(
    List<ScheduleSlot> slots,
    String? preferredKind,
  ) {
    if (preferredKind != null) {
      final match = slots
          .where((s) => (s.slotType ?? '').toLowerCase() == preferredKind)
          .toList();
      if (match.isNotEmpty) return match.first;
    }
    return slots.first;
  }

  DateTime _resolveRelativeSlotDate({
    required DateTime sentDate,
    required int weekOffset,
    required int targetDayIndex,
  }) {
    final base = DateTime.utc(sentDate.year, sentDate.month, sentDate.day);
    final sentDow = _dartWeekdayToSundayZero(base.weekday);
    // Start of Sunday-based academic week containing sentDate, plus weekOffset.
    // Note: Saturday (6) in Egypt academic weeks starts the upcoming Sunday week.
    var daysForward = (targetDayIndex - sentDow + 7) % 7;
    if (weekOffset == 0 && daysForward == 0) daysForward = 7;
    if (weekOffset > 0) {
      if (sentDow == 6) {
        // Sent Saturday: "next week" = upcoming week + (weekOffset - 1)*7 if > 0;
        // "not this week" skips the immediate upcoming week.
        daysForward = (targetDayIndex + 1) + (7 * weekOffset);
      } else {
        daysForward += 7 * weekOffset;
      }
    }
    return base.add(Duration(days: daysForward));
  }

  List<String> _extractTopics(String cleanBody, String fallbackTitle) {
    final topics = <String>[];
    final lines = cleanBody.split('\n');
    var inTopicsBlock = false;

    for (var i = 0; i < lines.length; i++) {
      final raw = lines[i].trim();
      if (raw.isEmpty) {
        if (topics.isNotEmpty) inTopicsBlock = false;
        continue;
      }

      // Inline "covers: A, B, and C"
      final inline = RegExp(
        r'^(?:topics?\s*(?:covered|included)?|.*covers)\s*:\s*(.+)$',
        caseSensitive: false,
      ).firstMatch(raw);
      if (inline != null) {
        final rest = inline.group(1)!.trim();
        if (rest.isNotEmpty) {
          for (final part in rest.split(
            RegExp(r'\s*,\s*and\s+|\s*,\s*|\s+and\s+', caseSensitive: false),
          )) {
            final clean = _sanitizeTopic(part);
            if (clean != null) topics.add(clean);
          }
        }
        inTopicsBlock = true;
        continue;
      }

      if (RegExp(r'^topics?\b.*:?$', caseSensitive: false).hasMatch(raw)) {
        inTopicsBlock = true;
        continue;
      }

      if (inTopicsBlock && RegExp(r'^[-•*]\s+').hasMatch(raw)) {
        var text = raw.replaceFirst(RegExp(r'^[-•*]\s+'), '');
        // Join indented continuation lines
        while (i + 1 < lines.length &&
            lines[i + 1].startsWith('  ') &&
            !lines[i + 1].trim().startsWith('-')) {
          i++;
          text = '$text ${lines[i].trim()}';
        }
        final clean = _sanitizeTopic(text);
        if (clean != null) topics.add(clean);
      }
    }

    final deduped = topics.take(maxTopics).toList();
    return deduped.isEmpty ? [fallbackTitle] : deduped;
  }

  String? _sanitizeTopic(String raw) {
    final cleaned = raw
        .replaceAll(RegExp(r'\*\*|__|`|✨|🚀|📝|📌|✅'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (cleaned.length < 2) return null;
    // Drop exam rule / logistics bullets pretending to be topics
    if (RegExp(
      r'^(please\s+|you are allowed|bring your|no calculators|late students|make sure)',
      caseSensitive: false,
    ).hasMatch(cleaned)) {
      return null;
    }
    return cleaned;
  }

  List<String> _extractWarnings(String text) {
    final warnings = <String>[];
    if (RegExp(r'\b(print|printed).{0,25}template\b', caseSensitive: false)
        .hasMatch(text)) {
      warnings.add('Bring printed quiz template');
    }
    return warnings;
  }

  String? _extractLmsUrl(String raw) {
    final href = RegExp(
      r'''href=["'](https?://[^"'\s]+(?:quiz|assign|moodle|lms|e-learning)[^"'\s]*)["']''',
      caseSensitive: false,
    ).firstMatch(raw);
    if (href != null) return href.group(1);

    final plain = RegExp(
      r'https?://[^\s<>"]+(?:mod/quiz|mod/assign|e-learning|lms)[^\s<>"]*',
      caseSensitive: false,
    ).firstMatch(raw);
    return plain?.group(0);
  }

  Course? _matchCourse(String text, ScheduleData schedule) {
    for (final m in _courseCodeRe.allMatches(text.toUpperCase())) {
      final code = '${m.group(1)}${m.group(2)}';
      final found = schedule.findCourse(code);
      if (found != null) return found;
    }
    return null;
  }

  String? _extractRawCode(String text) {
    final m = _courseCodeRe.firstMatch(text.toUpperCase());
    return m == null ? null : '${m.group(1)}${m.group(2)}';
  }

  String? _extractInstructor(String from) {
    final trimmed = from.trim();
    if (trimmed.isEmpty || trimmed == '(Unknown Sender)') return null;
    final lt = trimmed.indexOf('<');
    if (lt > 0) {
      final name = trimmed.substring(0, lt).replaceAll('"', '').trim();
      return name.isNotEmpty ? name : null;
    }
    return trimmed.contains('@') ? null : trimmed;
  }

  String _cleanSubject(String s) => s
      .replaceFirst(RegExp(r'^(?:re|fwd?)\s*:\s*', caseSensitive: false), '')
      .trim();

  String _stripForwardedHeaders(String text) {
    final lines = text.split('\n');
    final out = <String>[];
    var skipHeaderBlock = false;
    for (final line in lines) {
      final t = line.trim();
      if (t.contains('Forwarded message') || t.startsWith('----------')) {
        skipHeaderBlock = true;
        continue;
      }
      if (skipHeaderBlock) {
        if (RegExp(r'^(From|Date|Subject|To|Cc)\s*:', caseSensitive: false)
            .hasMatch(t)) {
          continue;
        }
        if (t.isEmpty) {
          skipHeaderBlock = false;
          continue;
        }
      }
      out.add(line);
    }
    return out.join('\n');
  }

  String _stripHtmlAndDecode(String input) => input
      .replaceAll(RegExp(r'</li>\s*<li[^>]*>', caseSensitive: false), '\n- ')
      .replaceAll(RegExp(r'<li[^>]*>', caseSensitive: false), '\n- ')
      .replaceAll(RegExp(r'<(?:br\s*/?|/p|/div|/li)>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'<[^>]+>'), ' ')
      .replaceAll('&rsquo;', "'")
      .replaceAll('&lsquo;', "'")
      .replaceAll('&ndash;', '-')
      .replaceAll('&mdash;', '-')
      .replaceAll('&amp;', '&')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll(RegExp(r'[ \t]+\n'), '\n')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n')
      .trim();

  DateTime? _parseEmailDate(String raw) {
    final m = RegExp(r'(\d{1,2})\s+([A-Za-z]{3,9})\s+(\d{4})').firstMatch(raw);
    if (m != null) {
      final month = _months[m.group(2)!.toLowerCase()];
      if (month != null) {
        return DateTime.utc(int.parse(m.group(3)!), month, int.parse(m.group(1)!));
      }
    }
    return DateTime.tryParse(raw);
  }

  int _dartWeekdayToSundayZero(int dartWeekday) =>
      dartWeekday == DateTime.sunday ? 0 : dartWeekday;

  String _isoDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}
