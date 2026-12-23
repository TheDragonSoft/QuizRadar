import 'dart:async';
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

class EdgeLegacyInstallation {
  const EdgeLegacyInstallation({
    required this.installationId,
    required this.displayName,
  });

  final String installationId;
  final String displayName;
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
    this.displayName = '',
  });

  final String installationId;
  final String? catalogVariant;
  final bool isActive;
  final bool isInstalled;
  final String displayName;
}

class _LiveLiteRtDriver implements EdgeAiDriver {
  bool _initialized = false;
  Future<void> _inferenceLock = Future<void>.value();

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
            displayName: i.displayName,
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

  @override
  Future<String> generateFromImage({
    required LiteRtLmVariant variant,
    required Uint8List imageBytes,
    required String prompt,
  }) {
    // Serialize all inference turns so concurrent taps never collide on the
    // cached InferenceModel instance owned by FlutterEdgeAi.
    final next = _inferenceLock.then(
      (_) => _generateSerialized(
        variant: variant,
        imageBytes: imageBytes,
        prompt: prompt,
      ),
    );
    _inferenceLock = next.then<void>((_) {}, onError: (_) {});
    return next;
  }

  Future<String> _generateSerialized({
    required LiteRtLmVariant variant,
    required Uint8List imageBytes,
    required String prompt,
  }) async {
    await initialize();
    final maxContext = variant.runtimeDefaults.maxTokens ?? 4096;

    // FlutterEdgeAi caches and owns the active InferenceModel lifecycle (it
    // closes it automatically on model switch/uninstall). Close ONLY the chat
    // session per turn so we never retire the shared cached model mid-flight.
    Future<InferenceChat> openFreshChat() async {
      final model = await FlutterEdgeAi.getActiveModel(
        defaults: variant.runtimeDefaults,
        maxTokens: maxContext,
        supportImage: true,
        maxNumImages: 1,
      );
      return model.openChat(
        supportImage: true,
        temperature: 0.1,
        maxOutputTokens: maxContext >= 4096 ? 1600 : 1024,
      );
    }

    InferenceChat chat;
    try {
      chat = await openFreshChat();
    } on StateError {
      // If a cached model finished closing right as we opened a chat, fetch a
      // fresh active model instance once.
      chat = await openFreshChat();
    }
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
        const Duration(seconds: 120),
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

/// Manages curated on-device vision models (LiteRT-LM) for 100% offline
/// timetable image parsing on Android (arm64) and Windows (x64).
class EdgeAiService {
  EdgeAiService({EdgeAiDriver? driver})
    : _driver = driver ?? _LiveLiteRtDriver(),
      _isCustomDriver = driver != null;

  static const String defaultModelId = 'qwen2-vl-2b';

  static final List<EdgeVisionModel> curatedModels = [
    EdgeVisionModel(
      id: 'qwen2-vl-2b',
      name: 'Qwen2-VL 2B',
      sizeLabel: '1.66 GB',
      ramHint: '~3 GB RAM',
      tag: '672px OCR · Recommended',
      summary: 'High-res 672×672 vision encoder with 4K context for dense tables.',
      variant: LiteRtLmModels.qwen2Vl2b.generic,
    ),
    EdgeVisionModel(
      id: 'qwen3.5-0.8b-vl',
      name: 'Qwen3.5 0.8B VL',
      sizeLabel: '1.21 GB',
      ramHint: '~2.5 GB RAM',
      tag: 'Compact · Mobile-friendly',
      summary: 'Lighter multimodal model with 4K context for phones.',
      variant: LiteRtLmModels.qwen3_5_0_8b.vlInt8,
    ),
    EdgeVisionModel(
      id: 'gemma-4-e2b-it',
      name: 'Gemma 4 E2B',
      sizeLabel: '2.41 GB',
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

  /// Lists previously downloaded models that are no longer in [curatedModels]
  /// (e.g. older 450M models) so users can cleanly reclaim storage in Settings.
  Future<List<EdgeLegacyInstallation>> listLegacyInstallations() async {
    if (_skipInWidgetTest) return const [];
    final knownVariants = curatedModels.map((m) => m.catalogVariantId).toSet();
    final installed = await _driver.listInstallations();
    return installed
        .where(
          (i) =>
              i.isInstalled &&
              (i.catalogVariant == null ||
                  !knownVariants.contains(i.catalogVariant)),
        )
        .map(
          (i) => EdgeLegacyInstallation(
            installationId: i.installationId,
            displayName: i.displayName.isNotEmpty
                ? i.displayName
                : (i.catalogVariant ?? i.installationId),
          ),
        )
        .toList();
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

  Future<void> deleteInstallationById(String installationId) async {
    if (_skipInWidgetTest) return;
    await _driver.uninstallInstallation(installationId);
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
