import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';

/// Periodic foreground/tray sync + app-resume catch-up coordinator.
///
/// Disabled by default in `FLUTTER_TEST` so widget tests never leak pending
/// periodic timers; unit tests can pass `enableInTests: true` and an injectable
/// clock.
class BackgroundSyncController with WidgetsBindingObserver {
  BackgroundSyncController({
    required Future<void> Function() onTriggerSync,
    required bool Function() isSyncing,
    required bool Function() hasConnectedSources,
    DateTime Function()? clock,
    bool enableInTests = false,
  }) : _onTriggerSync = onTriggerSync,
       _isSyncing = isSyncing,
       _hasConnectedSources = hasConnectedSources,
       _clock = clock ?? DateTime.now,
       _enableInTests = enableInTests;

  static const List<int> allowedIntervals = [0, 15, 30, 60];
  static const int defaultIntervalMinutes = 30;
  static const Duration minResumeCooldown = Duration(minutes: 2);

  final Future<void> Function() _onTriggerSync;
  final bool Function() _isSyncing;
  final bool Function() _hasConnectedSources;
  final DateTime Function() _clock;
  final bool _enableInTests;

  Timer? _timer;
  int _intervalMinutes = 0;
  DateTime? _lastAttempt;
  bool _observing = false;
  bool _running = false;
  bool _disposed = false;

  bool get _isAllowedRuntime =>
      _enableInTests || !Platform.environment.containsKey('FLUTTER_TEST');

  int get intervalMinutes => _intervalMinutes;

  static int normalizeInterval(int? raw) {
    if (raw == null) return defaultIntervalMinutes;
    return allowedIntervals.contains(raw) ? raw : defaultIntervalMinutes;
  }

  void start({required int intervalMinutes}) {
    if (_disposed || !_isAllowedRuntime) return;
    if (!_observing) {
      WidgetsBinding.instance.addObserver(this);
      _observing = true;
    }
    _lastAttempt ??= _clock();
    updateInterval(intervalMinutes);
  }

  void updateInterval(int minutes) {
    if (_disposed || !_isAllowedRuntime) return;
    final normalized = normalizeInterval(minutes);
    if (_intervalMinutes == normalized &&
        (normalized == 0 ? _timer == null : _timer != null)) {
      return;
    }
    _intervalMinutes = normalized;
    _timer?.cancel();
    _timer = null;

    if (normalized > 0) {
      _timer = Timer.periodic(
        Duration(minutes: normalized),
        (_) => _runIfEligible(),
      );
    }
  }

  /// Marks that a sync just ran (e.g. manual sync) so resume catch-up won't
  /// immediately re-run right after.
  void recordSyncAttempt() {
    _lastAttempt = _clock();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      handleAppResumed();
    }
  }

  /// Exposed for unit testing lifecycle resume catch-up behavior.
  Future<bool> handleAppResumed() async {
    if (_disposed || !_isAllowedRuntime || _intervalMinutes <= 0) return false;
    final now = _clock();
    final threshold = Duration(minutes: _intervalMinutes) < minResumeCooldown
        ? minResumeCooldown
        : Duration(minutes: _intervalMinutes);
    if (_lastAttempt != null && now.difference(_lastAttempt!) < threshold) {
      return false;
    }
    return _runIfEligible();
  }

  Future<bool> _runIfEligible() async {
    if (_disposed || _running || _intervalMinutes <= 0) return false;
    if (!_hasConnectedSources() || _isSyncing()) return false;
    _running = true;
    _lastAttempt = _clock();
    try {
      await _onTriggerSync();
      return true;
    } catch (_) {
      return false;
    } finally {
      _running = false;
    }
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    if (_observing) {
      WidgetsBinding.instance.removeObserver(this);
      _observing = false;
    }
  }
}
