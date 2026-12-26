import 'dart:typed_data';

/// Normalized `[0.0, 1.0]` crop rectangle applied *after* quarter-turn rotation.
class OcrCropRect {
  const OcrCropRect({
    this.left = 0.0,
    this.top = 0.0,
    this.right = 1.0,
    this.bottom = 1.0,
  });

  static const full = OcrCropRect();

  final double left;
  final double top;
  final double right;
  final double bottom;

  double get width => (right - left).clamp(0.0, 1.0);
  double get height => (bottom - top).clamp(0.0, 1.0);

  bool get isFull =>
      left <= 0.005 && top <= 0.005 && right >= 0.995 && bottom >= 0.995;

  /// Rotates the normalized crop rectangle 90 degrees clockwise.
  OcrCropRect rotatedClockwise() => OcrCropRect(
    left: (1.0 - bottom).clamp(0.0, 1.0),
    top: left.clamp(0.0, 1.0),
    right: (1.0 - top).clamp(0.0, 1.0),
    bottom: right.clamp(0.0, 1.0),
  );

  /// Clamps coordinates to `[0, 1]` and enforces a minimum normalized span.
  OcrCropRect clamped({double minSpan = 0.05}) {
    final l = left.clamp(0.0, 1.0 - minSpan);
    final t = top.clamp(0.0, 1.0 - minSpan);
    final r = right.clamp(l + minSpan, 1.0);
    final b = bottom.clamp(t + minSpan, 1.0);
    return OcrCropRect(left: l, top: t, right: r, bottom: b);
  }

  Map<String, double> toChannelMap() => {
    'left': left,
    'top': top,
    'right': right,
    'bottom': bottom,
  };
}

/// Lossless user-chosen crop & rotation applied before OCR or Vision AI.
/// Order of operations: rotate `quarterTurns` clockwise, then apply `crop`.
class OcrImageTransform {
  const OcrImageTransform({
    this.crop = OcrCropRect.full,
    this.quarterTurns = 0,
  });

  static const identity = OcrImageTransform();

  final OcrCropRect crop;
  final int quarterTurns;

  int get normalizedTurns => ((quarterTurns % 4) + 4) % 4;
  bool get isIdentity => normalizedTurns == 0 && crop.isFull;

  OcrImageTransform rotateClockwise() => OcrImageTransform(
    crop: crop.rotatedClockwise(),
    quarterTurns: (normalizedTurns + 1) % 4,
  );

  OcrImageTransform withCrop(OcrCropRect nextCrop) => OcrImageTransform(
    crop: nextCrop,
    quarterTurns: normalizedTurns,
  );

  Map<String, Object> toChannelMap() => {
    'quarterTurns': normalizedTurns,
    'crop': crop.toChannelMap(),
  };
}

/// Single OCR word token with normalized `[0.0, 1.0]` bounding box coordinates.
class OcrWordBox {
  const OcrWordBox({
    required this.x,
    required this.y,
    required this.w,
    required this.h,
    required this.text,
  });

  final double x;
  final double y;
  final double w;
  final double h;
  final String text;

  double get right => x + w;
  double get bottom => y + h;
  double get centerX => x + w * 0.5;
  double get centerY => y + h * 0.5;

  static OcrWordBox? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final t = raw['t']?.toString().trim() ?? raw['text']?.toString().trim() ?? '';
    if (t.isEmpty) return null;
    final x = _num(raw['x']);
    final y = _num(raw['y']);
    final w = _num(raw['w']);
    final h = _num(raw['h']);
    if (x == null || y == null || w == null || h == null) return null;
    return OcrWordBox(
      x: x.clamp(0.0, 1.0),
      y: y.clamp(0.0, 1.0),
      w: w.clamp(0.0, 1.0),
      h: h.clamp(0.0, 1.0),
      text: t,
    );
  }

  static double? _num(Object? v) => v is num ? v.toDouble() : double.tryParse('$v');
}

/// Output of one native OCR preprocessing pass: flat row lines + 2D word boxes.
class OcrPassDocument {
  const OcrPassDocument({
    required this.rows,
    this.boxes = const [],
  });

  final List<String> rows;
  final List<OcrWordBox> boxes;

  bool get isEmpty => rows.isEmpty && boxes.isEmpty;
  bool get isNotEmpty => !isEmpty;
}

/// Structured result returned by `OfflineOcrService.extractDocument`.
class OcrExtractionResponse {
  const OcrExtractionResponse({
    required this.ok,
    this.passes = const [],
    this.errorCode,
    this.errorMessage,
  });

  final bool ok;
  final List<OcrPassDocument> passes;
  final String? errorCode;
  final String? errorMessage;

  List<List<String>> get rowPasses => [
    for (final p in passes)
      if (p.rows.isNotEmpty) p.rows,
  ];

  /// Returns deduplicated raw text lines from the richest OCR pass for diagnostics.
  List<String> get detectedLines {
    if (passes.isEmpty) return const [];
    final best = passes.reduce((a, b) => a.rows.length >= b.rows.length ? a : b);
    return best.rows;
  }
}

/// Magic-byte MIME detector for timetable images & PDFs (never trusts filename
/// extensions alone on Android `content://` URIs).
class ImageMimeSniffer {
  const ImageMimeSniffer._();

  static String? detect(Uint8List bytes, {String? fileExtension}) {
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 && bytes[1] == 0x50 && bytes[2] == 0x4E && bytes[3] == 0x47) {
      return 'image/png';
    }
    if (bytes.length >= 3 &&
        bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF) {
      return 'image/jpeg';
    }
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 && bytes[1] == 0x49 && bytes[2] == 0x46 && bytes[3] == 0x46 &&
        bytes[8] == 0x57 && bytes[9] == 0x45 && bytes[10] == 0x42 && bytes[11] == 0x50) {
      return 'image/webp';
    }
    if (bytes.length >= 12 &&
        bytes[4] == 0x66 && bytes[5] == 0x74 && bytes[6] == 0x79 && bytes[7] == 0x70) {
      final brand = String.fromCharCodes(bytes.sublist(8, 12)).toLowerCase();
      if (brand == 'heic' || brand == 'heix' || brand == 'hevc' ||
          brand == 'hevx' || brand == 'mif1' || brand == 'msf1') {
        return 'image/heic';
      }
    }
    if (bytes.length >= 5 &&
        bytes[0] == 0x25 && bytes[1] == 0x50 && bytes[2] == 0x44 &&
        bytes[3] == 0x46 && bytes[4] == 0x2D) {
      return 'application/pdf';
    }
    return switch ((fileExtension ?? '').toLowerCase().replaceAll('.', '')) {
      'png' => 'image/png',
      'jpg' || 'jpeg' => 'image/jpeg',
      'webp' => 'image/webp',
      'heic' || 'heif' => 'image/heic',
      'pdf' => 'application/pdf',
      _ => null,
    };
  }

  /// Plain, honest user-facing copy for every canonical OCR error code.
  static String plainErrorMessage(
    String code, {
    required bool isAndroid,
    int detectedLineCount = 0,
  }) => switch (code) {
    'too_large' => 'This image is over 15 MB. Choose a smaller screenshot or crop it before importing.',
    'invalid_input' => 'This file is empty or could not be read. Choose another screenshot.',
    'unsupported_mime' => isAndroid
        ? 'Unsupported file type. Choose a PNG, JPG, WebP, or HEIC timetable image.'
        : 'Only PNG, JPG, and WebP images are supported for offline reading.',
    'decode_failed' => 'Could not open this image. Try taking a fresh screenshot and importing it again.',
    'timeout' => 'Text reading took too long. Crop closer around the weekly grid and try again.',
    'ocr_failed' => 'On-device text reading failed before finishing. Try scanning again or choose another screenshot.',
    'no_text_detected' => 'No readable text was found in this image. Adjust the crop or rotate if the timetable is sideways.',
    'grid_unparsed' => detectedLineCount > 0
        ? 'Read $detectedLineCount ${detectedLineCount == 1 ? 'line' : 'lines'} of text, but could not match a weekly timetable grid. Adjust the crop tightly around the grid or rotate and try again.'
        : 'No timetable rows found in this image. Crop tightly around the weekly grid and try again.',
    _ => 'No timetable rows found in this image. Crop tightly around the weekly grid and try again.',
  };
}
