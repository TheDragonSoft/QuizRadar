import 'dart:convert';

import '../models/models.dart';
import 'vision_extractor.dart';

/// Strict, resilient JSON timetable parser shared by on-device VLMs, Gemini,
/// and local OpenAI-compatible servers.
///
/// Repairs common small-VLM JSON quirks (markdown fences, preamble text, stray
/// keyless string tokens, trailing commas, and output truncated near max_tokens)
/// before strictly validating courses, day indices, and 24-hour times.
ExtractedTimetableResult parseTimetableJsonPayload(
  String rawText,
  String model,
) {
  final map = _decodeResilientJsonObject(rawText);

  final courses = <Course>[];
  final seenCourseIds = <String>{};
  final slots = <ScheduleSlot>[];
  final seenSlotKeys = <String>{};
  var dropped = 0;

  for (final item in (map['courses'] as List<dynamic>? ?? const [])) {
    if (item is Map<String, dynamic> &&
        (item['id']?.toString().trim().isNotEmpty ?? false)) {
      final cid = item['id'].toString().trim().toUpperCase();
      if (!seenCourseIds.add(cid)) continue;
      courses.add(
        Course.fromJson({
          ...item,
          'id': cid,
          'name': (item['name']?.toString().trim().isNotEmpty ?? false)
              ? item['name'].toString().trim()
              : cid,
        }),
      );
    } else {
      dropped++;
    }
  }

  var idx = 0;
  for (final item in (map['slots'] as List<dynamic>? ?? const [])) {
    if (item is! Map<String, dynamic>) {
      dropped++;
      continue;
    }
    final st = _normalizeHm(item['startTime']?.toString());
    final et = _normalizeHm(item['endTime']?.toString());
    final cid = item['courseId']?.toString().trim().toUpperCase() ?? '';
    final dayIndex = _parseDayIndex(item['dayIndex'] ?? item['day']);
    if (cid.isEmpty ||
        dayIndex == null ||
        st == null ||
        et == null ||
        _toMinutes(et) <= _toMinutes(st)) {
      dropped++;
      continue;
    }
    final dedupeKey = '$cid|$dayIndex|$st|$et';
    if (!seenSlotKeys.add(dedupeKey)) continue;

    idx++;
    slots.add(
      ScheduleSlot.fromJson({
        ...item,
        'id': _nonEmptyOrNull(item['id']) ?? 'slot-$idx',
        'courseId': cid,
        'dayIndex': dayIndex,
        'startTime': st,
        'endTime': et,
        'room': _nonEmptyOrNull(item['room']),
        'slotType': _nonEmptyOrNull(item['slotType']),
        'group': _nonEmptyOrNull(item['group']),
      }),
    );
  }

  return ExtractedTimetableResult(
    schedule: ScheduleData(
      semester: _nonEmptyOrNull(map['semester']),
      courses: courses,
      slots: slots,
    ),
    droppedRows: dropped,
    modelUsed: model,
  );
}

Map<String, dynamic> _decodeResilientJsonObject(String rawText) {
  var cleaned = rawText
      .replaceAll(RegExp(r'^```(?:json)?\s*|\s*```$'), '')
      .trim();
  final firstBrace = cleaned.indexOf('{');
  if (firstBrace == -1) {
    throw const FormatException('Model output contained no JSON object.');
  }
  final lastBrace = cleaned.lastIndexOf('}');
  cleaned = lastBrace > firstBrace
      ? cleaned.substring(firstBrace, lastBrace + 1)
      : cleaned.substring(firstBrace);

  Map<String, dynamic>? tryDecode(String candidate) {
    try {
      final decoded = jsonDecode(candidate);
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {}
    return null;
  }

  final direct = tryDecode(cleaned);
  if (direct != null) return direct;

  var repaired = cleaned.replaceAllMapped(
    RegExp(r'([\{,])\s*"(?:\\.|[^"\\])*"\s*,(?=\s*"(?:\\.|[^"\\])*"\s*:)'),
    (m) => m.group(1)!,
  );
  repaired = repaired.replaceAllMapped(
    RegExp(r',\s*([\]}])'),
    (m) => m.group(1)!,
  );
  final repairedMap = tryDecode(repaired);
  if (repairedMap != null) return repairedMap;

  final recovered = _recoverTruncatedJson(repaired);
  if (recovered != null) {
    final recoveredMap = tryDecode(recovered);
    if (recoveredMap != null) return recoveredMap;
  }

  final decoded = jsonDecode(repaired);
  if (decoded is! Map<String, dynamic>) {
    throw const FormatException('Model output was not a JSON object.');
  }
  return decoded;
}

String? _recoverTruncatedJson(String input) {
  final stack = <String>[];
  var inString = false;
  var escaped = false;
  var lastClosedObjectOrArray = -1;

  for (var i = 0; i < input.length; i++) {
    final ch = input[i];
    if (inString) {
      if (escaped) {
        escaped = false;
      } else if (ch == r'\') {
        escaped = true;
      } else if (ch == '"') {
        inString = false;
      }
      continue;
    }
    if (ch == '"') {
      inString = true;
    } else if (ch == '{' || ch == '[') {
      stack.add(ch);
    } else if (ch == '}' || ch == ']') {
      if (stack.isNotEmpty) {
        stack.removeLast();
        lastClosedObjectOrArray = i;
      }
    }
  }

  if (lastClosedObjectOrArray <= 0) return null;
  final prefix = input.substring(0, lastClosedObjectOrArray + 1);

  final openStack = <String>[];
  inString = false;
  escaped = false;
  for (var i = 0; i < prefix.length; i++) {
    final ch = prefix[i];
    if (inString) {
      if (escaped) {
        escaped = false;
      } else if (ch == r'\') {
        escaped = true;
      } else if (ch == '"') {
        inString = false;
      }
      continue;
    }
    if (ch == '"') {
      inString = true;
    } else if (ch == '{' || ch == '[') {
      openStack.add(ch);
    } else if (ch == '}' || ch == ']') {
      if (openStack.isNotEmpty) openStack.removeLast();
    }
  }

  final suffix = StringBuffer();
  for (var i = openStack.length - 1; i >= 0; i--) {
    suffix.write(openStack[i] == '{' ? '}' : ']');
  }
  return '$prefix$suffix';
}

String? _nonEmptyOrNull(Object? raw) {
  final s = raw?.toString().trim();
  if (s == null || s.isEmpty || s.toLowerCase() == 'null') return null;
  return s;
}

int? _parseDayIndex(Object? raw) {
  if (raw is int) return (raw >= 0 && raw <= 6) ? raw : null;
  final s = raw?.toString().trim().toLowerCase() ?? '';
  final parsed = int.tryParse(s);
  if (parsed != null) return (parsed >= 0 && parsed <= 6) ? parsed : null;
  const names = {
    'sun': 0,
    'sunday': 0,
    'mon': 1,
    'monday': 1,
    'tue': 2,
    'tues': 2,
    'tuesday': 2,
    'wed': 3,
    'wednesday': 3,
    'thu': 4,
    'thur': 4,
    'thurs': 4,
    'thursday': 4,
    'fri': 5,
    'friday': 5,
    'sat': 6,
    'saturday': 6,
  };
  return names[s];
}

String? _normalizeHm(String? v) {
  if (v == null) return null;
  final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(v.trim());
  if (m == null) return null;
  final h = int.parse(m.group(1)!);
  final min = int.parse(m.group(2)!);
  if (h < 0 || h > 23 || min < 0 || min > 59) return null;
  return '${h.toString().padLeft(2, '0')}:${min.toString().padLeft(2, '0')}';
}

int _toMinutes(String hhmm) {
  final p = hhmm.split(':');
  return int.parse(p[0]) * 60 + int.parse(p[1]);
}
