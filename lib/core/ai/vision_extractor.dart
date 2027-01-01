import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';

import '../../platform/offline_ocr.dart';
import '../models/models.dart';
import 'edge_ai_service.dart';
import 'local_parser_service.dart';
import 'timetable_json_parser.dart';
import 'timetable_ocr_parser.dart';

class TimetableExtractionException implements Exception {
  const TimetableExtractionException(this.code, this.message);
  final String code;
  final String message;
  @override
  String toString() => message;
}

class ExtractedTimetableResult {
  const ExtractedTimetableResult({
    required this.schedule,
    required this.droppedRows,
    required this.modelUsed,
    this.scoredSlots = const [],
  });
  final ScheduleData schedule;
  final int droppedRows;
  final String modelUsed;
  final List<ScoredOcrSlot> scoredSlots;

  /// Returns scored slots (computing default scores if produced by JSON VLM).
  List<ScoredOcrSlot> get effectiveScoredSlots => scoredSlots.isNotEmpty
      ? scoredSlots
      : OcrConfidenceScorer.scoreExtractedSchedule(schedule);
}

/// Optional, strictly opt-in timetable & syllabus structured extractor.
/// Backends: (1) On-Device native offline OCR (Windows & Android) + LiteRT-LM,
/// (2) BYOK Google Gemini, (3) Local OpenAI-compatible server.
class VisionExtractor {
  VisionExtractor({
    Dio? dio, EdgeAiService? edgeAi, LocalParserService? localParser, OfflineOcrService? offlineOcr,
  }) : _dio = dio ?? Dio(BaseOptions(connectTimeout: const Duration(seconds: 20), receiveTimeout: const Duration(seconds: 60))),
       _edgeAi = edgeAi ?? EdgeAiService(),
       _localParser = localParser,
       _offlineOcr = offlineOcr ?? const OfflineOcrService();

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

  static const String edgeTimetablePrompt =
      'Read this university timetable image and return ONLY valid JSON with two keys: '
      '"courses" (array of {"id", "name"}) and '
      '"slots" (array of {"courseId", "day", "startTime", "endTime", "room", "slotType", "group"}). '
      'Include only courses and class rows visible in the image. '
      'Use 24-hour HH:MM times and empty string for any missing field.';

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
  final LocalParserService? _localParser;
  final OfflineOcrService _offlineOcr;

  Future<ExtractedTimetableResult> extractTimetable({
    required Uint8List bytes,
    required String mimeType,
    required AiBackendMode mode,
    String? geminiApiKey,
    String? edgeModelId,
    String? localParserModelId,
    ScheduleData? knownSchedule,
    String localBaseUrl = 'http://localhost:11434/v1',
    String localModel = 'qwen2.5vl:3b',
  }) async {
    if (mode == AiBackendMode.off) {
      throw StateError('AI import is turned off in Settings.');
    }

    if (mode == AiBackendMode.onDeviceEdge) {
      if (!EdgeAiService.isSupportedImageMime(mimeType)) {
        throw ArgumentError(
          'On-device import reads images (PNG, JPG, WebP). '
          'Take a screenshot of your PDF timetable or switch to Gemini Key for PDFs.',
        );
      }
      if (_offlineOcr.isSupported) {
        final passes = await _offlineOcr.extractMultiPassRowLines(
          bytes,
          extension: mimeType.split('/').last,
        );
        if (passes.isNotEmpty) {
          final parsed = _localParser != null
              ? await _localParser.parseOrRepairOcrPasses(
                  passes, knownSchedule: knownSchedule,
                  deterministicLabel: _offlineOcr.platformModelLabel,
                  modelId: localParserModelId, preferOnDevice: true,
                )
              : TimetableOcrParser.parseMultiPass(passes, modelLabel: _offlineOcr.platformModelLabel);
          if (parsed.schedule.slots.isNotEmpty) return parsed;
        }
      }
      final model = EdgeAiService.modelById(edgeModelId);
      final String rawJson;
      try {
        rawJson = await _edgeAi.extractRawJson(
          model: model, bytes: bytes, mimeType: mimeType, prompt: edgeTimetablePrompt,
        );
      } catch (_) {
        throw const TimetableExtractionException(
          'no_vision_model',
          'Could not read this timetable automatically. Crop closer to the grid, or download an on-device vision model in Settings.',
        );
      }
      final parsed = parseTimetableJson(rawJson, '${model.name} (on-device)');
      if (parsed.schedule.slots.isEmpty) {
        throw const TimetableExtractionException(
          'no_slots_found',
          'No timetable rows found in this image. Crop tightly around the weekly grid and try again.',
        );
      }
      return parsed;
    }

    final b64 = base64Encode(bytes);
    if (mode == AiBackendMode.localOpenAi) {
      try {
        return parseTimetableJson(
          await _callLocalOpenAi(
            baseUrl: localBaseUrl, model: localModel, mimeType: mimeType, base64Data: b64,
          ),
          localModel,
        );
      } on DioException {
        throw const TimetableExtractionException('network_error', _networkErrMsg);
      }
    }

    final key = (geminiApiKey ?? '').trim();
    if (key.isEmpty) throw StateError('Add your Gemini API key in Settings first.');

    for (final model in geminiModels) {
      try {
        return parseTimetableJson(
          await _callGemini(apiKey: key, model: model, mimeType: mimeType, base64Data: b64),
          model,
        );
      } on DioException catch (e) {
        final status = e.response?.statusCode ?? 0;
        if (status == 404 || status == 503) continue;
        throw const TimetableExtractionException('network_error', _networkErrMsg);
      }
    }
    throw const TimetableExtractionException('network_error', _networkErrMsg);
  }

  /// Strictly offline OCR-only path used for one-tap "Read on device" when
  /// `aiBackendMode == AiBackendMode.off`. Never touches cloud or LiteRT-LM.
  Future<ExtractedTimetableResult> extractOfflineOcrOnly({
    required Uint8List bytes,
    required String mimeType,
  }) async {
    if (!EdgeAiService.isSupportedImageMime(mimeType)) {
      throw const TimetableExtractionException(
        'unsupported_mime',
        'Only PNG, JPG, and WebP images are supported.',
      );
    }
    if (!_offlineOcr.isSupported) {
      throw const TimetableExtractionException(
        'no_vision_model',
        'Offline text reading is not available on this platform. Choose a backend in Settings.',
      );
    }
    final passes = await _offlineOcr.extractMultiPassRowLines(
      bytes, extension: mimeType.split('/').last,
    );
    if (passes.isNotEmpty) {
      final parsed = TimetableOcrParser.parseMultiPass(
        passes, modelLabel: _offlineOcr.platformModelLabel,
      );
      if (parsed.schedule.slots.isNotEmpty) return parsed;
    }
    throw const TimetableExtractionException(
      'no_slots_found',
      'No timetable rows found in this image. Crop tightly around the weekly grid and try again.',
    );
  }

  /// Validates a Local AI / OpenAI-compatible base URL.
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

  static ExtractedTimetableResult parseTimetableJson(
    String rawText,
    String model,
  ) => parseTimetableJsonPayload(rawText, model);

  static const String _networkErrMsg =
      'Could not reach the AI server. Check your connection or switch to On-Device import in Settings.';
  static const String _emptyAiMsg =
      'The AI returned an empty response. Try again or switch to On-Device import in Settings.';

  Future<String> _callGemini({required String apiKey, required String model, required String mimeType, required String base64Data}) async {
    final res = await _dio.post<Map<String, dynamic>>(
      'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent',
      options: Options(headers: {'x-goog-api-key': apiKey}),
      data: {
        'contents': [
          {
            'parts': [
              {'text': timetablePrompt},
              {'inline_data': {'mime_type': mimeType, 'data': base64Data}},
            ],
          },
        ],
        'generationConfig': {'temperature': 0.1, 'responseMimeType': 'application/json'},
      },
    );
    final candidates = res.data?['candidates'] as List<dynamic>? ?? const [];
    if (candidates.isEmpty) {
      throw const TimetableExtractionException('no_slots_found', _emptyAiMsg);
    }
    final parts = ((candidates.first as Map)['content'] as Map)['parts'] as List;
    return (parts.first as Map)['text']?.toString() ?? '{}';
  }

  Future<String> _callLocalOpenAi({required String baseUrl, required String model, required String mimeType, required String base64Data}) async {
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
              {'type': 'image_url', 'image_url': {'url': 'data:$mimeType;base64,$base64Data'}},
            ],
          },
        ],
      },
    );
    final choices = res.data?['choices'] as List<dynamic>? ?? const [];
    if (choices.isEmpty) {
      throw const TimetableExtractionException('no_slots_found', _emptyAiMsg);
    }
    return ((choices.first as Map)['message'] as Map)['content']?.toString() ?? '{}';
  }
}
