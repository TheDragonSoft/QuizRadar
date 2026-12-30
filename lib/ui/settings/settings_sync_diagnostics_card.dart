import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../shared/busy_label.dart';

/// Sync Health Diagnostics & per-source single-flight Retry card (`UC-10.2`).
class SettingsSyncDiagnosticsCard extends ConsumerStatefulWidget {
  const SettingsSyncDiagnosticsCard({super.key, required this.onStatus});
  final ValueChanged<String> onStatus;

  @override
  ConsumerState<SettingsSyncDiagnosticsCard> createState() =>
      _SettingsSyncDiagnosticsCardState();
}

class _SettingsSyncDiagnosticsCardState
    extends ConsumerState<SettingsSyncDiagnosticsCard> {
  bool _showRuns = false;

  SyncRun? _latestFor(List<SyncRun> runs, String source) {
    for (final r in runs) {
      if (r.source == source) return r;
    }
    return null;
  }

  static String _sourceLabel(String src) => switch (src.toLowerCase()) {
    'moodle' => 'Moodle',
    'gmail' => 'Gmail',
    'ics' => 'Calendar feeds',
    _ => src,
  };

  static String _statusLabel(SyncRunStatus? s) => switch (s) {
    SyncRunStatus.succeeded => 'Healthy',
    SyncRunStatus.partialSuccess => 'Partial',
    SyncRunStatus.skippedOffline => 'Offline',
    SyncRunStatus.failedTransient => 'Transient error',
    SyncRunStatus.authExpired => 'Auth expired',
    SyncRunStatus.running => 'Running',
    SyncRunStatus.queued => 'Queued',
    SyncRunStatus.idle || null => 'Ready',
  };

  static String _itemsLabel(int count) => '$count ${count == 1 ? 'item' : 'items'}';

  static String _durationLabel(SyncRun? run) {
    if (run == null || run.finishedAtIso == null) return kUnknownDisplay;
    final start = DateTime.tryParse(run.startedAtIso);
    final end = DateTime.tryParse(run.finishedAtIso!);
    if (start == null || end == null) return kUnknownDisplay;
    final ms = end.difference(start).inMilliseconds;
    if (ms < 0) return kUnknownDisplay;
    return ms < 1000 ? '${ms}ms' : '${(ms / 1000).toStringAsFixed(1)}s';
  }

  static String _timeLabel(String? iso) {
    if (iso == null || iso.length < 16) return kUnknownDisplay;
    return '${iso.substring(0, 10)} ${iso.substring(11, 16)} UTC';
  }

  Future<void> _retrySource(String source, String label) async {
    await ref.read(syncNotifierProvider.notifier).syncSingleSource(source);
    if (!mounted) return;
    final latest = _latestFor(ref.read(syncNotifierProvider).valueOrNull?.recentRuns ?? const [], source);
    final msg = switch (latest?.status) {
      SyncRunStatus.succeeded => '$label synced cleanly.',
      SyncRunStatus.partialSuccess => '$label synced with a server note — see Recent sync runs.',
      SyncRunStatus.skippedOffline => '$label skipped — device is offline.',
      SyncRunStatus.authExpired => '$label needs reconnection.',
      _ => '$label sync failed — see Recent sync runs.',
    };
    widget.onStatus(msg);
  }

  @override
  Widget build(BuildContext context) {
    final syncState = ref.watch(syncNotifierProvider).valueOrNull ?? const SyncState();
    final (moodleConnected, gmailConnected) = ref.watch(authNotifierProvider.select(
      (a) => (a.valueOrNull?.moodleConnected ?? false, a.valueOrNull?.gmailConnected ?? false),
    ));
    final icsConnected = ref.watch(settingsNotifierProvider.select(
      (s) => s.valueOrNull?.icsSubscriptions.any((sub) => sub.enabled) ?? false,
    ));
    final isReadOnly = ref.watch(semesterNotifierProvider.select((s) => s.valueOrNull?.isViewingArchived ?? false));
    final c = context.obs;
    final isCompact = MediaQuery.sizeOf(context).width < 600;
    final runs = syncState.recentRuns;
    final recent15 = runs.take(15).toList();
    bool isBusy(String id) =>
        syncState.activeSyncSource == id || syncState.isSourceSyncing(id) || syncState.isSourceQueued(id);

    final sources = [
      (id: 'moodle', label: 'Moodle', connected: moodleConnected, authExpired: syncState.moodleAuthExpired, latest: _latestFor(runs, 'moodle')),
      (id: 'gmail', label: 'Gmail', connected: gmailConnected, authExpired: syncState.gmailAuthExpired, latest: _latestFor(runs, 'gmail')),
      (id: 'ics', label: 'Calendar feeds (.ics)', connected: icsConnected, authExpired: false, latest: _latestFor(runs, 'ics')),
    ];

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Sync diagnostics', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 2),
                Text('Connection status, sync speed, and recent run history.', style: Theme.of(context).textTheme.bodySmall),
              ])),
              const SizedBox(width: 8),
              FilledButton.tonalIcon(
                style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
                onPressed: (syncState.isSyncing || isReadOnly) ? null : () => ref.read(syncNotifierProvider.notifier).syncAllSources(),
                icon: syncState.activeSyncSource == 'all' ? const ObservatorySpinner(size: 14) : const Icon(Icons.sync_rounded, size: 16),
                label: const Text('Sync all now'),
              ),
            ]),
            const SizedBox(height: 14),
            for (final src in sources)
              _SourceHealthRow(
                label: src.label, connected: src.connected, authExpired: src.authExpired,
                latest: src.latest, durationText: _durationLabel(src.latest),
                lastSyncText: _timeLabel(src.latest?.startedAtIso),
                statusText: _statusLabel(src.latest?.status),
                itemsText: src.latest == null ? '' : _itemsLabel(src.latest!.itemsFetched),
                isRetrying: isBusy(src.id),
                disableRetry: isBusy(src.id) || !src.connected || isReadOnly,
                onRetry: () => _retrySource(src.id, src.label),
              ),
            const SizedBox(height: 4),
            Semantics(
              button: true,
              expanded: _showRuns,
              child: InkWell(
                onTap: () => setState(() => _showRuns = !_showRuns),
                borderRadius: ObservatoryRadius.chip,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Recent sync runs (last ${recent15.length})',
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.ink),
                        ),
                      ),
                      Icon(_showRuns ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 18, color: c.inkMuted),
                    ],
                  ),
                ),
              ),
            ),
            if (_showRuns) ...[
              const SizedBox(height: 6),
              if (recent15.isEmpty)
                Text('No sync runs yet.', style: TextStyle(fontSize: 12.5, color: c.inkMuted))
              else
                for (final r in recent15)
                  _SyncRunRow(
                    sourceLabel: _sourceLabel(r.source),
                    statusLabel: _statusLabel(r.status),
                    itemsLabel: _itemsLabel(r.itemsFetched),
                    errorText: SyncRun.sanitizeErrorMessage(r.errorMessage),
                    isPartial: r.status == SyncRunStatus.partialSuccess,
                    compact: isCompact,
                    timeText: _timeLabel(r.startedAtIso),
                    durationText: _durationLabel(r),
                  ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SourceHealthRow extends StatelessWidget {
  const _SourceHealthRow({
    required this.label, required this.connected, required this.authExpired,
    required this.latest, required this.durationText, required this.lastSyncText,
    required this.statusText, required this.itemsText,
    required this.isRetrying, required this.disableRetry, required this.onRetry,
  });

  final String label, durationText, lastSyncText, statusText, itemsText;
  final bool connected, authExpired, isRetrying, disableRetry;
  final SyncRun? latest;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final (badgeText, icon, color) = !connected
        ? ('Not connected', Icons.link_off_rounded, c.inkMuted)
        : authExpired || latest?.status == SyncRunStatus.authExpired
            ? ('Auth expired', Icons.lock_clock_outlined, c.critical)
            : switch (latest?.status) {
                SyncRunStatus.succeeded => (statusText, Icons.check_circle_outline, c.calm),
                SyncRunStatus.partialSuccess => (statusText, Icons.warning_amber_rounded, c.high),
                SyncRunStatus.skippedOffline => (statusText, Icons.cloud_off_outlined, c.inkMuted),
                SyncRunStatus.failedTransient => (statusText, Icons.error_outline_rounded, c.high),
                _ => (statusText, Icons.schedule_rounded, c.accent),
              };

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
      decoration: BoxDecoration(color: c.surfaceElevated, borderRadius: ObservatoryRadius.chip, border: Border.all(color: c.hairline)),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(label, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: c.ink)),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(color: color.withValues(alpha: 0.14), borderRadius: ObservatoryRadius.pill),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(icon, size: 12, color: color),
                        const SizedBox(width: 4),
                        Text(badgeText, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: color)),
                      ]),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  latest == null ? 'Last sync: $kUnknownDisplay' : '$lastSyncText · $durationText · $itemsText',
                  style: ObservatoryType.mono(context, size: 11),
                ),
              ],
            ),
          ),
          Semantics(
            label: 'Retry $label sync', button: true,
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(minimumSize: const Size(64, 44)),
              onPressed: disableRetry ? null : onRetry,
              child: isRetrying ? const ObservatorySpinner(size: 14) : const Text('Retry'),
            ),
          ),
        ],
      ),
    );
  }
}

class _SyncRunRow extends StatelessWidget {
  const _SyncRunRow({
    required this.sourceLabel, required this.statusLabel, required this.itemsLabel,
    required this.compact, required this.timeText, required this.durationText,
    this.errorText, this.isPartial = false,
  });

  final String sourceLabel, statusLabel, itemsLabel, timeText, durationText;
  final String? errorText;
  final bool compact, isPartial;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(color: c.surfaceElevated, borderRadius: ObservatoryRadius.chip, border: Border.all(color: c.hairline)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (compact) ...[
            Text('$sourceLabel · $statusLabel', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.ink)),
            Text('$timeText · $durationText · $itemsLabel', style: ObservatoryType.mono(context, size: 11)),
          ] else
            Row(
              children: [
                SizedBox(width: 96, child: Text(sourceLabel, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.ink))),
                Expanded(child: Text(timeText, maxLines: 1, overflow: TextOverflow.ellipsis, style: ObservatoryType.mono(context, size: 11))),
                SizedBox(width: 52, child: Text(durationText, maxLines: 1, overflow: TextOverflow.ellipsis, style: ObservatoryType.mono(context, size: 11))),
                Flexible(child: Text('$itemsLabel · $statusLabel', maxLines: 1, overflow: TextOverflow.ellipsis, style: ObservatoryType.mono(context, size: 11))),
              ],
            ),
          if (errorText != null && errorText!.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(errorText!, style: TextStyle(fontSize: 11.5, color: isPartial ? c.high : c.critical)),
          ],
        ],
      ),
    );
  }
}
