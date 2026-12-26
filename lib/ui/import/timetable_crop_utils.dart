import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';

import '../../core/ai/edge_ai_service.dart';
import '../../core/ai/ocr_document.dart';
import '../../core/ai/vision_extractor.dart';
import '../../core/models/models.dart';
import '../../platform/offline_ocr.dart';
import '../../state/app_state.dart';

const int _maxTimetableFileBytes = 15 * 1024 * 1024;

/// Picks a timetable screenshot (using Android Photo Picker `FileType.image`
/// for image-only modes) and validates size, bytes, and MIME via magic-byte sniffing.
Future<({Uint8List bytes, String mimeType, String fileName})?> pickValidatedTimetableFile({
  required bool imageOnly,
}) async {
  final picked = await FilePicker.platform.pickFiles(
    type: imageOnly ? FileType.image : FileType.custom,
    allowedExtensions: imageOnly ? null : const ['png', 'jpg', 'jpeg', 'webp', 'pdf'],
    withData: true,
  );
  if (picked == null || picked.files.isEmpty) return null;
  final file = picked.files.first;
  if (file.size > _maxTimetableFileBytes) {
    throw TimetableExtractionException('too_large', VisionExtractor.plainErrorMessage('too_large'));
  }
  final bytes = file.bytes ?? (file.path != null ? await File(file.path!).readAsBytes() : null);
  if (bytes == null || bytes.isEmpty) {
    throw TimetableExtractionException('invalid_input', VisionExtractor.plainErrorMessage('invalid_input'));
  }
  if (bytes.length > _maxTimetableFileBytes) {
    throw TimetableExtractionException('too_large', VisionExtractor.plainErrorMessage('too_large'));
  }
  final mime = ImageMimeSniffer.detect(bytes, fileExtension: file.extension);
  if (mime == null) {
    throw TimetableExtractionException('unsupported_mime', VisionExtractor.plainErrorMessage('unsupported_mime'));
  }
  return (bytes: bytes, mimeType: mime, fileName: file.name);
}

/// Executes timetable OCR / AI extraction using native Android transform or
/// `dart:ui` pre-crop/rotate on Windows and Vision AI backends.
Future<ExtractedTimetableResult> runTimetableExtraction({
  required Uint8List bytes,
  required String mimeType,
  required OcrImageTransform transform,
  required AppState appState,
  required EdgeAiService edgeAi,
  required OfflineOcrService offlineOcr,
  required Future<String?> Function() readGeminiKey,
}) async {
  final useNativeTransform = !kIsWeb && Platform.isAndroid &&
      (appState.aiBackendMode == AiBackendMode.off ||
          appState.aiBackendMode == AiBackendMode.onDeviceEdge);
  final sendBytes = (!useNativeTransform && !transform.isIdentity && mimeType != 'application/pdf')
      ? await cropAndRotateImageBytes(bytes, transform)
      : bytes;
  final sendMime = identical(sendBytes, bytes) ? mimeType : 'image/png';
  final nativeTransform = useNativeTransform ? transform : OcrImageTransform.identity;
  final extractor = VisionExtractor(edgeAi: edgeAi, offlineOcr: offlineOcr);

  if (appState.aiBackendMode == AiBackendMode.off) {
    return extractor.extractOfflineOcrOnly(
      bytes: sendBytes,
      mimeType: sendMime,
      transform: nativeTransform,
      knownCourses: appState.courses,
    );
  }
  return extractor.extractTimetable(
    bytes: sendBytes,
    mimeType: sendMime,
    mode: appState.aiBackendMode,
    geminiApiKey: await readGeminiKey(),
    edgeModelId: appState.edgeAiModelId,
    localBaseUrl: appState.localAiUrl,
    localModel: appState.localAiModel,
    transform: nativeTransform,
    knownCourses: appState.courses,
    prepareEdgeAiImage: (useNativeTransform && (!transform.isIdentity || mimeType == 'image/heic' || mimeType == 'image/heif'))
        ? () async {
            final isHeic = mimeType == 'image/heic' || mimeType == 'image/heif';
            final png = await cropAndRotateImageBytes(bytes, transform, forcePng: isHeic);
            return (bytes: png, mimeType: identical(png, bytes) ? mimeType : 'image/png');
          }
        : null,
  );
}

/// Pure-Flutter (`dart:ui`) rotate-then-crop PNG renderer used for Windows OCR
/// and AI Vision backends (Gemini, LiteRT-LM, Local Server) when the user
/// adjusted crop or rotation. Properly disposes all native `ui.Image` handles.
Future<Uint8List> cropAndRotateImageBytes(
  Uint8List sourceBytes,
  OcrImageTransform transform, {
  bool forcePng = false,
}) async {
  if ((!forcePng && transform.isIdentity) || sourceBytes.isEmpty) return sourceBytes;

  ui.Codec? codec;
  ui.Image? srcImage;
  ui.Image? rotatedImage;
  ui.Image? croppedImage;
  try {
    codec = await ui.instantiateImageCodec(sourceBytes);
    final frame = await codec.getNextFrame();
    srcImage = frame.image;

    final turns = transform.normalizedTurns;
    final srcW = srcImage.width.toDouble();
    final srcH = srcImage.height.toDouble();
    final rotW = (turns % 2 == 1) ? srcH : srcW;
    final rotH = (turns % 2 == 1) ? srcW : srcH;

    // 1. Rotate clockwise by quarterTurns
    ui.Image working = srcImage;
    if (turns != 0) {
      final rotRec = ui.PictureRecorder();
      final rotCanvas = ui.Canvas(rotRec);
      rotCanvas.translate(rotW / 2, rotH / 2);
      rotCanvas.rotate(turns * math.pi / 2);
      rotCanvas.translate(-srcW / 2, -srcH / 2);
      rotCanvas.drawImage(srcImage, ui.Offset.zero, ui.Paint()..filterQuality = ui.FilterQuality.high);
      final rotPic = rotRec.endRecording();
      try {
        rotatedImage = await rotPic.toImage(rotW.round(), rotH.round());
      } finally {
        rotPic.dispose();
      }
      working = rotatedImage;
    }

    // 2. Apply normalized crop rect (enforcing >= 32px guard)
    final c = transform.crop.clamped(minSpan: 0.05);
    final left = (c.left * rotW).round().clamp(0, math.max(0, rotW.round() - 1)).toInt();
    final top = (c.top * rotH).round().clamp(0, math.max(0, rotH.round() - 1)).toInt();
    final right = (c.right * rotW).round().clamp(left + 1, rotW.round()).toInt();
    final bottom = (c.bottom * rotH).round().clamp(top + 1, rotH.round()).toInt();
    final cw = right - left;
    final ch = bottom - top;
    if (cw < 32 || ch < 32) {
      final png = await working.toByteData(format: ui.ImageByteFormat.png);
      return png?.buffer.asUint8List() ?? sourceBytes;
    }

    final cropRec = ui.PictureRecorder();
    final cropCanvas = ui.Canvas(cropRec);
    cropCanvas.drawImageRect(
      working,
      ui.Rect.fromLTWH(left.toDouble(), top.toDouble(), cw.toDouble(), ch.toDouble()),
      ui.Rect.fromLTWH(0, 0, cw.toDouble(), ch.toDouble()),
      ui.Paint()..filterQuality = ui.FilterQuality.high,
    );
    final cropPic = cropRec.endRecording();
    try {
      croppedImage = await cropPic.toImage(cw, ch);
    } finally {
      cropPic.dispose();
    }
    final byteData = await croppedImage.toByteData(format: ui.ImageByteFormat.png);
    return byteData?.buffer.asUint8List() ?? sourceBytes;
  } catch (_) {
    return sourceBytes;
  } finally {
    croppedImage?.dispose();
    rotatedImage?.dispose();
    srcImage?.dispose();
    codec?.dispose();
  }
}
