import 'dart:convert';

import '../models/models.dart';
import '../parse/parse_models.dart';
import '../plan/event_time_classifier.dart';

/// Strict, Honesty-Doctrine-validated result decoded from the offline
/// QuizRadar Event & Timetable Parser JSON output (`INV-01`, `INV-02`).
class ParsedEventPayload {
  const ParsedEventPayload({
    required this.courses,
    required this.slots,
    required this.assessments,
    required this.proposals,
    required this.droppedItems,
    required this.modelUsed,
  });

  final List<Course> courses;
  final List<ScheduleSlot> slots;
  final List<Assessment> assessments;
  final List<ScheduleChangeProposal> proposals;
  final int droppedItems;
  final String modelUsed;

  bool get isEmpty =>
      courses.isEmpty &&
      slots.isEmpty &&
      assessments.isEmpty &&
      proposals.isEmpty;

  bool get hasActionableItems =>
      assessments.isNotEmpty || proposals.isNotEmpty || slots.isNotEmpty;

  ScheduleData toScheduleData({String? semester}) => ScheduleData(
    semester: semester,
    courses: courses,
    slots: slots,
  );
}

final _courseIdRe = RegExp(r'^[A-Z0-9][A-Z0-9_-]{1,15}$');
const _validSlotTypes = {'Lecture', 'Tutorial', 'Lab', 'Section'};
const _validAssessmentTypes = {
  'classQuiz': AssessmentType.classQuiz,
  'onlineQuiz': AssessmentType.onlineQuiz,
  'midtermExam': AssessmentType.midtermExam,
  'finalExam': AssessmentType.finalExam,
  'labAssessment': AssessmentType.labAssessment,
  'assignment': AssessmentType.assignment,
};
const _validExceptionKinds = {
  'cancelled': ScheduleExceptionKind.cancelled,
  'rescheduled': ScheduleExceptionKind.rescheduled,
  'roomChanged': ScheduleExceptionKind.roomChanged,
  'extraSession': ScheduleExceptionKind.extraSession,
};

/// Decodes and strictly validates the 4-key JSON contract emitted by the
/// fine-tuned QuizRadar Event Parser model (`courses`, `slots`, `assessments`,
/// `scheduleExceptions`).
ParsedEventPayload parseEventParserJson(
  String rawText, {
  ScheduleData? knownSchedule,
  AssessmentSource source = AssessmentSource.syllabusAi,
  String modelLabel = 'QuizRadar Local Parser',
  String idPrefix = 'local_ai',
}) {
  final map = _decodeResilientObject(rawText);
  var dropped = 0;

  final courses = <Course>[];
  final seenCourses = <String>{};
  for (final item in _listField(map, 'courses')) {
    if (item is! Map<String, dynamic>) { dropped++; continue; }
    final cid = _cleanCourseId(item['id']);
    final name = _cleanText(item['name']) ?? cid;
    if (cid == null || name == null) { dropped++; continue; }
    if (seenCourses.add(cid)) courses.add(Course(id: cid, name: name));
  }

  final slots = <ScheduleSlot>[];
  final seenSlots = <String>{};
  for (final item in _listField(map, 'slots')) {
    if (item is! Map<String, dynamic>) { dropped++; continue; }
    final cid = _cleanCourseId(item['courseId']);
    final day = _parseDayIndex(item['dayIndex']);
    final st = _cleanStrictHm(item['startTime']);
    final et = _cleanStrictHm(item['endTime']);
    final stMin = parseStrictClockMinutes(st);
    final etMin = parseStrictClockMinutes(et);
    if (cid == null || day == null || st == null || et == null || stMin == null || etMin == null || etMin <= stMin) {
      dropped++;
      continue;
    }
    final parity = WeekParity.fromString(item['weekParity']?.toString());
    if (!seenSlots.add('$cid|$day|$st|$et|${parity.name}')) continue;
    final rawType = _cleanText(item['slotType']);
    slots.add(ScheduleSlot(
      id: '$idPrefix-slot-${slots.length + 1}',
      courseId: cid, dayIndex: day, startTime: st, endTime: et,
      room: _cleanText(item['room']),
      slotType: _validSlotTypes.contains(rawType) ? rawType : null,
      group: _cleanText(item['group']),
      weekParity: parity,
    ));
  }

  final assessments = <Assessment>[];
  for (final item in _listField(map, 'assessments')) {
    if (item is! Map<String, dynamic>) { dropped++; continue; }
    final title = _cleanText(item['title']);
    final type = _validAssessmentTypes[item['type']?.toString().trim()];
    if (title == null || type == null) { dropped++; continue; }
    final cid = _cleanCourseId(item['courseId']);
    final rawDate = _cleanText(item['dateIso']);
    if (rawDate != null && !isValidIsoDate(rawDate)) { dropped++; continue; }
    final st = rawDate == null ? null : _cleanStrictHm(item['startTime']);
    final etRaw = (rawDate == null || st == null) ? null : _cleanStrictHm(item['endTime']);
    final stMin = parseStrictClockMinutes(st);
    final etMin = parseStrictClockMinutes(etRaw);
    final et = (stMin != null && etMin != null && etMin > stMin) ? etRaw : null;
    final courseName = cid != null
        ? (knownSchedule?.findCourse(cid)?.name ?? _courseNameInList(courses, cid))
        : null;
    assessments.add(Assessment(
      id: '$idPrefix-a-${assessments.length + 1}',
      courseId: cid, courseName: courseName, title: title, type: type,
      source: source, confidence: ConfidenceTier.inferred,
      lifecycleState: rawDate == null ? AssessmentLifecycleState.undated : AssessmentLifecycleState.scheduled,
      dateIso: rawDate, startTime: st, endTime: et, room: _cleanText(item['room']),
      provenanceNote: _cleanText(item['provenanceNote']) ?? 'Extracted locally by $modelLabel',
    ));
  }

  final proposals = <ScheduleChangeProposal>[];
  for (final item in _listField(map, 'scheduleExceptions')) {
    if (item is! Map<String, dynamic>) { dropped++; continue; }
    final cid = _cleanCourseId(item['courseId']);
    final dateIso = _cleanText(item['dateIso']);
    final kind = _validExceptionKinds[item['kind']?.toString().trim()];
    if (cid == null || dateIso == null || !isValidIsoDate(dateIso) || kind == null) {
      dropped++;
      continue;
    }
    final rawSlotType = _cleanText(item['slotType']);
    final slotType = _validSlotTypes.contains(rawSlotType) ? rawSlotType : null;
    final matchedSlot = _matchSlotForException(knownSchedule, cid, slotType, dateIso);
    final newStart = _cleanStrictHm(item['newStartTime']);
    final newEndRaw = newStart == null ? null : _cleanStrictHm(item['newEndTime']);
    final nsMin = parseStrictClockMinutes(newStart);
    final neMin = parseStrictClockMinutes(newEndRaw);
    final newEnd = (nsMin != null && neMin != null && neMin > nsMin) ? newEndRaw : null;
    final course = knownSchedule?.findCourse(cid);
    proposals.add(ScheduleChangeProposal(
      id: '$idPrefix-ex-${proposals.length + 1}',
      slotId: matchedSlot?.id ?? 'unmatched_$cid',
      courseId: course?.id ?? cid,
      courseName: course?.displayName ?? _courseNameInList(courses, cid) ?? cid,
      slotKind: slotType ?? matchedSlot?.slotType ?? 'class',
      kind: kind, dateIso: dateIso,
      slotStartTime: matchedSlot?.startTime, slotEndTime: matchedSlot?.endTime,
      previousRoom: matchedSlot?.room, newRoom: _cleanText(item['newRoom']),
      newStartTime: newStart, newEndTime: newEnd, source: source, sourceSnippet: '',
      provenanceNote: _cleanText(item['provenanceNote']) ?? 'Extracted locally by $modelLabel',
    ));
  }

  return ParsedEventPayload(
    courses: assignDistinctCourseColors(courses),
    slots: slots,
    assessments: assessments,
    proposals: proposals,
    droppedItems: dropped,
    modelUsed: modelLabel,
  );
}

List<dynamic> _listField(Map<String, dynamic> map, String key) {
  final raw = map[key];
  return raw is List<dynamic> ? raw : const [];
}

String? _cleanText(Object? raw) {
  final s = raw?.toString().trim();
  if (s == null || s.isEmpty) return null;
  final lower = s.toLowerCase();
  if (lower == 'null' ||
      lower == 'tba' ||
      lower == 'tbd' ||
      lower == 'n/a' ||
      lower == 'none' ||
      lower == 'unknown' ||
      s == '-' ||
      s == '—') {
    return null;
  }
  return s;
}

String? _cleanCourseId(Object? raw) {
  final s = _cleanText(raw)?.replaceAll(RegExp(r'\s+'), '').toUpperCase();
  if (s == null || !_courseIdRe.hasMatch(s)) return null;
  return s;
}

String? _cleanStrictHm(Object? raw) {
  final s = _cleanText(raw);
  final mins = parseStrictClockMinutes(s);
  return mins == null ? null : formatClockMinutes(mins);
}

int? _parseDayIndex(Object? raw) {
  if (raw is int) return (raw >= 0 && raw <= 6) ? raw : null;
  final parsed = int.tryParse(raw?.toString().trim() ?? '');
  return (parsed != null && parsed >= 0 && parsed <= 6) ? parsed : null;
}

String? _courseNameInList(List<Course> courses, String cid) {
  for (final c in courses) {
    if (c.id == cid) return c.name;
  }
  return null;
}

ScheduleSlot? _matchSlotForException(
  ScheduleData? schedule,
  String courseId,
  String? slotType,
  String dateIso,
) {
  if (schedule == null) return null;
  final slots = schedule.slotsForCourse(courseId);
  if (slots.isEmpty) return null;
  final dt = DateTime.tryParse(dateIso);
  final targetDay = dt == null ? null : dt.weekday % 7; // Sun=0..Sat=6
  final daySlots = targetDay == null
      ? slots
      : [for (final s in slots) if (s.dayIndex == targetDay) s];
  final pool = daySlots.isNotEmpty ? daySlots : slots;
  if (slotType != null) {
    for (final s in pool) {
      if ((s.slotType ?? '').toLowerCase() == slotType.toLowerCase()) return s;
    }
  }
  return pool.length == 1 ? pool.first : (daySlots.isNotEmpty ? daySlots.first : null);
}

Map<String, dynamic> _decodeResilientObject(String rawText) {
  var cleaned = rawText
      .replaceAll(RegExp(r'^```(?:json)?\s*|\s*```$', caseSensitive: false), '')
      .trim();
  final first = cleaned.indexOf('{');
  if (first == -1) {
    throw const FormatException('Local parser output contained no JSON object.');
  }
  final last = cleaned.lastIndexOf('}');
  cleaned = last > first ? cleaned.substring(first, last + 1) : cleaned.substring(first);
  cleaned = cleaned.replaceAllMapped(RegExp(r',\s*([\]}])'), (m) => m.group(1)!);
  final decoded = jsonDecode(cleaned);
  if (decoded is! Map<String, dynamic>) {
    throw const FormatException('Local parser output was not a JSON object.');
  }
  return decoded;
}
