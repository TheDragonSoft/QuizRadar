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
        prompt: timetablePrompt,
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
    var cleaned = rawText
        .replaceAll(RegExp(r'^```(?:json)?\s*|\s*```$'), '')
        .trim();
    // Small on-device VLMs sometimes wrap JSON in a short preamble/postamble.
    final firstBrace = cleaned.indexOf('{');
    final lastBrace = cleaned.lastIndexOf('}');
    if (firstBrace != -1 && lastBrace > firstBrace) {
      cleaned = cleaned.substring(firstBrace, lastBrace + 1);
    }
    final map = jsonDecode(cleaned) as Map<String, dynamic>;

    final courses = <Course>[];
    final slots = <ScheduleSlot>[];
    var dropped = 0;

    for (final item in (map['courses'] as List<dynamic>? ?? const [])) {
      if (item is Map<String, dynamic> &&
          (item['id']?.toString().trim().isNotEmpty ?? false)) {
        courses.add(Course.fromJson(item));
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
      final st = item['startTime']?.toString() ?? '';
      final et = item['endTime']?.toString() ?? '';
      final cid = item['courseId']?.toString() ?? '';
      final rawDay = item['dayIndex'];
      final dayIndex = rawDay is int ? rawDay : int.tryParse('$rawDay');
      if (cid.isEmpty ||
          dayIndex == null ||
          dayIndex < 0 ||
          dayIndex > 6 ||
          !_isValidHm(st) ||
          !_isValidHm(et)) {
        dropped++;
        continue;
      }
      idx++;
      slots.add(
        ScheduleSlot.fromJson({
          ...item,
          'id': item['id']?.toString() ?? 'slot-$idx',
          'dayIndex': dayIndex,
        }),
      );
    }

    return ExtractedTimetableResult(
      schedule: ScheduleData(
        semester: map['semester'] as String?,
        courses: courses,
        slots: slots,
      ),
      droppedRows: dropped,
      modelUsed: model,
    );
  }

  static bool _isValidHm(String v) {
    final m = RegExp(r'^(\d{2}):(\d{2})$').firstMatch(v);
    if (m == null) return false;
    final h = int.parse(m.group(1)!);
    final min = int.parse(m.group(2)!);
    return h >= 0 && h <= 23 && min >= 0 && min <= 59;
  }
}
