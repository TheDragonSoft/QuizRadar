import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/perf/perf_frame_observer.dart';
import '../../core/perf/perf_monitor.dart';
import '../../theme/tokens.dart';

/// Collapsible local-only performance telemetry readout in Settings diagnostics.
/// Shows measured latency spans, counters, and optional frame timings without
/// ever storing or exporting user tokens, emails, or PII.
class SettingsPerfMonitorCard extends StatefulWidget {
  const SettingsPerfMonitorCard({
    super.key,
    this.onStatus,
    this.monitor,
    this.frameObserver,
  });

  final ValueChanged<String>? onStatus;
  final PerfMonitor? monitor;
  final PerfFrameObserver? frameObserver;

  @override
  State<SettingsPerfMonitorCard> createState() =>
      _SettingsPerfMonitorCardState();
}

class _SettingsPerfMonitorCardState extends State<SettingsPerfMonitorCard> {
  bool _expanded = false;
  late PerfSnapshot _snapshot;

  PerfMonitor get _monitor => widget.monitor ?? PerfMonitor.instance;
  PerfFrameObserver get _observer =>
      widget.frameObserver ?? PerfFrameObserver.instance;

  @override
  void initState() {
    super.initState();
    _snapshot = _monitor.snapshot();
  }

  void _refresh() {
    if (!mounted) return;
    setState(() => _snapshot = _monitor.snapshot());
  }

  void _reset() {
    _monitor.reset();
    _refresh();
    widget.onStatus?.call('Performance telemetry cleared.');
  }

  void _toggleFrameCapture(bool enabled) {
    if (enabled) {
      _observer.start();
    } else {
      _observer.stop();
    }
    _refresh();
  }

  Future<void> _copyJson() async {
    final snap = _monitor.snapshot();
    setState(() => _snapshot = snap);
    await Clipboard.setData(ClipboardData(text: snap.toPrettyJson()));
    widget.onStatus?.call('Copied performance snapshot JSON to clipboard.');
  }

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final topSpans = _snapshot.spans.take(12).toList();
    final counterEntries = _snapshot.counters.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    final frames = _snapshot.frames;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              button: true,
              expanded: _expanded,
              child: InkWell(
                onTap: () {
                  setState(() {
                    _expanded = !_expanded;
                    if (_expanded) _snapshot = _monitor.snapshot();
                  });
                },
                borderRadius: ObservatoryRadius.chip,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Performance monitor',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Local-only timings, counters, and optional frame telemetry.',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Icon(
                        _expanded
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                        size: 20,
                        color: c.inkMuted,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (_expanded) ...[
              const SizedBox(height: 12),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Capture UI frame timings'),
                subtitle: Text(
                  frames.totalFrames == 0
                      ? 'Measures build and raster durations per frame.'
                      : '${frames.totalFrames} frames · '
                            '${frames.jankFrames16ms} >16ms '
                            '(${frames.jankPercent.toStringAsFixed(1)}%) · '
                            'p95 build ${frames.p95BuildMs.toStringAsFixed(1)}ms',
                  style: ObservatoryType.mono(context, size: 11),
                ),
                value: _observer.isAttached,
                onChanged: _toggleFrameCapture,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: _refresh,
                    icon: const Icon(Icons.refresh_rounded, size: 16),
                    label: const Text('Refresh'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _copyJson,
                    icon: const Icon(Icons.copy_rounded, size: 16),
                    label: const Text('Copy JSON'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _reset,
                    icon: const Icon(Icons.delete_outline_rounded, size: 16),
                    label: const Text('Reset'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (topSpans.isEmpty && counterEntries.isEmpty)
                Text(
                  'No timings recorded yet — use the app or run a sync, then tap Refresh.',
                  style: TextStyle(fontSize: 12.5, color: c.inkMuted),
                )
              else ...[
                if (topSpans.isNotEmpty) ...[
                  Text(
                    'Recorded spans (top ${topSpans.length})',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: c.ink,
                    ),
                  ),
                  const SizedBox(height: 6),
                  for (final s in topSpans)
                    Container(
                      margin: const EdgeInsets.only(bottom: 6),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: c.surfaceElevated,
                        borderRadius: ObservatoryRadius.chip,
                        border: Border.all(color: c.hairline),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              s.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: ObservatoryType.mono(context, size: 11.5),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'n=${s.count} · avg ${s.avgMs.toStringAsFixed(1)}ms · '
                            'p95 ${s.p95Ms.toStringAsFixed(1)}ms',
                            style: ObservatoryType.mono(
                              context,
                              size: 11,
                              color: c.inkMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
                if (counterEntries.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Counters',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: c.ink,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final e in counterEntries)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: c.surfaceElevated,
                            borderRadius: ObservatoryRadius.chip,
                            border: Border.all(color: c.hairline),
                          ),
                          child: Text(
                            '${e.key}: ${e.value}',
                            style: ObservatoryType.mono(context, size: 11),
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ],
          ],
        ),
      ),
    );
  }
}
