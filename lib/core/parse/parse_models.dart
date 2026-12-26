import '../models/models.dart';

class RawEmail {
  const RawEmail({
    required this.id,
    required this.subject,
    required this.from,
    required this.date,
    required this.body,
    this.snippet,
    this.courseIdHint,
    this.sourceUrl,
    this.source = AssessmentSource.gmail,
  });

  final String id;
  final String subject;
  final String from;
  final String date;
  final String body;
  final String? snippet;
  final String? courseIdHint;
  final String? sourceUrl;
  final AssessmentSource source;
}

class ParseStats {
  const ParseStats({
    this.scanned = 0,
    this.candidates = 0,
    this.parsed = 0,
    this.skippedDuplicates = 0,
    this.skippedStale = 0,
    this.skippedOtherSection = 0,
    this.proposalsFound = 0,
  });

  final int scanned;
  final int candidates;
  final int parsed;
  final int skippedDuplicates;
  final int skippedStale;
  final int skippedOtherSection;
  final int proposalsFound;
}

class SectionSuppressionDiagnostic {
  const SectionSuppressionDiagnostic({
    required this.emailId,
    required this.courseName,
    required this.studentSection,
    required this.mentionedSections,
    required this.note,
  });

  final String emailId;
  final String courseName;
  final String studentSection;
  final List<String> mentionedSections;
  final String note;
}

/// Formats a room/hall/lab label cleanly without duplicating prefixes like
/// `"Room Hall 3"` or `"Room Lab 2"`.
String? formatRoomLabel(String? rawRoom) {
  final t = rawRoom?.trim();
  if (t == null || t.isEmpty || t == kUnknownDisplay) return null;
  if (RegExp(r'^(?:room|hall|lab|building|auditorium|theater|theatre)\b', caseSensitive: false)
      .hasMatch(t)) {
    return t;
  }
  return 'Room $t';
}

/// Actionable 1-tap schedule override proposal (`UC-08.2`) surfaced in Radar
/// without silently mutating the student's recurring timetable.
class ScheduleChangeProposal {
  const ScheduleChangeProposal({
    required this.id,
    required this.slotId,
    required this.courseId,
    required this.courseName,
    required this.slotKind,
    required this.kind,
    required this.dateIso,
    required this.source,
    required this.sourceSnippet,
    required this.provenanceNote,
    this.slotStartTime,
    this.slotEndTime,
    this.previousRoom,
    this.newRoom,
    this.newStartTime,
    this.newEndTime,
    this.speaker,
  });

  final String id;
  final String slotId;
  final String courseId;
  final String courseName;
  final String slotKind;
  final ScheduleExceptionKind kind;
  final String dateIso;
  final String? slotStartTime;
  final String? slotEndTime;
  final String? previousRoom;
  final String? newRoom;
  final String? newStartTime;
  final String? newEndTime;
  final String? speaker;
  final AssessmentSource source;
  final String sourceSnippet;
  final String provenanceNote;

  String get sourceAttribution => speaker != null && speaker!.trim().isNotEmpty
      ? 'From ${speaker!.trim()}'
      : (source == AssessmentSource.moodle
            ? 'From Moodle announcement'
            : 'From course email');

  String get primaryCtaLabel => switch (kind) {
    ScheduleExceptionKind.cancelled => 'Mark cancelled',
    ScheduleExceptionKind.roomChanged => 'Update room',
    ScheduleExceptionKind.rescheduled ||
    ScheduleExceptionKind.extraSession => 'Apply to schedule',
  };

  String get headline {
    final dayLabel = _shortHumanDate(dateIso);
    final kindLabel = slotKind.trim().isEmpty ? 'class' : slotKind.trim().toLowerCase();
    final subjectSlot = '$courseName $kindLabel';
    return switch (kind) {
      ScheduleExceptionKind.cancelled => '$subjectSlot on $dayLabel is cancelled',
      ScheduleExceptionKind.roomChanged =>
        formatRoomLabel(newRoom) != null
            ? '$subjectSlot on $dayLabel moved to ${formatRoomLabel(newRoom)}'
            : '$subjectSlot on $dayLabel moved to another room',
      ScheduleExceptionKind.rescheduled =>
        newStartTime != null
            ? '$subjectSlot on $dayLabel moved to $newStartTime${newEndTime != null ? '–$newEndTime' : ''}'
            : '$subjectSlot on $dayLabel was rescheduled',
      ScheduleExceptionKind.extraSession =>
        'Extra $subjectSlot scheduled on $dayLabel',
    };
  }

  String? get subline {
    final lowerLead = '${sourceAttribution[0].toLowerCase()}${sourceAttribution.substring(1)}';
    final prevLabel = formatRoomLabel(previousRoom);
    if (kind == ScheduleExceptionKind.roomChanged && prevLabel != null) {
      return 'Usually $prevLabel ($lowerLead)';
    }
    return sourceAttribution;
  }

  ScheduleException toScheduleException() => ScheduleException(
    id: 'ex_$id',
    slotId: slotId,
    dateIso: dateIso,
    kind: kind,
    newStartTime: newStartTime,
    newEndTime: newEndTime,
    newRoom: newRoom,
    reason: headline,
  );
}

class ParseBatchResult {
  const ParseBatchResult({
    required this.assessments,
    required this.stats,
    this.proposals = const [],
    this.suppressedDiagnostics = const [],
  });

  final List<Assessment> assessments;
  final ParseStats stats;
  final List<ScheduleChangeProposal> proposals;
  final List<SectionSuppressionDiagnostic> suppressedDiagnostics;
}

/// Normalizes Eastern Arabic numerals (`٠–٩`), Arabic diacritics, alef/taa
/// variants, and whitespace for bilingual EN/AR matching.
String normalizeBilingualText(String input) {
  const eastern = '٠١٢٣٤٥٦٧٨٩';
  final buf = StringBuffer();
  for (final rune in input.runes) {
    final ch = String.fromCharCode(rune);
    final idx = eastern.indexOf(ch);
    if (idx >= 0) {
      buf.write(idx);
    } else if (rune >= 0x064B && rune <= 0x065F) {
      continue;
    } else if (ch == 'أ' || ch == 'إ' || ch == 'آ') {
      buf.write('ا');
    } else if (ch == 'ة') {
      buf.write('ه');
    } else if (ch == 'ى') {
      buf.write('ي');
    } else {
      buf.write(ch);
    }
  }
  return buf.toString();
}

String _shortHumanDate(String iso) {
  final dt = DateTime.tryParse(iso);
  if (dt == null) return iso;
  const wds = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const mos = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${wds[dt.weekday - 1]} ${mos[dt.month - 1]} ${dt.day}';
}
