import 'package:flutter/scheduler.dart';

import 'perf_monitor.dart';

/// Attaches to Flutter's [SchedulerBinding] frame timings callback to feed
/// live build & raster durations into [PerfMonitor] with zero overhead when stopped.
class PerfFrameObserver {
  PerfFrameObserver({PerfMonitor? monitor})
    : _monitor = monitor ?? PerfMonitor.instance;

  static final PerfFrameObserver instance = PerfFrameObserver();

  final PerfMonitor _monitor;
  bool _attached = false;

  bool get isAttached => _attached;

  /// Begins forwarding `FrameTiming` reports into [_monitor]. Idempotent.
  void start() {
    if (_attached) return;
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
    _attached = true;
  }

  /// Stops forwarding `FrameTiming` reports. Idempotent.
  void stop() {
    if (!_attached) return;
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
    _attached = false;
  }

  void _onTimings(List<FrameTiming> timings) {
    for (final timing in timings) {
      _monitor.recordFrameTiming(
        buildUs: timing.buildDuration.inMicroseconds,
        rasterUs: timing.rasterDuration.inMicroseconds,
      );
    }
  }
}
