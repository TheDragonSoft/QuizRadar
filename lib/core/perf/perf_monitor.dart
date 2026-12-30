import 'dart:collection';

import 'perf_metrics.dart';

export 'perf_metrics.dart';

/// Bounded, local-only runtime performance monitor for QuizRadar.
///
/// Tracks named operation latencies (`measureSync`, `measureAsync`, `recordUs`),
/// discrete event/IPC/rebuild counters (`increment`), and UI frame timings
/// (`recordFrameTiming`). All storage uses fixed-size ring buffers so memory
/// overhead stays strictly bounded.
class PerfMonitor {
  PerfMonitor({this.maxSamplesPerSpan = 256, this.maxFrameSamples = 512});

  /// Shared application-wide monitor instance.
  static final PerfMonitor instance = PerfMonitor();

  /// Maximum retained duration samples per span name (ring buffer).
  final int maxSamplesPerSpan;

  /// Maximum retained UI frame timing samples (ring buffer).
  final int maxFrameSamples;

  /// When `false`, recording calls short-circuit immediately with near-zero cost.
  bool enabled = true;

  final Map<String, _SpanBucket> _spans = <String, _SpanBucket>{};
  final Map<String, int> _counters = <String, int>{};

  final ListQueue<int> _frameBuildUs = ListQueue<int>();
  final ListQueue<int> _frameRasterUs = ListQueue<int>();
  int _totalFrames = 0;
  int _jankFrames16ms = 0;
  int _severeJankFrames32ms = 0;
  int _sumBuildUs = 0;
  int _sumRasterUs = 0;

  /// Measures a synchronous operation and records its wall-clock microseconds.
  T measureSync<T>(String name, PerfCategory category, T Function() action) {
    if (!enabled) return action();
    final sw = Stopwatch()..start();
    try {
      return action();
    } finally {
      sw.stop();
      recordUs(name, category, sw.elapsedMicroseconds);
    }
  }

  /// Measures an asynchronous operation and records its wall-clock microseconds.
  Future<T> measureAsync<T>(
    String name,
    PerfCategory category,
    Future<T> Function() action,
  ) async {
    if (!enabled) return action();
    final sw = Stopwatch()..start();
    try {
      return await action();
    } finally {
      sw.stop();
      recordUs(name, category, sw.elapsedMicroseconds);
    }
  }

  /// Records a single measured duration in microseconds.
  void recordUs(String name, PerfCategory category, int microseconds) {
    if (!enabled) return;
    final clamped = microseconds < 0 ? 0 : microseconds;
    final bucket = _spans.putIfAbsent(
      name,
      () => _SpanBucket(category: category, capacity: maxSamplesPerSpan),
    );
    bucket.add(clamped);
  }

  /// Increments a named counter (e.g., `db.queries`, `ui.root_rebuilds`).
  void increment(String counterName, [int delta = 1]) {
    if (!enabled || delta == 0) return;
    _counters[counterName] = (_counters[counterName] ?? 0) + delta;
  }

  /// Returns the current integer value of [counterName] (or `0`).
  int counter(String counterName) => _counters[counterName] ?? 0;

  /// Records a single frame's build and raster durations in microseconds.
  void recordFrameTiming({required int buildUs, required int rasterUs}) {
    if (!enabled) return;
    final safeBuild = buildUs < 0 ? 0 : buildUs;
    final safeRaster = rasterUs < 0 ? 0 : rasterUs;
    _totalFrames++;
    _sumBuildUs += safeBuild;
    _sumRasterUs += safeRaster;

    final totalFrameUs = safeBuild + safeRaster;
    if (totalFrameUs > 16667) _jankFrames16ms++;
    if (totalFrameUs > 33333) _severeJankFrames32ms++;

    if (_frameBuildUs.length >= maxFrameSamples) {
      _frameBuildUs.removeFirst();
      _frameRasterUs.removeFirst();
    }
    _frameBuildUs.addLast(safeBuild);
    _frameRasterUs.addLast(safeRaster);
  }

  /// Returns an immutable summary of a specific span if recorded.
  PerfSpanSummary? span(String name) => _spans[name]?.toSummary(name);

  /// Captures an immutable point-in-time snapshot sorted by total time desc.
  PerfSnapshot snapshot({DateTime? nowUtc}) {
    final summaries = <PerfSpanSummary>[
      for (final entry in _spans.entries) entry.value.toSummary(entry.key),
    ]..sort((a, b) => b.totalMs.compareTo(a.totalMs));

    return PerfSnapshot(
      capturedAtIso: (nowUtc ?? DateTime.now().toUtc()).toIso8601String(),
      spans: List.unmodifiable(summaries),
      counters: Map.unmodifiable(Map<String, int>.of(_counters)),
      frames: _buildFrameSummary(),
    );
  }

  /// Clears all recorded spans, counters, and frame timings.
  void reset() {
    _spans.clear();
    _counters.clear();
    _frameBuildUs.clear();
    _frameRasterUs.clear();
    _totalFrames = 0;
    _jankFrames16ms = 0;
    _severeJankFrames32ms = 0;
    _sumBuildUs = 0;
    _sumRasterUs = 0;
  }

  PerfFrameSummary _buildFrameSummary() {
    if (_totalFrames == 0) return const PerfFrameSummary();
    final sortedBuild = _frameBuildUs.toList()..sort();
    final sortedRaster = _frameRasterUs.toList()..sort();
    return PerfFrameSummary(
      totalFrames: _totalFrames,
      jankFrames16ms: _jankFrames16ms,
      severeJankFrames32ms: _severeJankFrames32ms,
      avgBuildMs: (_sumBuildUs / _totalFrames) / 1000.0,
      p95BuildMs: _p95(sortedBuild) / 1000.0,
      avgRasterMs: (_sumRasterUs / _totalFrames) / 1000.0,
      p95RasterMs: _p95(sortedRaster) / 1000.0,
    );
  }

  static int _p95(List<int> sorted) {
    if (sorted.isEmpty) return 0;
    final idx = ((sorted.length - 1) * 0.95).round().clamp(0, sorted.length - 1);
    return sorted[idx];
  }
}

class _SpanBucket {
  _SpanBucket({required this.category, required this.capacity});

  final PerfCategory category;
  final int capacity;
  final ListQueue<int> _samples = ListQueue<int>();
  int _totalCount = 0;
  int _totalUs = 0;
  int _lastUs = 0;

  void add(int us) {
    _totalCount++;
    _totalUs += us;
    _lastUs = us;
    if (_samples.length >= capacity) {
      _samples.removeFirst();
    }
    _samples.addLast(us);
  }

  PerfSpanSummary toSummary(String name) => PerfSpanSummary.fromMicros(
    name: name,
    category: category,
    samplesUs: _samples.toList(growable: false),
    totalCount: _totalCount,
    totalUs: _totalUs,
    lastUs: _lastUs,
  );
}
