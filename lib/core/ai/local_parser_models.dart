import 'package:dio/dio.dart';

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
  final String? expectedSha256;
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
      'Select the matching .gguf file or re-download it.';
}

/// Abstract runtime & storage bridge so `LocalParserService` can be unit-tested
/// cleanly without disk I/O, network calls, or native llama.cpp libraries.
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
  Future<String> generateJsonFromGguf({
    required String modelPath,
    required String systemPrompt,
    required String userPrompt,
  });
  Future<String> generateJson({
    required String systemPrompt,
    required String userPrompt,
    required String baseUrl,
    required String modelName,
  });
  Future<void> dispose();
}
