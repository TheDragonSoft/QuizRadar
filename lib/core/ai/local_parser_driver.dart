import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'vision_extractor.dart';

/// Size/accuracy tier of the fine-tuned QuizRadar offline GGUF parser model.
enum LocalParserTier {
  compact05b('0.5b', 'Compact (0.5B)'),
  balanced15b('1.5b', 'Balanced (1.5B)'),
  pro3b('3b', 'Pro (3B)');

  const LocalParserTier(this.code, this.label);
  final String code;
  final String label;
}

/// Curated GGUF model descriptor for QuizRadar's offline academic event &
/// timetable parser (`ml/event_parser/train_colab_qlora.ipynb`).
class LocalParserModel {
  const LocalParserModel({
    required this.id,
    required this.tier,
    required this.name,
    required this.filename,
    required this.ollamaModelTag,
    required this.sizeLabel,
    required this.ramHint,
    required this.tag,
    required this.summary,
    this.expectedSha256,
    this.downloadUrl,
  });

  final String id;
  final LocalParserTier tier;
  final String name;
  final String filename;
  final String ollamaModelTag;
  final String sizeLabel;
  final String ramHint;
  final String tag;
  final String summary;

  /// Optional lowercase hex SHA-256 checksum verified on download/import.
  final String? expectedSha256;

  /// Optional direct HTTPS URL for one-tap release downloads.
  final String? downloadUrl;
}

/// Current local installation status of a curated GGUF parser tier.
class LocalParserInstallState {
  const LocalParserInstallState({
    required this.model,
    required this.installed,
    required this.active,
    this.localPath,
    this.sizeBytes,
  });

  final LocalParserModel model;
  final bool installed;
  final bool active;
  final String? localPath;
  final int? sizeBytes;
}

/// Exception thrown when a downloaded or imported GGUF fails SHA-256 check.
class ChecksumMismatchException implements Exception {
  const ChecksumMismatchException({
    required this.expected,
    required this.actual,
  });
  final String expected;
  final String actual;
  @override
  String toString() =>
      'File checksum did not match this model tier. '
      'Select the matching .gguf file or re-export it.';
}

/// Abstract runtime & storage bridge so `LocalParserService` can be unit-tested
/// cleanly without disk I/O, network calls, or a live Ollama/`llama-server`.
abstract class LocalParserDriver {
  Future<Map<String, String>> listInstalledFiles();
  Future<String> downloadModel(
    LocalParserModel model, {
    required String downloadUrl,
    void Function(int percent)? onProgress,
    CancelToken? cancelToken,
  });
  Future<String> importLocalFile(LocalParserModel model, String sourcePath);
  Future<void> deleteModel(LocalParserModel model);
  Future<String> generateJson({
    required String systemPrompt,
    required String userPrompt,
    required String baseUrl,
    required String modelName,
  });
}

/// Production driver storing GGUFs under `ApplicationSupport/models/event_parser/`
/// with streaming SHA-256 verification and loopback OpenAI-compatible inference
/// (`llama-server` or Ollama).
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
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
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
        onReceiveProgress: (received, total) {
          if (onProgress != null && total > 0) {
            onProgress(((received * 100) ~/ total).clamp(0, 100));
          }
        },
      );
      await _verifyChecksumIfPresent(partFile, model.expectedSha256);
      final targetFile = File(targetPath);
      if (await targetFile.exists()) await targetFile.delete();
      await partFile.rename(targetPath);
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
      final targetFile = File(targetPath);
      if (await targetFile.exists()) await targetFile.delete();
      await partFile.rename(targetPath);
      return targetPath;
    } catch (_) {
      if (await partFile.exists()) await partFile.delete();
      rethrow;
    }
  }

  @override
  Future<void> deleteModel(LocalParserModel model) async {
    final dir = await _resolveModelsDir();
    final file = File(p.join(dir.path, model.filename));
    if (await file.exists()) await file.delete();
  }

  @override
  Future<String> generateJson({
    required String systemPrompt,
    required String userPrompt,
    required String baseUrl,
    required String modelName,
  }) {
    final next = _inferenceLock.then(
      (_) => _postChatCompletion(
        systemPrompt: systemPrompt,
        userPrompt: userPrompt,
        baseUrl: baseUrl,
        modelName: modelName,
      ),
    );
    _inferenceLock = next.then<void>((_) {}, onError: (_) {});
    return next;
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
