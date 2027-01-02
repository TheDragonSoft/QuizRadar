import 'dart:isolate';

import '../models/models.dart';
import 'announcement_text_utils.dart';
import 'assessment_classifier.dart';
import 'course_matcher.dart';
import 'date_time_extractor.dart';
import 'parse_models.dart';
import 'section_filter.dart';

export 'assessment_classifier.dart';
export 'course_matcher.dart';
export 'date_time_extractor.dart';
export 'parse_models.dart';
export 'section_filter.dart';

/// Deterministic announcement/email parser orchestrator (`<= 300 LOC`).
/// Delegates to `CourseMatcher`, `SectionFilter`, `AssessmentClassifier`,
/// `DateTimeExtractor`, and `AnnouncementTextUtils` (`UC-08.1`, `UC-08.2`).
class AnnouncementParser {
  const AnnouncementParser();

  static const int maxEmailAgeDays = 60;
  static const int maxTopics = AnnouncementTextUtils.maxTopics;

  /// Threshold above which [parseBatchAsync] offloads work to a background isolate.
  static const int isolateBatchThreshold = 25;

  static const _matcher = CourseMatcher();
  static const _sectionFilter = SectionFilter();
  static const _classifier = AssessmentClassifier();
  static const _dateExtractor = DateTimeExtractor();

  /// Offloads batches of [isolateBatchThreshold]+ emails to `Isolate.run`.
  Future<ParseBatchResult> parseBatchAsync(
    List<RawEmail> emails, {
    required ScheduleData schedule,
    required DateTime refDate,
    String? weekAAnchorIso,
    bool preferDayFirst = true,
  }) {
    if (emails.length < isolateBatchThreshold) {
      return Future.value(parseBatch(
        emails, schedule: schedule, refDate: refDate,
        weekAAnchorIso: weekAAnchorIso, preferDayFirst: preferDayFirst,
      ));
    }
    return Isolate.run(() => const AnnouncementParser().parseBatch(
      emails, schedule: schedule, refDate: refDate,
      weekAAnchorIso: weekAAnchorIso, preferDayFirst: preferDayFirst,
    ));
  }

  ParseBatchResult parseBatch(
    List<RawEmail> emails, {
    required ScheduleData schedule,
    required DateTime refDate,
    String? weekAAnchorIso,
    bool preferDayFirst = true,
  }) {
    var candidates = 0;
    var skippedDupes = 0;
    var skippedStale = 0;
    var skippedOtherSection = 0;
    final assessments = <Assessment>[];
    final proposals = <ScheduleChangeProposal>[];
    final diagnostics = <SectionSuppressionDiagnostic>[];
    final seenKeys = <String>{};
    final courseIndex = CourseMatcher.indexFor(schedule);

    for (final email in emails) {
      final sentDate = AnnouncementTextUtils.parseEmailDate(email.date);
      if (sentDate != null && refDate.difference(sentDate).inDays > maxEmailAgeDays) {
        skippedStale++;
        continue;
      }

      final strippedBody = AnnouncementTextUtils.stripHtmlAndDecode(email.body);
      final cleanBody = AnnouncementTextUtils.stripForwardedHeaders(strippedBody);
      final subject = AnnouncementTextUtils.cleanSubject(email.subject);
      final normSubj = normalizeBilingualText(subject);
      final normBody = normalizeBilingualText(cleanBody);
      final intent = _classifier.classifyIntent(
        subject: subject, body: cleanBody, from: email.from,
        normSubject: normSubj, normBody: normBody,
      );
      if (intent == AnnouncementIntent.ignore) continue;

      final combined = '$subject\n$cleanBody';
      final normCombined =
          identical(normSubj, subject) && identical(normBody, cleanBody)
              ? combined
              : '$normSubj\n$normBody';
      final match = _matcher.match(
        text: combined, from: email.from, schedule: schedule,
        courseIdHint: email.courseIdHint, index: courseIndex,
      );

      final secRes = _sectionFilter.evaluate(
        text: normCombined, course: match.course, alreadyNormalized: true,
      );
      if (secRes.suppressed) {
        skippedOtherSection++;
        diagnostics.add(
          SectionSuppressionDiagnostic(
            emailId: email.id,
            courseName: match.course!.displayName,
            studentSection: match.course!.studentSection!,
            mentionedSections: secRes.mentionedSections,
            note: secRes.diagnosticNote!,
          ),
        );
        continue;
      }

      final effectiveSent = sentDate ?? refDate;
      final courseSlots = match.rawCode != null
          ? courseIndex.slotsForCourse(match.rawCode!)
          : const <ScheduleSlot>[];

      if (intent == AnnouncementIntent.scheduleCancellation ||
          intent == AnnouncementIntent.scheduleRoomChange) {
        final proposal = _buildScheduleProposal(
          email: email,
          intent: intent,
          subject: subject,
          cleanBody: cleanBody,
          normSubj: normSubj,
          normBody: normBody,
          normCombined: normCombined,
          sentDate: effectiveSent,
          course: match.course,
          courseSlots: courseSlots,
          weekAAnchorIso: weekAAnchorIso,
          preferDayFirst: preferDayFirst,
        );
        if (proposal != null) proposals.add(proposal);
        continue;
      }

      candidates++;
      final item = _parseAssessment(
        email: email,
        subject: subject,
        cleanBody: cleanBody,
        combined: combined,
        normSubj: normSubj,
        normBody: normBody,
        sentDate: effectiveSent,
        course: match.course,
        rawCode: match.rawCode,
        courseSlots: courseSlots,
        weekAAnchorIso: weekAAnchorIso,
        preferDayFirst: preferDayFirst,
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
      proposals: proposals,
      suppressedDiagnostics: diagnostics,
      stats: ParseStats(
        scanned: emails.length,
        candidates: candidates,
        parsed: assessments.length,
        skippedDuplicates: skippedDupes,
        skippedStale: skippedStale,
        skippedOtherSection: skippedOtherSection,
        proposalsFound: proposals.length,
      ),
    );
  }

  Assessment _parseAssessment({
    required RawEmail email,
    required String subject,
    required String cleanBody,
    required String combined,
    required String normSubj,
    required String normBody,
    required DateTime sentDate,
    required Course? course,
    required String? rawCode,
    required List<ScheduleSlot> courseSlots,
    required String? weekAAnchorIso,
    required bool preferDayFirst,
  }) {
    final url = AnnouncementTextUtils.extractLmsUrl(email.body) ?? email.sourceUrl;
    final type = _classifier.classifyType(
      subject, cleanBody, url, normSubject: normSubj, normBody: normBody,
    );
    final title = _classifier.buildTitle(
      subject, cleanBody, rawCode, type, normSubject: normSubj, normBody: normBody,
    );
    final instructor = AnnouncementTextUtils.extractInstructor(email.from);
    final topics = AnnouncementTextUtils.extractTopics(cleanBody, title);
    final dtRes = _dateExtractor.resolve(
      subject: subject,
      cleanBody: cleanBody,
      sentDate: sentDate,
      course: course,
      courseSlots: courseSlots,
      weekAAnchorIso: weekAAnchorIso,
      preferDayFirst: preferDayFirst,
      normSubject: normSubj,
      normBody: normBody,
    );
    final warnings = [...AnnouncementTextUtils.extractWarnings(combined), ...dtRes.warnings];

    return Assessment(
      id: email.id,
      courseId: rawCode,
      courseName: course?.name,
      title: title,
      type: type,
      source: email.source,
      confidence: ConfidenceTier.inferred,
      lifecycleState: dtRes.dateIso == null
          ? AssessmentLifecycleState.undated
          : AssessmentLifecycleState.scheduled,
      dateIso: dtRes.dateIso,
      startTime: dtRes.startTime,
      endTime: dtRes.endTime,
      room: dtRes.room,
      group: dtRes.group,
      instructor: instructor,
      topics: topics,
      warnings: warnings,
      provenanceNote: dtRes.provenanceNote,
      sourceUrl: url,
      sourceSnippet: cleanBody.length > 400 ? '${cleanBody.substring(0, 400)}…' : cleanBody,
    );
  }

  ScheduleChangeProposal? _buildScheduleProposal({
    required RawEmail email,
    required AnnouncementIntent intent,
    required String subject,
    required String cleanBody,
    required String normSubj,
    required String normBody,
    required String normCombined,
    required DateTime sentDate,
    required Course? course,
    required List<ScheduleSlot> courseSlots,
    required String? weekAAnchorIso,
    required bool preferDayFirst,
  }) {
    if (course == null || courseSlots.isEmpty) return null;
    final dtRes = _dateExtractor.resolve(
      subject: subject,
      cleanBody: cleanBody,
      sentDate: sentDate,
      course: course,
      courseSlots: courseSlots,
      weekAAnchorIso: weekAAnchorIso,
      preferDayFirst: preferDayFirst,
      normSubject: normSubj,
      normBody: normBody,
    );
    if (dtRes.dateIso == null || dtRes.matchedSlot == null) return null;
    final slot = dtRes.matchedSlot!;
    final isCancel = intent == AnnouncementIntent.scheduleCancellation;
    final newRoom = isCancel
        ? null
        : _classifier.extractMovedRoom(normCombined, alreadyNormalized: true);
    if (!isCancel && (newRoom == null || newRoom.isEmpty)) return null;

    final kind = isCancel ? ScheduleExceptionKind.cancelled : ScheduleExceptionKind.roomChanged;
    return ScheduleChangeProposal(
      id: 'prop_${email.id}_${slot.id}_${dtRes.dateIso}',
      slotId: slot.id,
      courseId: course.id,
      courseName: course.displayName,
      slotKind: slot.slotType ?? 'class',
      kind: kind,
      dateIso: dtRes.dateIso!,
      slotStartTime: slot.startTime,
      slotEndTime: slot.endTime,
      previousRoom: slot.room,
      newRoom: newRoom,
      speaker: AnnouncementTextUtils.extractInstructor(email.from),
      source: email.source,
      sourceSnippet: cleanBody.length > 240 ? '${cleanBody.substring(0, 240)}…' : cleanBody,
      provenanceNote: dtRes.provenanceNote,
    );
  }
}
