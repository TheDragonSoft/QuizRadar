import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../platform/background_sync.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';

/// Settings card for periodic automatic sync (all platforms) and Windows
/// system-tray keep-alive (Windows only).
class SettingsBackgroundCard extends ConsumerWidget {
  const SettingsBackgroundCard({super.key, this.isWindowsOverride});

  /// Injectable platform flag for deterministic widget tests on Linux/macOS CI.
  final bool? isWindowsOverride;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (autoSyncMinutes, minimizeToTray, hasIcs) = ref.watch(
      settingsNotifierProvider.select((s) => (
        s.valueOrNull?.autoSyncMinutes ?? BackgroundSyncController.defaultIntervalMinutes,
        s.valueOrNull?.minimizeToTray ?? true,
        s.valueOrNull?.icsSubscriptions.isNotEmpty ?? false,
      )),
    );
    final hasAuth = ref.watch(
      authNotifierProvider.select((a) =>
        (a.valueOrNull?.moodleConnected ?? false) || (a.valueOrNull?.gmailConnected ?? false),
      ),
    );
    final c = context.obs;
    final isWindows = isWindowsOverride ?? Platform.isWindows;
    final interval = BackgroundSyncController.normalizeInterval(autoSyncMinutes);
    final hasSources = hasAuth || hasIcs;

    final syncSubtitle = interval == 0
        ? 'Automatic sync is off. Use Sync sources whenever you want to refresh.'
        : isWindows && minimizeToTray
            ? 'Checks connected sources while QuizRadar is open or in the system tray.'
            : isWindows
                ? 'Checks connected sources while QuizRadar is open.'
                : 'Checks connected sources while QuizRadar is open and catches up when you return.';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(
              child: Text(
                isWindows ? 'Automatic sync & tray' : 'Automatic sync',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            const SizedBox(height: 4),
            Text(syncSubtitle, style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 14),
            Semantics(
              label: 'Automatic sync interval',
              container: true,
              child: SizedBox(
                width: double.infinity,
                child: SegmentedButton<int>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(
                      value: 0,
                      label: Text('Off', maxLines: 1, softWrap: false),
                    ),
                    ButtonSegment(
                      value: 15,
                      label: Text('15 min', maxLines: 1, softWrap: false),
                    ),
                    ButtonSegment(
                      value: 30,
                      label: Text('30 min', maxLines: 1, softWrap: false),
                    ),
                    ButtonSegment(
                      value: 60,
                      label: Text('1 hour', maxLines: 1, softWrap: false),
                    ),
                  ],
                  selected: {interval},
                  onSelectionChanged: (sel) => ref
                      .read(appControllerProvider.notifier)
                      .setAutoSyncMinutes(sel.first),
                ),
              ),
            ),
            if (!hasSources) ...[
              const SizedBox(height: 10),
              Text(
                'Connect Moodle, Gmail, or a calendar feed to sync automatically.',
                style: TextStyle(fontSize: 12, color: c.inkMuted),
              ),
            ],
            if (isWindows) ...[
              const SizedBox(height: 8),
              Divider(color: c.hairline, height: 16),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                value: minimizeToTray,
                onChanged: (v) => ref
                    .read(appControllerProvider.notifier)
                    .setMinimizeToTray(v),
                title: Text(
                  'Keep running in system tray',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                    color: c.ink,
                  ),
                ),
                subtitle: Text(
                  'Closing the window hides QuizRadar to the system tray so automatic sync and alerts keep running.',
                  style: TextStyle(fontSize: 12, color: c.inkMuted),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
