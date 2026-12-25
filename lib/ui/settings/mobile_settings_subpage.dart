import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../shared/busy_label.dart';
import 'settings_ai_card.dart';
import 'settings_background_card.dart';
import 'settings_gmail_ics_card.dart';
import 'settings_ics_card.dart';
import 'settings_moodle_card.dart';
import 'settings_notifications_card.dart';
import 'settings_semesters_card.dart';
import 'settings_status_banner.dart';
import 'settings_sync_diagnostics_card.dart';
import 'settings_updates_card.dart';

enum MobileSettingsSubpageKind {
  semesters,
  sources,
  notifications,
  backupsDiagnostics,
  aiUpdates,
}

/// Reactive pushed subpage for Mobile Settings (`< 600px`) that watches live
/// provider state and renders inline status/error banners directly in view.
class MobileSettingsSubpage extends ConsumerStatefulWidget {
  const MobileSettingsSubpage({super.key, required this.kind});

  final MobileSettingsSubpageKind kind;

  @override
  ConsumerState<MobileSettingsSubpage> createState() =>
      _MobileSettingsSubpageState();
}

class _MobileSettingsSubpageState extends ConsumerState<MobileSettingsSubpage> {
  String? _statusMessage;

  void _setStatus(String msg) {
    if (mounted) setState(() => _statusMessage = msg);
  }

  String get _title => switch (widget.kind) {
    MobileSettingsSubpageKind.semesters => 'Semesters & Terms',
    MobileSettingsSubpageKind.sources => 'Connected Sources',
    MobileSettingsSubpageKind.notifications => 'Notifications & Sync',
    MobileSettingsSubpageKind.backupsDiagnostics => 'Backups & Diagnostics',
    MobileSettingsSubpageKind.aiUpdates => 'AI & Updates',
  };

  bool get _showsSyncHairline =>
      widget.kind == MobileSettingsSubpageKind.sources ||
      widget.kind == MobileSettingsSubpageKind.backupsDiagnostics;

  @override
  Widget build(BuildContext context) {
    final appState = ref.watch(appControllerProvider).value ?? const AppState();
    final cards = switch (widget.kind) {
      MobileSettingsSubpageKind.semesters => <Widget>[
        SettingsSemestersCard(onStatus: _setStatus),
      ],
      MobileSettingsSubpageKind.sources => <Widget>[
        SettingsMoodleCard(onStatus: _setStatus),
        SettingsGoogleAndBackupCard(onStatus: _setStatus),
        SettingsIcsFeedsCard(onStatus: _setStatus),
      ],
      MobileSettingsSubpageKind.notifications => <Widget>[
        SettingsNotificationsCard(onStatus: _setStatus),
        const SettingsBackgroundCard(),
      ],
      MobileSettingsSubpageKind.backupsDiagnostics => <Widget>[
        SettingsGoogleAndBackupCard(onStatus: _setStatus),
        SettingsSyncDiagnosticsCard(onStatus: _setStatus),
      ],
      MobileSettingsSubpageKind.aiUpdates => <Widget>[
        SettingsAiCard(onStatus: _setStatus),
        SettingsUpdatesCard(
          onStatus: _setStatus,
          includePreReleases: appState.includePreReleases,
          onTogglePreReleases: (v) => ref
              .read(settingsNotifierProvider.notifier)
              .setIncludePreReleases(v),
        ),
      ],
    };

    return Scaffold(
      backgroundColor: context.obs.canvas,
      appBar: AppBar(title: Text(_title)),
      body: Stack(
        children: [
          Column(
            children: [
              if (_statusMessage != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: SettingsStatusBanner(
                    message: _statusMessage!,
                    onDismiss: () => setState(() => _statusMessage = null),
                  ),
                ),
              Expanded(
                child: ListView(
                  padding: EdgeInsets.fromLTRB(16, _statusMessage != null ? 0 : 12, 16, 36),
                  children: [
                    for (var i = 0; i < cards.length; i++) ...[
                      cards[i],
                      if (i < cards.length - 1) const SizedBox(height: 14),
                    ],
                  ],
                ),
              ),
            ],
          ),
          if (_showsSyncHairline && appState.isSyncing)
            const Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: ObservatorySyncHairline(),
            ),
        ],
      ),
    );
  }
}
