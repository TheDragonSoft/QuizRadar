import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:llamadart/llamadart.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'local_parser_models.dart';
import 'vision_extractor.dart';

export 'local_parser_models.dart';

/// Production driver storing GGUFs under `ApplicationSupport/models/event_parser/`
/// with streaming SHA-256 verification, serialized in-process on-device
/// `llama.cpp` inference (`llamadart`), and optional loopback OpenAI fallback.
class LiveLocalParserDriver implements LocalParserDriver {
  LiveLocalParserDriver({
    Dio? dio,
    Future<Directory> Function()? modelsDirProvider,
  }) : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 20),
                receiveTimeout: const Duration(seconds: 120),
              ),
            ),
       _modelsDirProvider = modelsDirProvider;

  final Dio _dio;
  final Future<Directory> Function()? _modelsDirProvider;
  Future<void> _inferenceLock = Future<void>.value();
  LlamaEngine? _engine;
  String? _loadedModelPath;

  Future<Directory> _resolveModelsDir() async {
    final dir = _modelsDirProvider != null
        ? await _modelsDirProvider()
        : Directory(
            p.join(
              (await getApplicationSupportDirectory()).path,
              'models',
              'event_parser',
            ),
          );
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<void> _disposeEngineUnlocked() async {
    final engine = _engine;
    _engine = null;
    _loadedModelPath = null;
    if (engine != null) {
      try {
        await engine.dispose();
      } catch (_) {}
    }
  }

  Future<void> _unloadIfMatchesUnlocked(String path) async {
    if (_loadedModelPath != path) return;
    await _disposeEngineUnlocked();
  }

  @override
  Future<Map<String, String>> listInstalledFiles() async {
    final dir = await _resolveModelsDir();
    final found = <String, String>{};
    await for (final entity in dir.list()) {
      if (entity is File && entity.path.toLowerCase().endsWith('.gguf')) {
        found[p.basename(entity.path)] = entity.path;
      }
    }
    return found;
  }

  @override
  Future<String> downloadModel(
    LocalParserModel model, {
    required String downloadUrl,
    void Function(int percent)? onProgress,
    CancelToken? cancelToken,
  }) async {
    final uri = Uri.tryParse(downloadUrl.trim());
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      throw ArgumentError('Model download URL must use HTTPS without credentials.');
    }
    final dir = await _resolveModelsDir();
    final targetPath = p.join(dir.path, model.filename);
    final partPath = '$targetPath.part';
    final partFile = File(partPath);
    if (await partFile.exists()) await partFile.delete();

    try {
      await _dio.download(
        uri.toString(),
        partPath,
        cancelToken: cancelToken,
        options: Options(
          receiveTimeout: const Duration(minutes: 30),
          followRedirects: true,
        ),
        onReceiveProgress: (received, total) {
          if (onProgress != null && total > 0) {
            onProgress(((received * 100) ~/ total).clamp(0, 100));
          }
        },
      );
      await _verifyChecksumIfPresent(partFile, model.expectedSha256);
      await _runSerialized(() async {
        await _unloadIfMatchesUnlocked(targetPath);
        await partFile.rename(targetPath);
      });
      return targetPath;
    } catch (_) {
      if (await partFile.exists()) await partFile.delete();
      rethrow;
    }
  }

  @override
  Future<String> importLocalFile(
    LocalParserModel model,
    String sourcePath,
  ) async {
    final src = File(sourcePath.trim());
    if (!await src.exists()) {
      throw ArgumentError('Selected GGUF file does not exist.');
    }
    if (!src.path.toLowerCase().endsWith('.gguf')) {
      throw ArgumentError('Select a quantized .gguf model file.');
    }
    await _verifyChecksumIfPresent(src, model.expectedSha256);
    final dir = await _resolveModelsDir();
    final targetPath = p.join(dir.path, model.filename);
    final partPath = '$targetPath.part';
    final partFile = File(partPath);
    try {
      await src.copy(partPath);
      await _runSerialized(() async {
        await _unloadIfMatchesUnlocked(targetPath);
        await partFile.rename(targetPath);
      });
      return targetPath;
    } catch (_) {
      if (await partFile.exists()) await partFile.delete();
      rethrow;
    }
  }

  @override
  Future<void> deleteModel(LocalParserModel model) async {
    final dir = await _resolveModelsDir();
    final targetPath = p.join(dir.path, model.filename);
    await _runSerialized(() async {
      await _unloadIfMatchesUnlocked(targetPath);
      final file = File(targetPath);
      if (await file.exists()) await file.delete();
    });
  }

  @override
  Future<String> generateJsonFromGguf({
    required String modelPath,
    required String systemPrompt,
    required String userPrompt,
  }) => _runSerialized(
    () => _runOnDeviceLlama(
      modelPath: modelPath,
      systemPrompt: systemPrompt,
      userPrompt: userPrompt,
    ),
  );

  @override
  Future<String> generateJson({
    required String systemPrompt,
    required String userPrompt,
    required String baseUrl,
    required String modelName,
  }) => _runSerialized(
    () => _postChatCompletion(
      systemPrompt: systemPrompt,
      userPrompt: userPrompt,
      baseUrl: baseUrl,
      modelName: modelName,
    ),
  );

  @override
  Future<void> dispose() => _runSerialized(_disposeEngineUnlocked);

  Future<T> _runSerialized<T>(Future<T> Function() action) {
    final next = _inferenceLock.then((_) => action());
    _inferenceLock = next.then<void>((_) {}, onError: (_) {});
    return next;
  }

  Future<String> _runOnDeviceLlama({
    required String modelPath,
    required String systemPrompt,
    required String userPrompt,
  }) async {
    if (!await File(modelPath).exists()) {
      throw StateError('Local GGUF model file not found at $modelPath.');
    }
    if (_engine == null || _loadedModelPath != modelPath) {
      await _disposeEngineUnlocked();
      _engine = await LlamaEngine.load(
        LlamaModel(ModelSource.path(modelPath)),
        params: const ModelParams(
          contextSize: 2048,
          device: ComputeDevice.auto,
        ),
      );
      _loadedModelPath = modelPath;
    }
    try {
      final raw = await _engine!
          .create(
            [
              LlamaChatMessage.fromText(
                role: LlamaChatRole.system,
                text: systemPrompt,
              ),
              LlamaChatMessage.fromText(
                role: LlamaChatRole.user,
                text: userPrompt,
              ),
            ],
            params: const GenerationParams(temp: 0.0, maxTokens: 1024),
          )
          .text()
          .timeout(const Duration(seconds: 120));
      return raw.trim().isEmpty ? '{}' : raw;
    } on TimeoutException {
      _engine?.cancelGeneration();
      await _disposeEngineUnlocked();
      rethrow;
    }
  }

  Future<String> _postChatCompletion({
    required String systemPrompt,
    required String userPrompt,
    required String baseUrl,
    required String modelName,
  }) async {
    final cleanBase = VisionExtractor.validateLocalEndpoint(baseUrl);
    final res = await _dio.post<Map<String, dynamic>>(
      '$cleanBase/chat/completions',
      data: {
        'model': modelName,
        'temperature': 0.0,
        'max_tokens': 1024,
        'messages': [
          {'role': 'system', 'content': systemPrompt},
          {'role': 'user', 'content': userPrompt},
        ],
      },
    );
    final choices = res.data?['choices'] as List<dynamic>? ?? const [];
    if (choices.isEmpty) {
      throw const FormatException('Local parser server returned no choices.');
    }
    final msg = (choices.first as Map)['message'] as Map?;
    return msg?['content']?.toString() ?? '{}';
  }

  static Future<void> _verifyChecksumIfPresent(
    File file,
    String? expectedSha256,
  ) async {
    final cleanExpected = expectedSha256?.trim().toLowerCase();
    if (cleanExpected == null || cleanExpected.isEmpty) return;
    final digest = await sha256.bind(file.openRead()).first;
    final actual = digest.toString().toLowerCase();
    if (actual != cleanExpected) {
      throw ChecksumMismatchException(expected: cleanExpected, actual: actual);
    }
  }
}
