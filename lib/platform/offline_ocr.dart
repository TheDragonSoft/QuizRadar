import 'dart:io';

import 'package:flutter/services.dart';

import 'offline_ocr_windows.dart';

/// Native offline OCR facade supporting:
/// - Windows 10/11 via OS-bundled `Windows.Media.Ocr.OcrEngine` (2-pass WinRT)
/// - Android 11+ via bundled Google ML Kit Latin Text Recognition (`MethodChannel`)
class OfflineOcrService {
  const OfflineOcrService({MethodChannel? androidChannel})
      : _androidChannel = androidChannel;

  static const MethodChannel _defaultAndroidChannel = MethodChannel(
    'com.quizradar.app/ocr',
  );

  final MethodChannel? _androidChannel;

  bool get isSupported =>
      (Platform.isWindows || Platform.isAndroid) &&
      !Platform.environment.containsKey('FLUTTER_TEST');

  String get platformModelLabel => Platform.isAndroid
      ? 'Offline text reader (Android)'
      : 'Offline text reader (Windows)';

  /// Extracts row-grouped text lines from the primary OCR pass.
  Future<List<String>> extractRowLines(
    Uint8List imageBytes, {
    String extension = 'png',
  }) async {
    final passes = await extractMultiPassRowLines(
      imageBytes,
      extension: extension,
    );
    return passes.isEmpty ? const [] : passes.first;
  }

  /// Extracts row-grouped text lines across 1–2 complementary preprocessing
  /// passes in a single native call.
  Future<List<List<String>>> extractMultiPassRowLines(
    Uint8List imageBytes, {
    String extension = 'png',
  }) async {
    if (!isSupported || imageBytes.isEmpty) return const [];
    if (Platform.isWindows) {
      return runWindowsOfflineOcr(imageBytes, extension: extension);
    }
    if (Platform.isAndroid) {
      try {
        final channel = _androidChannel ?? _defaultAndroidChannel;
        final raw = await channel
            .invokeMethod<Object?>('extractMultiPass', {'bytes': imageBytes})
            .timeout(const Duration(seconds: 25));
        return parseOcrPasses(raw);
      } catch (_) {
        return const [];
      }
    }
    return const [];
  }

  /// Normalizes `{ "passes": [[...], [...]] }` or flat `[...]` OCR responses.
  static List<List<String>> parseOcrPasses(Object? raw) {
    if (raw is Map && raw['passes'] is List) {
      final rawPasses = raw['passes'] as List<dynamic>;
      return rawPasses
          .whereType<List<dynamic>>()
          .map(
            (pass) => pass
                .map((e) => e.toString().trim())
                .where((s) => s.isNotEmpty)
                .toList(),
          )
          .where((pass) => pass.isNotEmpty)
          .toList();
    }
    if (raw is List) {
      final rows = raw
          .map((e) => e.toString().trim())
          .where((s) => s.isNotEmpty)
          .toList();
      return rows.isEmpty ? const [] : [rows];
    }
    return const [];
  }
}
