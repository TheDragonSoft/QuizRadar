import 'dart:io';

import 'package:flutter/services.dart';

enum SharedImageError {
  tooLarge,
  unsupportedMime,
  readFailed;

  String get userMessage => switch (this) {
        SharedImageError.tooLarge =>
          'Image is too large (max 15 MB). Crop or resize it and try again.',
        SharedImageError.unsupportedMime =>
          'Only PNG, JPG, and WebP images are supported.',
        SharedImageError.readFailed =>
          'Could not read the shared image. Try sharing it again.',
      };
}

class SharedImageEvent {
  const SharedImageEvent.image({
    required Uint8List this.bytes,
    required String this.mimeType,
    required String this.filename,
  }) : error = null;

  const SharedImageEvent.error(SharedImageError this.error)
      : bytes = null,
        mimeType = null,
        filename = null;

  final Uint8List? bytes;
  final String? mimeType;
  final String? filename;
  final SharedImageError? error;

  bool get hasImage => bytes != null && bytes!.isNotEmpty && error == null;

  static SharedImageEvent? fromChannelMap(Object? raw) {
    if (raw is! Map) return null;
    final errCode = raw['error']?.toString();
    if (errCode != null && errCode.isNotEmpty) {
      return SharedImageEvent.error(switch (errCode) {
        'too_large' => SharedImageError.tooLarge,
        'unsupported_mime' => SharedImageError.unsupportedMime,
        _ => SharedImageError.readFailed,
      });
    }
    final bytes = raw['bytes'];
    final mime = raw['mimeType']?.toString().trim() ?? '';
    final name = raw['filename']?.toString().trim() ?? 'shared_timetable.png';
    if (bytes is Uint8List && bytes.isNotEmpty && mime.isNotEmpty) {
      return SharedImageEvent.image(
        bytes: bytes,
        mimeType: mime,
        filename: name.isEmpty ? 'shared_timetable.png' : name,
      );
    }
    return const SharedImageEvent.error(SharedImageError.readFailed);
  }
}

/// Receives Android Share Sheet (`ACTION_SEND` for `image/*`) payloads from
/// `ShareIntentBridge.kt`. Safe no-op on non-Android platforms and in tests.
class AndroidShareService {
  AndroidShareService({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel('com.quizradar.app/share');

  final MethodChannel _channel;
  void Function(SharedImageEvent event)? _onEvent;

  static bool get isSupported =>
      Platform.isAndroid && !Platform.environment.containsKey('FLUTTER_TEST');

  void attach({required void Function(SharedImageEvent event) onEvent}) {
    _onEvent = onEvent;
    if (!isSupported) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onSharedImage') {
        final ev = SharedImageEvent.fromChannelMap(call.arguments);
        if (ev != null) _onEvent?.call(ev);
      }
    });
  }

  Future<void> consumeInitialShare() async {
    if (!isSupported) return;
    try {
      final raw = await _channel.invokeMethod<Object?>('consumeInitialShare');
      final ev = SharedImageEvent.fromChannelMap(raw);
      if (ev != null) _onEvent?.call(ev);
    } catch (_) {}
  }

  void detach() {
    _onEvent = null;
    if (!isSupported) return;
    _channel.setMethodCallHandler(null);
  }
}
