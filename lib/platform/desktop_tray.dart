import 'dart:io';

import 'package:flutter/services.dart';

/// Dart bridge to the native Win32 `Shell_NotifyIconW` tray controller.
///
/// No-op on non-Windows platforms and inside `FLUTTER_TEST` (unless
/// `enabledOverride: true` is supplied by unit tests).
class DesktopTrayService {
  DesktopTrayService({
    MethodChannel? channel,
    bool? enabledOverride,
  }) : _channel = channel ?? const MethodChannel('com.quizradar.app/tray'),
       _enabledOverride = enabledOverride;

  final MethodChannel _channel;
  final bool? _enabledOverride;
  VoidCallback? _onSyncRequested;
  bool _initialized = false;

  bool get isSupported =>
      _enabledOverride ??
      (Platform.isWindows && !Platform.environment.containsKey('FLUTTER_TEST'));

  /// Builds a privacy-safe tray tooltip — never includes grades, email
  /// subjects, tokens, or fabricated timestamps.
  static String formatTooltip({
    required bool isSyncing,
    required int unseenChangeCount,
  }) {
    if (isSyncing) return 'QuizRadar: Syncing…';
    if (unseenChangeCount > 0) {
      final word = unseenChangeCount == 1 ? 'update' : 'updates';
      return 'QuizRadar: $unseenChangeCount unseen $word';
    }
    return 'QuizRadar';
  }

  void attach({required VoidCallback onSyncRequested}) {
    _onSyncRequested = onSyncRequested;
    if (!isSupported || _initialized) return;
    _initialized = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onSyncRequested') {
        _onSyncRequested?.call();
      }
    });
  }

  /// Detaches the UI callback without tearing down the singleton service.
  void detach() {
    _onSyncRequested = null;
  }

  Future<void> configure({
    required bool minimizeToTray,
    required bool isSyncing,
    required int unseenChangeCount,
  }) async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<void>('configure', {
        'minimizeToTray': minimizeToTray,
        'isSyncing': isSyncing,
        'tooltip': formatTooltip(
          isSyncing: isSyncing,
          unseenChangeCount: unseenChangeCount,
        ),
      });
    } catch (_) {
      // Best-effort: never disrupt app state if native tray isn't attached.
    }
  }

  Future<void> showWindow() async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<void>('showWindow');
    } catch (_) {}
  }

  Future<void> quit() async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<void>('quit');
    } catch (_) {}
  }

  void dispose() {
    _onSyncRequested = null;
    if (_initialized) {
      _channel.setMethodCallHandler(null);
      _initialized = false;
    }
  }
}
