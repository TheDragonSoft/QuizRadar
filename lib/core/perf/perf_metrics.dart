import 'dart:convert';
import 'dart:math' as math;

/// Logical subsystem buckets for [PerfMonitor] spans.
enum PerfCategory {
  startup('startup'),
  db('db'),
  sync('sync'),
  parse('parse'),
  reconcile('reconcile'),
  plan('plan'),
  ui('ui'),
  platform('platform'),
  backup('backup');

  const PerfCategory(this.wireName);
  final String wireName;
}

/// Aggregated latency distribution for a single instrumented span name.
class PerfSpanSummary {
  const PerfSpanSummary({
    required this.name,
    required this.category,
    required this.count,
    required this.minMs,
    required this.avgMs,
    required this.p50Ms,
    required this.p95Ms,
    required this.maxMs,
    required this.lastMs,
    required this.totalMs,
  });

  final String name;
  final PerfCategory category;
  final int count;
  final double minMs;
  final double avgMs;
  final double p50Ms;
  final double p95Ms;
  final double maxMs;
  final double lastMs;
  final double totalMs;

  static PerfSpanSummary fromMicros({
    required String name,
    required PerfCategory category,
    required List<int> samplesUs,
    required int totalCount,
    required int totalUs,
    required int lastUs,
  }) {
    if (samplesUs.isEmpty) {
      return PerfSpanSummary(
        name: name,
        category: category,
        count: totalCount,
        minMs: 0,
        avgMs: 0,
        p50Ms: 0,
        p95Ms: 0,
        maxMs: 0,
        lastMs: lastUs / 1000.0,
        totalMs: totalUs / 1000.0,
      );
    }
    final sorted = List<int>.of(samplesUs)..sort();
    return PerfSpanSummary(
      name: name,
      category: category,
      count: totalCount,
      minMs: sorted.first / 1000.0,
      avgMs: (totalUs / math.max(1, totalCount)) / 1000.0,
      p50Ms: _percentileUs(sorted, 0.50) / 1000.0,
      p95Ms: _percentileUs(sorted, 0.95) / 1000.0,
      maxMs: sorted.last / 1000.0,
      lastMs: lastUs / 1000.0,
      totalMs: totalUs / 1000.0,
    );
  }

  static int _percentileUs(List<int> sorted, double p) {
    if (sorted.length == 1) return sorted.first;
    final idx = ((sorted.length - 1) * p).round().clamp(0, sorted.length - 1);
    return sorted[idx];
  }

  Map<String, dynamic> toJson() => {
    'name': name,
    'category': category.wireName,
    'count': count,
    'minMs': _round3(minMs),
    'avgMs': _round3(avgMs),
    'p50Ms': _round3(p50Ms),
    'p95Ms': _round3(p95Ms),
    'maxMs': _round3(maxMs),
    'lastMs': _round3(lastMs),
    'totalMs': _round3(totalMs),
  };
}

/// Aggregated UI frame budget summary from `SchedulerBinding` timings.
class PerfFrameSummary {
  const PerfFrameSummary({
    this.totalFrames = 0,
    this.jankFrames16ms = 0,
    this.severeJankFrames32ms = 0,
    this.avgBuildMs = 0,
    this.p95BuildMs = 0,
    this.avgRasterMs = 0,
    this.p95RasterMs = 0,
  });

  final int totalFrames;
  final int jankFrames16ms;
  final int severeJankFrames32ms;
  final double avgBuildMs;
  final double p95BuildMs;
  final double avgRasterMs;
  final double p95RasterMs;

  double get jankPercent =>
      totalFrames == 0 ? 0.0 : (jankFrames16ms * 100.0) / totalFrames;

  Map<String, dynamic> toJson() => {
    'totalFrames': totalFrames,
    'jankFrames16ms': jankFrames16ms,
    'severeJankFrames32ms': severeJankFrames32ms,
    'jankPercent': _round3(jankPercent),
    'avgBuildMs': _round3(avgBuildMs),
    'p95BuildMs': _round3(p95BuildMs),
    'avgRasterMs': _round3(avgRasterMs),
    'p95RasterMs': _round3(p95RasterMs),
  };
}

/// Immutable point-in-time export of [PerfMonitor] state.
/// Strictly local-only and never stores user tokens, emails, or PII.
class PerfSnapshot {
  const PerfSnapshot({
    required this.capturedAtIso,
    required this.spans,
    required this.counters,
    required this.frames,
  });

  final String capturedAtIso;
  final List<PerfSpanSummary> spans;
  final Map<String, int> counters;
  final PerfFrameSummary frames;

  bool get isEmpty =>
      spans.isEmpty && counters.isEmpty && frames.totalFrames == 0;

  Map<String, dynamic> toJson() => {
    'capturedAtIso': capturedAtIso,
    'frames': frames.toJson(),
    'counters': counters,
    'spans': [for (final s in spans) s.toJson()],
  };

  String toPrettyJson() => const JsonEncoder.withIndent('  ').convert(toJson());

  String toMarkdownTable() {
    final buf = StringBuffer()
      ..writeln('| Span | Category | Count | Avg (ms) | P95 (ms) | Max (ms) |')
      ..writeln('|---|---|---:|---:|---:|---:|');
    for (final s in spans) {
      buf.writeln(
        '| `${s.name}` | ${s.category.wireName} | ${s.count} | '
        '${s.avgMs.toStringAsFixed(2)} | ${s.p95Ms.toStringAsFixed(2)} | '
        '${s.maxMs.toStringAsFixed(2)} |',
      );
    }
    if (counters.isNotEmpty) {
      buf
        ..writeln()
        ..writeln('| Counter | Value |')
        ..writeln('|---|---:|');
      final keys = counters.keys.toList()..sort();
      for (final k in keys) {
        buf.writeln('| `$k` | ${counters[k]} |');
      }
    }
    return buf.toString();
  }
}

double _round3(double v) => (v * 1000).round() / 1000.0;
