import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import '../core/ai/ocr_document.dart';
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
    final passes = await extractMultiPassRowLines(imageBytes, extension: extension);
    return passes.isEmpty ? const [] : passes.first;
  }

  /// Extracts row-grouped text lines across 1–2 complementary preprocessing
  /// passes in a single native call (legacy helper; use [extractDocument] for
  /// 2D bounding boxes and structured error diagnostics).
  Future<List<List<String>>> extractMultiPassRowLines(
    Uint8List imageBytes, {
    String extension = 'png',
  }) async {
    final doc = await extractDocument(imageBytes, extension: extension);
    return doc.rowPasses;
  }

  /// Extracts structured multi-pass OCR documents (row lines + normalized 2D
  /// word bounding boxes + canonical error codes) with optional crop/rotation.
  Future<OcrExtractionResponse> extractDocument(
    Uint8List imageBytes, {
    String extension = 'png',
    OcrImageTransform transform = OcrImageTransform.identity,
  }) async {
    if (imageBytes.isEmpty) {
      return const OcrExtractionResponse(ok: false, errorCode: 'invalid_input');
    }
    if (!isSupported) {
      return const OcrExtractionResponse(ok: false, errorCode: 'ocr_failed');
    }
    if (Platform.isWindows) {
      return runWindowsOfflineOcrDocument(imageBytes, extension: extension);
    }
    if (Platform.isAndroid) {
      try {
        final channel = _androidChannel ?? _defaultAndroidChannel;
        final args = <String, Object>{
          'bytes': imageBytes,
          if (!transform.isIdentity) ...transform.toChannelMap(),
        };
        final raw = await channel
            .invokeMethod<Object?>('extractMultiPass', args)
            .timeout(const Duration(seconds: 35));
        return parseOcrResponse(raw);
      } on TimeoutException {
        return const OcrExtractionResponse(ok: false, errorCode: 'timeout');
      } on PlatformException catch (e) {
        return OcrExtractionResponse(
          ok: false,
          errorCode: e.code.isEmpty ? 'ocr_failed' : e.code,
          errorMessage: e.message,
        );
      } catch (_) {
        return const OcrExtractionResponse(ok: false, errorCode: 'ocr_failed');
      }
    }
    return const OcrExtractionResponse(ok: false, errorCode: 'ocr_failed');
  }

  /// Normalizes structured `{ok, errorCode, passes, boxPasses}` or legacy
  /// `{passes: [...]}` / flat `[...]` OCR payloads into [OcrExtractionResponse].
  static OcrExtractionResponse parseOcrResponse(Object? raw) {
    if (raw is Map) {
      final ok = raw['ok'] is bool ? raw['ok'] as bool : true;
      final errorCode = raw['errorCode']?.toString();
      final errorMessage = raw['errorMessage']?.toString();
      final rowPasses = _parseRowPasses(raw['passes']);
      final boxPasses = _parseBoxPasses(raw['boxPasses']);
      final count = rowPasses.length > boxPasses.length ? rowPasses.length : boxPasses.length;
      final docs = <OcrPassDocument>[
        for (var i = 0; i < count; i++)
          OcrPassDocument(
            rows: i < rowPasses.length ? rowPasses[i] : const [],
            boxes: i < boxPasses.length ? boxPasses[i] : const [],
          ),
      ].where((d) => d.isNotEmpty).toList();
      return OcrExtractionResponse(
        ok: ok,
        passes: docs,
        errorCode: (errorCode == null || errorCode.isEmpty) ? null : errorCode,
        errorMessage: (errorMessage == null || errorMessage.isEmpty) ? null : errorMessage,
      );
    }
    final legacy = parseOcrPasses(raw);
    return OcrExtractionResponse(
      ok: true,
      passes: [for (final rows in legacy) OcrPassDocument(rows: rows)],
    );
  }

  /// Normalizes `{ "passes": [[...], [...]] }` or flat `[...]` OCR responses.
  static List<List<String>> parseOcrPasses(Object? raw) {
    if (raw is Map) return _parseRowPasses(raw['passes']);
    if (raw is List) {
      final rows = raw.map((e) => e.toString().trim()).where((s) => s.isNotEmpty).toList();
      return rows.isEmpty ? const [] : [rows];
    }
    return const [];
  }

  static List<List<String>> _parseRowPasses(Object? rawPasses) {
    if (rawPasses is! List) return const [];
    return rawPasses
        .whereType<List<dynamic>>()
        .map((pass) => pass.map((e) => e.toString().trim()).where((s) => s.isNotEmpty).toList())
        .where((pass) => pass.isNotEmpty)
        .toList();
  }

  static List<List<OcrWordBox>> _parseBoxPasses(Object? rawBoxPasses) {
    if (rawBoxPasses is! List) return const [];
    return rawBoxPasses
        .whereType<List<dynamic>>()
        .map((pass) => pass.map(OcrWordBox.fromMap).whereType<OcrWordBox>().toList())
        .toList();
  }
}
