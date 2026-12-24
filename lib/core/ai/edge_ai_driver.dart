import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_edge_ai/flutter_edge_ai.dart';
import 'package:flutter_edge_ai_litertlm/flutter_edge_ai_litertlm.dart';

/// Descriptor for a curated, ungated, SHA-256-verified on-device vision model
/// backed by Google's LiteRT-LM runtime.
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

/// Abstract runtime bridge so `EdgeAiService` can be unit-tested without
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

class LiveLiteRtDriver implements EdgeAiDriver {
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
    if (onProgress != null) builder = builder.withProgress(onProgress);
    if (cancelToken != null) builder = builder.withCancelToken(cancelToken);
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
      chat = await openFreshChat();
    }
    try {
      await chat.addQueryChunk(
        Message.withImage(text: prompt, imageBytes: imageBytes, isUser: true),
      );
      final buffer = StringBuffer();
      await for (final chunk in chat.generateChatResponseAsync().timeout(
        const Duration(seconds: 120),
      )) {
        if (chunk is TextResponse) buffer.write(chunk.token);
      }
      return buffer.toString();
    } finally {
      await chat.close();
    }
  }
}
