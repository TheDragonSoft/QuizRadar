import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

class DesktopIntakeResult {
  const DesktopIntakeResult({
    required this.bytes,
    required this.mimeType,
    required this.fileName,
  });

  final Uint8List bytes;
  final String mimeType;
  final String fileName;
}

/// Pure-Dart desktop image & calendar drop/paste validator (`UC-07.6`).
/// Enforces `<= 15 MB` cap and strict PNG/JPEG/WebP magic-byte verification
/// with zero risky native FFI plugins.
class DesktopIntake {
  static const int maxFileBytes = 15 * 1024 * 1024;
  static const Set<String> imageExtensions = {'.png', '.jpg', '.jpeg', '.webp'};

  /// Validates and reads an image file path pasted or dropped on Desktop.
  static Future<DesktopIntakeResult> readValidatedImageFile(String rawPath) async {
    final cleaned = _unquotePath(rawPath);
    if (cleaned.isEmpty) {
      throw ArgumentError('Paste or choose an image file path (PNG, JPG, or WebP).');
    }
    final file = File(cleaned);
    if (!await file.exists()) {
      throw ArgumentError('Could not find that file on this device.');
    }
    final len = await file.length();
    if (len <= 0) {
      throw ArgumentError('The selected file is empty.');
    }
    if (len > maxFileBytes) {
      throw ArgumentError('Image is larger than 15 MB. Take a smaller screenshot and try again.');
    }
    final bytes = await file.readAsBytes();
    final mime = detectImageMime(bytes, fileName: p.basename(cleaned));
    if (mime == null) {
      throw ArgumentError('Unsupported file type. Drop or paste a PNG, JPG, or WebP timetable image.');
    }
    return DesktopIntakeResult(
      bytes: bytes,
      mimeType: mime,
      fileName: p.basename(cleaned),
    );
  }

  /// Detects image MIME type strictly by PNG/JPEG/WebP magic bytes (never trusts
  /// spoofed filename extensions).
  static String? detectImageMime(Uint8List bytes, {String? fileName}) {
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return 'image/png';
    }
    if (bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      return 'image/jpeg';
    }
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return 'image/webp';
    }
    return null;
  }

  static bool isIcsPath(String rawPath) =>
      p.extension(_unquotePath(rawPath)).toLowerCase() == '.ics';

  static String _unquotePath(String raw) {
    var s = raw.trim();
    if (s.startsWith('file://')) {
      final uri = Uri.tryParse(s);
      if (uri != null) {
        try { s = uri.toFilePath(); } catch (_) {}
      }
    }
    if ((s.startsWith('"') && s.endsWith('"')) ||
        (s.startsWith("'") && s.endsWith("'"))) {
      s = s.substring(1, s.length - 1).trim();
    }
    return s;
  }
}
