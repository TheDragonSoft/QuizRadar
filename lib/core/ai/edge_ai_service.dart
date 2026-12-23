import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_edge_ai/flutter_edge_ai.dart';
import 'package:flutter_edge_ai_litertlm/flutter_edge_ai_litertlm.dart';

/// Descriptor for a curated, ungated, SHA-256-verified on-device vision model
/// backed by Google's LiteRT-LM runtime (the same runtime as Google AI Edge Gallery).
class EdgeVisionModel {
  const EdgeVisionModel({
    required this.id,
    required this.name,
    required this.sizeLabel,
    required this.ramHint,
    required this.tag,
    required this.summary,
    required this.variant,
  });

  final String id;
  final String name;
  final String sizeLabel;
  final String ramHint;
  final String tag;
  final String summary;
  final LiteRtLmVariant variant;

  String get catalogVariantId => variant.id;
}

class EdgeModelInstallState {
  const EdgeModelInstallState({
    required this.model,
    required this.installed,
    required this.active,
    this.installationId,
  });

  final EdgeVisionModel model;
  final bool installed;
  final bool active;
  final String? installationId;
}

/// Abstract runtime bridge so [EdgeAiService] can be unit-tested without
/// loading native LiteRT-LM FFI libraries or hitting Hugging Face.
abstract class EdgeAiDriver {
  Future<void> initialize();
  Future<List<EdgeDriverInstallation>> listInstallations();
  Future<void> installVariant(
    LiteRtLmVariant variant, {
    void Function(int percent)? onProgress,
    CancelToken? cancelToken,
  });
  Future<void> activateInstallation(String installationId);
  Future<void> uninstallInstallation(String installationId);
  Future<String> generateFromImage({
    required LiteRtLmVariant variant,
    required Uint8List imageBytes,
    required String prompt,
  });
}

class EdgeDriverInstallation {
  const EdgeDriverInstallation({
    required this.installationId,
    required this.catalogVariant,
    required this.isActive,
    required this.isInstalled,
  });

  final String installationId;
  final String? catalogVariant;
  final bool isActive;
  final bool isInstalled;
}

class _LiveLiteRtDriver implements EdgeAiDriver {
  bool _initialized = false;

  @override
  Future<void> initialize() async {
    if (_initialized) return;
    await FlutterEdgeAi.initialize(
      inferenceEngines: const [LiteRtLmEngine()],
    );
    _initialized = true;
  }

  @override
  Future<List<EdgeDriverInstallation>> listInstallations() async {
    await initialize();
    final infos = await FlutterEdgeAi.listInstallations(
      type: ModelManagementType.inference,
    );
    return infos
        .map(
          (i) => EdgeDriverInstallation(
            installationId: i.installationId,
            catalogVariant: i.catalogVariant,
            isActive: i.isActive,
            isInstalled: i.state == InstallationState.installed,
          ),
        )
        .toList();
  }

  @override
  Future<void> installVariant(
    LiteRtLmVariant variant, {
    void Function(int percent)? onProgress,
    CancelToken? cancelToken,
  }) async {
    await initialize();
    var builder = FlutterEdgeAi.installModelFromCatalog(variant);
    if (onProgress != null) {
      builder = builder.withProgress(onProgress);
    }
    if (cancelToken != null) {
      builder = builder.withCancelToken(cancelToken);
    }
    await builder.install(activate: true);
  }

  @override
  Future<void> activateInstallation(String installationId) async {
    await initialize();
    await FlutterEdgeAi.activateModel(installationId);
  }

  @override
  Future<void> uninstallInstallation(String installationId) async {
    await initialize();
    await FlutterEdgeAi.uninstallModel(installationId);
  }

  static final ResponseFormat timetableResponseFormat = ResponseFormat.jsonSchema(
    const {
      'type': 'object',
      'properties': {
        'semester': {'type': 'string'},
        'courses': {
          'type': 'array',
          'items': {
            'type': 'object',
            'properties': {
              'id': {'type': 'string'},
              'name': {'type': 'string'},
            },
            'required': ['id', 'name'],
            'additionalProperties': false,
          },
        },
        'slots': {
          'type': 'array',
          'items': {
            'type': 'object',
            'properties': {
              'courseId': {'type': 'string'},
              'dayIndex': {'type': 'integer', 'minimum': 0, 'maximum': 6},
              'startTime': {'type': 'string'},
              'endTime': {'type': 'string'},
              'room': {'type': 'string'},
              'slotType': {'type': 'string'},
            },
            'required': ['courseId', 'dayIndex', 'startTime', 'endTime'],
            'additionalProperties': false,
          },
        },
      },
      'required': ['courses', 'slots'],
      'additionalProperties': false,
    },
    name: 'weekly_timetable',
  );

  @override
  Future<String> generateFromImage({
    required LiteRtLmVariant variant,
    required Uint8List imageBytes,
    required String prompt,
  }) async {
    await initialize();
    final maxContext = variant.runtimeDefaults.maxTokens ?? 2048;
    final model = await FlutterEdgeAi.getActiveModel(
      defaults: variant.runtimeDefaults,
      maxTokens: maxContext,
      supportImage: true,
      maxNumImages: 1,
    );
    try {
      final useSchema = model.refusalFor(timetableResponseFormat) == null;
      final responseFormat = useSchema ? timetableResponseFormat : null;
      try {
        return await _runSingleImageTurn(
          model: model,
          imageBytes: imageBytes,
          prompt: prompt,
          responseFormat: responseFormat,
          maxOutputTokens: null,
        );
      } on NonConformingStructuredOutputException catch (e) {
        if (e.text.contains('{') && e.text.contains('}')) {
          return e.text;
        }
        return await _runSingleImageTurn(
          model: model,
          imageBytes: imageBytes,
          prompt: prompt,
          responseFormat: null,
          maxOutputTokens: null,
        );
      } on IncompleteStructuredOutputException catch (e) {
        if (e.partialText.contains('{') &&
            e.partialText.contains('}') &&
            (e.partialText.contains('"courses"') ||
                e.partialText.contains('"slots"'))) {
          return e.partialText;
        }
        return await _runSingleImageTurn(
          model: model,
          imageBytes: imageBytes,
          prompt: prompt,
          responseFormat: null,
          maxOutputTokens: null,
        );
      } on ResponseFormatUnsupportedException {
        return await _runSingleImageTurn(
          model: model,
          imageBytes: imageBytes,
          prompt: prompt,
          responseFormat: null,
          maxOutputTokens: null,
        );
      }
    } finally {
      await model.close();
    }
  }

  Future<String> _runSingleImageTurn({
    required InferenceModel model,
    required Uint8List imageBytes,
    required String prompt,
    required ResponseFormat? responseFormat,
    required int? maxOutputTokens,
  }) async {
    final chat = await model.openChat(
      supportImage: true,
      temperature: 0.1,
      maxOutputTokens: maxOutputTokens,
      responseFormat: responseFormat,
    );
    try {
      await chat.addQueryChunk(
        Message.withImage(
          text: prompt,
          imageBytes: imageBytes,
          isUser: true,
        ),
      );
      final buffer = StringBuffer();
      await for (final chunk in chat.generateChatResponseAsync().timeout(
        const Duration(seconds: 90),
      )) {
        if (chunk is TextResponse) {
          buffer.write(chunk.token);
        }
      }
      return buffer.toString();
    } finally {
      await chat.close();
    }
  }
}

/// Manages curated small on-device vision models (LiteRT-LM) for 100% offline
/// timetable image parsing on Android (arm64) and Windows (x64).
class EdgeAiService {
  EdgeAiService({EdgeAiDriver? driver})
    : _driver = driver ?? _LiveLiteRtDriver(),
      _isCustomDriver = driver != null;

  static const String defaultModelId = 'lfm2.5-vl-450m-extract';

  static final List<EdgeVisionModel> curatedModels = [
    EdgeVisionModel(
      id: 'lfm2.5-vl-450m-extract',
      name: 'LFM2.5-VL 450M Extract',
      sizeLabel: '480 MB',
      ramHint: '~1.5 GB RAM',
      tag: 'Compact · Recommended',
      summary: 'Tiny vision extractor tuned for structured tables & schedules.',
      variant: LiteRtLmModels.lfm2_5Vl450mExtract.int8Ekv2048,
    ),
    EdgeVisionModel(
      id: 'lfm2.5-vl-1.6b-extract',
      name: 'LFM2.5-VL 1.6B Extract',
      sizeLabel: '1.65 GB',
      ramHint: '~3 GB RAM',
      tag: 'Balanced',
      summary: 'Higher OCR precision on dense university timetables.',
      variant: LiteRtLmModels.lfm2_5Vl1_6bExtract.int8Ekv2048,
    ),
    EdgeVisionModel(
      id: 'gemma-4-e2b-it',
      name: 'Gemma 4 E2B',
      sizeLabel: '2.59 GB',
      ramHint: '~4 GB RAM',
      tag: 'Google · Multimodal',
      summary: 'Google AI Edge multimodal flagship (Apache 2.0, ungated).',
      variant: LiteRtLmModels.gemma4E2bIt.generic,
    ),
  ];

  static EdgeVisionModel modelById(String? id) => curatedModels.firstWhere(
    (m) => m.id == id,
    orElse: () => curatedModels.first,
  );

  static bool get isSupportedPlatform =>
      Platform.isAndroid ||
      Platform.isWindows ||
      Platform.isMacOS ||
      Platform.isLinux ||
      Platform.isIOS;

  static bool isSupportedImageMime(String mimeType) {
    final lower = mimeType.toLowerCase().trim();
    return lower == 'image/png' ||
        lower == 'image/jpeg' ||
        lower == 'image/jpg' ||
        lower == 'image/webp';
  }

  final EdgeAiDriver _driver;
  final bool _isCustomDriver;

  bool get _skipInWidgetTest =>
      !_isCustomDriver && Platform.environment.containsKey('FLUTTER_TEST');

  Future<List<EdgeModelInstallState>> listModelStates() async {
    if (_skipInWidgetTest) {
      return curatedModels
          .map(
            (m) => EdgeModelInstallState(
              model: m,
              installed: false,
              active: false,
            ),
          )
          .toList();
    }
    final installed = await _driver.listInstallations();
    return curatedModels.map((model) {
      EdgeDriverInstallation? match;
      for (final item in installed) {
        if (item.isInstalled && item.catalogVariant == model.catalogVariantId) {
          match = item;
          break;
        }
      }
      return EdgeModelInstallState(
        model: model,
        installed: match != null,
        active: match?.isActive ?? false,
        installationId: match?.installationId,
      );
    }).toList();
  }

  Future<void> downloadAndActivate(
    EdgeVisionModel model, {
    void Function(int percent)? onProgress,
    CancelToken? cancelToken,
  }) async {
    if (_skipInWidgetTest) return;
    await _driver.installVariant(
      model.variant,
      onProgress: onProgress,
      cancelToken: cancelToken,
    );
  }

  Future<void> activate(EdgeVisionModel model) async {
    if (_skipInWidgetTest) return;
    final states = await listModelStates();
    final target = states.firstWhere((s) => s.model.id == model.id);
    if (!target.installed || target.installationId == null) {
      throw StateError('Download ${model.name} before activating it.');
    }
    await _driver.activateInstallation(target.installationId!);
  }

  Future<void> delete(EdgeVisionModel model) async {
    if (_skipInWidgetTest) return;
    final states = await listModelStates();
    final target = states.firstWhere((s) => s.model.id == model.id);
    if (target.installationId == null) return;
    await _driver.uninstallInstallation(target.installationId!);
  }

  Future<String> extractRawJson({
    required EdgeVisionModel model,
    required Uint8List bytes,
    required String mimeType,
    required String prompt,
  }) async {
    if (!isSupportedImageMime(mimeType)) {
      throw ArgumentError(
        'On-device vision models read images (PNG, JPG, WebP). '
        'Take a screenshot of your PDF timetable or switch to Gemini Key for PDFs.',
      );
    }
    final states = await listModelStates();
    final target = states.firstWhere((s) => s.model.id == model.id);
    if (!target.installed || target.installationId == null) {
      throw StateError(
        '${model.name} is not downloaded yet. Download it in Settings → Timetable AI import first.',
      );
    }
    if (!target.active) {
      await _driver.activateInstallation(target.installationId!);
    }
    return _driver.generateFromImage(
      variant: model.variant,
      imageBytes: bytes,
      prompt: prompt,
    );
  }
}
