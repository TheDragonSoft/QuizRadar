import 'dart:convert';

import '../models/models.dart';

/// Strict I/O contract version matching `ml/event_parser/schema.py`.
const String kEventParserSchemaVersion = '1.0.0';

/// Task hint passed to the local fine-tuned academic event & timetable parser.
enum EventParserTask {
  auto('auto'),
  timetableOcr('timetable_ocr'),
  announcement('announcement'),
  message('message'),
  syllabus('syllabus');

  const EventParserTask(this.wireValue);
  final String wireValue;
}

/// Exact system prompt used during QLoRA/BF16 LoRA training in
/// `ml/event_parser/schema.py` so inference matches training distribution 1:1.
const String kEventParserSystemPrompt =
    "You are QuizRadar's offline academic parser. Convert raw university timetables, "
    'OCR dumps, Moodle announcements, professor/TA messages, and syllabus excerpts '
    'into a single strict JSON object with exactly four keys: '
    '"courses", "slots", "assessments", and "scheduleExceptions".\n'
    'HONESTY RULES:\n'
    '1. Never fabricate a date, time, room, course, or section not supported by the input '
    'or known_courses schedule. Unknown values MUST be null.\n'
    '2. Repair OCR typos in course codes, rooms, and times ONLY when strongly supported by '
    'known_courses or unambiguous OCR digit/letter patterns (e.g., CSE2S2 -> CSE252).\n'
    '3. Use 0=Sunday..6=Saturday for dayIndex, YYYY-MM-DD for dateIso, and 24-hour HH:MM '
    'for startTime/endTime.\n'
    '4. Set assessment timeKind honestly: undated (no dateIso), timeTba (dateIso without '
    'clock time), dayDeadline (23:55-23:59 cutoff or 00:00 cutoff for assignment/onlineQuiz/'
    'labAssessment), or timedBlock (valid startTime).\n'
    '5. Every assessment and scheduleException must include a concise provenanceNote.\n'
    '6. Ignore non-academic noise, promotions, grade-only posts, and notices strictly for '
    'a different student section; return empty arrays for all four keys.\n'
    'Return ONLY valid minified JSON with no markdown fences or extra text.';

/// Serializes [ScheduleData] into the `known_courses` context array expected by
/// the local parser model (for OCR typo repair, alias matching, and section filtering).
List<Map<String, dynamic>> serializeKnownCourses(ScheduleData? schedule) {
  if (schedule == null || schedule.courses.isEmpty) return const [];
  return [
    for (final course in schedule.courses)
      {
        'id': course.id,
        'name': course.name,
        'aliases': course.aliases,
        'studentSection': course.studentSection,
        'instructorEmail': course.instructorEmail,
        'slots': [
          for (final slot in schedule.slotsForCourse(course.id))
            {
              'dayIndex': slot.dayIndex,
              'startTime': slot.startTime,
              'endTime': slot.endTime,
              'room': slot.room,
              'slotType': slot.slotType,
              'group': slot.group,
            },
        ],
      },
  ];
}

/// Formats multi-pass OCR row lines into the exact text layout seen in training.
String formatOcrPassesForParser(List<List<String>> passes) {
  final nonEmpty = passes.where((p) => p.isNotEmpty).toList();
  if (nonEmpty.isEmpty) return '';
  if (nonEmpty.length == 1) return nonEmpty.first.join('\n');
  final blocks = <String>[
    for (var i = 0; i < nonEmpty.length; i++)
      '[OCR Pass ${i + 1}]\n${nonEmpty[i].join('\n')}',
  ];
  return blocks.join('\n\n');
}

/// Builds the deterministic minified JSON user prompt matching
/// `build_user_prompt()` in `ml/event_parser/schema.py`.
String buildEventParserUserPrompt({
  required String rawText,
  EventParserTask task = EventParserTask.auto,
  String? referenceDateIso,
  bool preferDayFirst = true,
  ScheduleData? knownSchedule,
}) => jsonEncode({
  'task': task.wireValue,
  'reference_date': referenceDateIso,
  'prefer_day_first': preferDayFirst,
  'known_courses': serializeKnownCourses(knownSchedule),
  'raw_text': rawText,
});
