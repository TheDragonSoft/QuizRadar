import 'dart:io';

import 'package:flutter/services.dart';
import 'package:quizradar/core/perf/perf_monitor.dart';

enum TrayVisualState { idle, syncing, attention }

/// Dart bridge to the native Win32 `Shell_NotifyIconW` tray controller (`UC-10.3`).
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
  (bool, bool, TrayVisualState, String)? _lastSentConfig;

  bool get isSupported =>
      _enabledOverride ??
      (Platform.isWindows && !Platform.environment.containsKey('FLUTTER_TEST'));

  static TrayVisualState resolveState({
    required bool isSyncing,
    required int unseenChangeCount,
    int conflictedCount = 0,
    bool authExpired = false,
  }) {
    if (isSyncing) return TrayVisualState.syncing;
    if (unseenChangeCount > 0 || conflictedCount > 0 || authExpired) {
      return TrayVisualState.attention;
    }
    return TrayVisualState.idle;
  }

  /// Builds a privacy-safe tray tooltip — never includes grades, email
  /// subjects, tokens, or fabricated timestamps. Backwards-compatible when
  /// [nextUpSummary] is omitted.
  static String formatTooltip({
    required bool isSyncing,
    required int unseenChangeCount,
    String? nextUpSummary,
  }) {
    if (isSyncing) return 'QuizRadar: Syncing…';
    if (unseenChangeCount > 0) {
      final word = unseenChangeCount == 1 ? 'update' : 'updates';
      return 'QuizRadar: $unseenChangeCount unseen $word';
    }
    if (nextUpSummary != null && nextUpSummary.trim().isNotEmpty) {
      return 'QuizRadar · $nextUpSummary';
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

  void detach() {
    _onSyncRequested = null;
  }

  Future<void> configure({
    required bool minimizeToTray,
    required bool isSyncing,
    required int unseenChangeCount,
    int conflictedCount = 0,
    bool authExpired = false,
    String? nextUpSummary,
  }) async {
    if (!isSupported) return;
    final visualState = resolveState(
      isSyncing: isSyncing,
      unseenChangeCount: unseenChangeCount,
      conflictedCount: conflictedCount,
      authExpired: authExpired,
    );
    final tooltip = formatTooltip(
      isSyncing: isSyncing,
      unseenChangeCount: unseenChangeCount,
      nextUpSummary: nextUpSummary,
    );
    final payload = (minimizeToTray, isSyncing, visualState, tooltip);
    if (_lastSentConfig == payload) {
      PerfMonitor.instance.increment('platform.tray_configure_skipped');
      return;
    }
    _lastSentConfig = payload;
    PerfMonitor.instance.increment('platform.tray_configure_ipcs');
    try {
      await _channel.invokeMethod<void>('configure', {
        'minimizeToTray': minimizeToTray,
        'isSyncing': isSyncing,
        'trayState': visualState.name,
        'tooltip': tooltip,
      });
    } catch (_) {
      _lastSentConfig = null;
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
    _lastSentConfig = null;
    if (_initialized) {
      _channel.setMethodCallHandler(null);
      _initialized = false;
    }
  }
}
