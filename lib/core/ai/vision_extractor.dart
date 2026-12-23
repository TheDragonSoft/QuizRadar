import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';

import '../models/models.dart';
import 'edge_ai_service.dart';

class ExtractedTimetableResult {
  const ExtractedTimetableResult({
    required this.schedule,
    required this.droppedRows,
    required this.modelUsed,
  });

  final ScheduleData schedule;
  final int droppedRows;
  final String modelUsed;
}

/// Optional, strictly opt-in timetable & syllabus structured extractor.
///
/// Supports three pluggable backends:
/// 1. On-Device Edge AI (LiteRT-LM `.litertlm` vision models — 100% offline on phone & desktop)
/// 2. BYOK Google Gemini (`x-goog-api-key` header, Flash-Lite / Flash ladder)
/// 3. Local OpenAI-compatible server (e.g. Ollama `http://localhost:11434/v1`
///    running `qwen2.5vl:3b` or `gemma3:4b`)
class VisionExtractor {
  VisionExtractor({Dio? dio, EdgeAiService? edgeAi})
    : _dio = dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 20),
              receiveTimeout: const Duration(seconds: 60),
            ),
          ),
      _edgeAi = edgeAi ?? EdgeAiService();

  static const String verbatimDisclosure =
      "Your timetable images or syllabus files are sent to Google's Gemini API "
      'when cloud AI import is used. On Google\'s free tier, Google may use '
      'that content to improve its products. Switch to Off, On-Device AI, or '
      'Local Server to stay fully local.';

  static const List<String> geminiModels = [
    'gemini-2.5-flash-lite',
    'gemini-2.5-flash',
    'gemini-flash-latest',
  ];

  /// Short, schema-first prompt for compact on-device VLMs (no colon-headed
  /// bullet sections or fake example course IDs that tiny extractors echo).
  static const String edgeTimetablePrompt =
      'Extract the weekly university timetable from this image as JSON. '
      'Only include courses and class times visible in the image; use empty string for missing values. '
      'Return JSON with keys semester, courses (array of id, name), and slots '
      '(array of courseId, dayIndex, startTime, endTime, room, slotType). '
      'Use dayIndex 0 for Sunday through 6 for Saturday, and 24-hour HH:MM times.';

  static const String timetablePrompt = '''
Extract the student's university weekly timetable from this image or document.
HONESTY RULES (strict):
- Never invent a semester, room, time, or course not printed on the document.
- Use null for any missing room, type, group, or semester.
- Return ONLY valid JSON:
{
  "semester": "Fall 2026",
  "courses": [{"id": "CSE241", "name": "Digital Systems", "colorHex": "#2563EB"}],
  "slots": [{"id": "s1", "courseId": "CSE241", "dayIndex": 0, "startTime": "09:00", "endTime": "10:30", "room": null, "slotType": "Lecture", "group": null}]
}
dayIndex uses 0=Sunday .. 6=Saturday. startTime/endTime use 24-hour HH:MM.
''';

  final Dio _dio;
  final EdgeAiService _edgeAi;

  Future<ExtractedTimetableResult> extractTimetable({
    required Uint8List bytes,
    required String mimeType,
    required AiBackendMode mode,
    String? geminiApiKey,
    String? edgeModelId,
    String localBaseUrl = 'http://localhost:11434/v1',
    String localModel = 'qwen2.5vl:3b',
  }) async {
    if (mode == AiBackendMode.off) {
      throw StateError('AI import is turned off in Settings.');
    }

    if (mode == AiBackendMode.onDeviceEdge) {
      final model = EdgeAiService.modelById(edgeModelId);
      final rawJson = await _edgeAi.extractRawJson(
        model: model,
        bytes: bytes,
        mimeType: mimeType,
        prompt: edgeTimetablePrompt,
      );
      return parseTimetableJson(rawJson, '${model.name} (On-Device)');
    }

    final b64 = base64Encode(bytes);
    if (mode == AiBackendMode.localOpenAi) {
      final rawJson = await _callLocalOpenAi(
        baseUrl: localBaseUrl,
        model: localModel,
        mimeType: mimeType,
        base64Data: b64,
      );
      return parseTimetableJson(rawJson, localModel);
    }

    final key = (geminiApiKey ?? '').trim();
    if (key.isEmpty) {
      throw StateError('Add your Gemini API key in Settings first.');
    }

    Object? lastError;
    for (final model in geminiModels) {
      try {
        final rawJson = await _callGemini(
          apiKey: key,
          model: model,
          mimeType: mimeType,
          base64Data: b64,
        );
        return parseTimetableJson(rawJson, model);
      } on DioException catch (e) {
        final status = e.response?.statusCode ?? 0;
        if (status == 404 || status == 503) {
          lastError = e;
          continue;
        }
        rethrow;
      }
    }
    throw Exception('All Gemini models unavailable: $lastError');
  }

  Future<String> _callGemini({
    required String apiKey,
    required String model,
    required String mimeType,
    required String base64Data,
  }) async {
    final res = await _dio.post<Map<String, dynamic>>(
      'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent',
      options: Options(headers: {'x-goog-api-key': apiKey}),
      data: {
        'contents': [
          {
            'parts': [
              {'text': timetablePrompt},
              {
                'inline_data': {'mime_type': mimeType, 'data': base64Data},
              },
            ],
          },
        ],
        'generationConfig': {
          'temperature': 0.1,
          'responseMimeType': 'application/json',
        },
      },
    );
    final candidates = res.data?['candidates'] as List<dynamic>? ?? const [];
    if (candidates.isEmpty) throw StateError('Empty Gemini response.');
    final parts = ((candidates.first as Map)['content'] as Map)['parts'] as List;
    return (parts.first as Map)['text']?.toString() ?? '{}';
  }

  /// Validates a Local AI / OpenAI-compatible base URL.
  /// Allows `http://` ONLY on loopback (`localhost`, `127.0.0.1`, `::1`), or
  /// `https://` with a non-empty host; rejects query/fragment/userinfo.
  static String validateLocalEndpoint(String rawUrl) {
    final clean = rawUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.tryParse(clean);
    final isLoopback = uri != null &&
        (uri.host == 'localhost' || uri.host == '127.0.0.1' || uri.host == '::1');
    final validScheme = uri != null &&
        uri.host.isNotEmpty &&
        uri.userInfo.isEmpty &&
        !uri.hasQuery &&
        !uri.hasFragment &&
        (uri.scheme == 'https' || (uri.scheme == 'http' && isLoopback));
    if (!validScheme) {
      throw ArgumentError(
        'Local AI URL must be http://localhost, http://127.0.0.1, http://[::1], or https://<host> (no query/userinfo).',
      );
    }
    return clean;
  }

  Future<String> _callLocalOpenAi({
    required String baseUrl,
    required String model,
    required String mimeType,
    required String base64Data,
  }) async {
    final clean = validateLocalEndpoint(baseUrl);
    final res = await _dio.post<Map<String, dynamic>>(
      '$clean/chat/completions',
      data: {
        'model': model,
        'temperature': 0.1,
        'messages': [
          {
            'role': 'user',
            'content': [
              {'type': 'text', 'text': timetablePrompt},
              {
                'type': 'image_url',
                'image_url': {'url': 'data:$mimeType;base64,$base64Data'},
              },
            ],
          },
        ],
      },
    );
    final choices = res.data?['choices'] as List<dynamic>? ?? const [];
    if (choices.isEmpty) throw StateError('Empty local AI response.');
    return ((choices.first as Map)['message'] as Map)['content']?.toString() ?? '{}';
  }

  /// Parses & strictly validates structured JSON from any backend (cloud or on-device).
  static ExtractedTimetableResult parseTimetableJson(
    String rawText,
    String model,
  ) {
    final map = _decodeResilientJsonObject(rawText);

    final courses = <Course>[];
    final slots = <ScheduleSlot>[];
    var dropped = 0;

    for (final item in (map['courses'] as List<dynamic>? ?? const [])) {
      if (item is Map<String, dynamic> &&
          (item['id']?.toString().trim().isNotEmpty ?? false)) {
        courses.add(
          Course.fromJson({
            ...item,
            'id': item['id'].toString().trim(),
            'name': (item['name']?.toString().trim().isNotEmpty ?? false)
                ? item['name'].toString().trim()
                : item['id'].toString().trim(),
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
      final cid = item['courseId']?.toString().trim() ?? '';
      final dayIndex = _parseDayIndex(item['dayIndex']);
      if (cid.isEmpty || dayIndex == null || st == null || et == null) {
        dropped++;
        continue;
      }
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

  /// Repairs common small-VLM JSON quirks (markdown fences, preamble text,
  /// stray keyless string tokens like `{"HONESTY RULES (strict):", ...}`,
  /// trailing commas, and output truncated near the token limit) before strict
  /// JSON decoding.
  static Map<String, dynamic> _decodeResilientJsonObject(String rawText) {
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

    // 1. Drop stray keyless string entries inside objects (e.g. `{"HEADING:", "semester": ...}`).
    var repaired = cleaned.replaceAllMapped(
      RegExp(r'([\{,])\s*"(?:\\.|[^"\\])*"\s*,(?=\s*"(?:\\.|[^"\\])*"\s*:)'),
      (m) => m.group(1)!,
    );
    // 2. Strip trailing commas before `}` or `]`.
    repaired = repaired.replaceAllMapped(
      RegExp(r',\s*([\]}])'),
      (m) => m.group(1)!,
    );
    final repairedMap = tryDecode(repaired);
    if (repairedMap != null) return repairedMap;

    // 3. Recover complete courses/slots from JSON truncated at max_tokens.
    final recovered = _recoverTruncatedJson(repaired);
    if (recovered != null) {
      final recoveredMap = tryDecode(recovered);
      if (recoveredMap != null) return recoveredMap;
    }

    // Re-run jsonDecode on repaired text to surface a clean FormatException.
    final decoded = jsonDecode(repaired);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Model output was not a JSON object.');
    }
    return decoded;
  }

  /// Trims an incomplete trailing JSON fragment back to the last complete
  /// closed object/array boundary and balances any remaining open delimiters.
  static String? _recoverTruncatedJson(String input) {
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

    // Recompute unclosed delimiters on the clean prefix.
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

  static String? _nonEmptyOrNull(Object? raw) {
    final s = raw?.toString().trim();
    if (s == null || s.isEmpty || s.toLowerCase() == 'null') return null;
    return s;
  }

  static int? _parseDayIndex(Object? raw) {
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

  static String? _normalizeHm(String? v) {
    if (v == null) return null;
    final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(v.trim());
    if (m == null) return null;
    final h = int.parse(m.group(1)!);
    final min = int.parse(m.group(2)!);
    if (h < 0 || h > 23 || min < 0 || min > 59) return null;
    return '${h.toString().padLeft(2, '0')}:${min.toString().padLeft(2, '0')}';
  }
}
