import 'dart:convert';
import 'dart:io';

/// Emits structured benchmark metrics when `PERF_BENCH=1` is set so
/// `tool/perf_bench.py` can capture before/after JSON snapshots and compute
/// exact speedup factors across optimization PRs.
class PerfBenchReporter {
  static bool get enabled => Platform.environment['PERF_BENCH'] == '1';

  /// Measures [fn] over [iterations] (after [warmup] unmeasured runs) and
  /// emits a `PERF_METRIC::` JSON line when `PERF_BENCH=1`.
  static double measureSync(
    String id, {
    required String domain,
    required void Function() fn,
    int warmup = 1,
    int iterations = 5,
    String unit = 'ms',
    String? notes,
  }) {
    for (var i = 0; i < warmup; i++) {
      fn();
    }
    final samplesUs = <int>[];
    for (var i = 0; i < iterations; i++) {
      final sw = Stopwatch()..start();
      fn();
      sw.stop();
      samplesUs.add(sw.elapsedMicroseconds);
    }
    samplesUs.sort();
    final medianMs = samplesUs[samplesUs.length ~/ 2] / 1000.0;
    reportValue(id, domain: domain, value: medianMs, unit: unit, notes: notes);
    return medianMs;
  }

  /// Measures an async [fn] over [iterations] (after [warmup] unmeasured runs)
  /// and emits the median duration in milliseconds.
  static Future<double> measureAsync(
    String id, {
    required String domain,
    required Future<void> Function() fn,
    int warmup = 1,
    int iterations = 3,
    String unit = 'ms',
    String? notes,
  }) async {
    for (var i = 0; i < warmup; i++) {
      await fn();
    }
    final samplesUs = <int>[];
    for (var i = 0; i < iterations; i++) {
      final sw = Stopwatch()..start();
      await fn();
      sw.stop();
      samplesUs.add(sw.elapsedMicroseconds);
    }
    samplesUs.sort();
    final medianMs = samplesUs[samplesUs.length ~/ 2] / 1000.0;
    reportValue(id, domain: domain, value: medianMs, unit: unit, notes: notes);
    return medianMs;
  }

  /// Reports an exact numeric metric (latency ms, query count, IPC count,
  /// rebuild count, HTTP RPC count). Lower is always better.
  static void reportValue(
    String id, {
    required String domain,
    required num value,
    required String unit,
    String? notes,
  }) {
    if (!enabled) return;
    final payload = <String, dynamic>{
      'id': id,
      'domain': domain,
      'value': double.parse(value.toDouble().toStringAsFixed(3)),
      'unit': unit,
      if (notes != null) 'notes': notes,
    };
    // ignore: avoid_print
    print('PERF_METRIC::${jsonEncode(payload)}');
  }
}
