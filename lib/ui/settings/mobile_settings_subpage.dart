import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/app_controller.dart';
import '../shared/observatory_ui.dart';
import 'settings_ai_card.dart';
import 'settings_background_card.dart';
import 'settings_gmail_ics_card.dart';
import 'settings_ics_card.dart';
import 'settings_moodle_card.dart';
import 'settings_notifications_card.dart';
import 'settings_section_group.dart';
import 'settings_semesters_card.dart';
import 'settings_status_banner.dart';
import 'settings_sync_diagnostics_card.dart';
import 'settings_updates_card.dart';

/// Reactive pushed subpage for Mobile Settings (`< 600px`) using the shared
/// 5-group [SettingsSectionGroup] taxonomy.
class MobileSettingsSubpage extends ConsumerStatefulWidget {
  const MobileSettingsSubpage({super.key, required this.group});

  final SettingsSectionGroup group;

  @override
  ConsumerState<MobileSettingsSubpage> createState() =>
      _MobileSettingsSubpageState();
}

class _MobileSettingsSubpageState extends ConsumerState<MobileSettingsSubpage> {
  String? _statusMessage;

  void _setStatus(String msg) {
    if (mounted) setState(() => _statusMessage = msg);
  }

  bool get _showsSyncHairline =>
      widget.group == SettingsSectionGroup.connectedSources ||
      widget.group == SettingsSectionGroup.privacyBackupsDiagnostics;

  @override
  Widget build(BuildContext context) {
    final appState = ref.watch(appControllerProvider).value ?? const AppState();
    final cards = switch (widget.group) {
      SettingsSectionGroup.appearanceAndSemesters => <Widget>[
        SettingsSemestersCard(onStatus: _setStatus),
      ],
      SettingsSectionGroup.connectedSources => <Widget>[
        SettingsMoodleCard(onStatus: _setStatus),
        SettingsGoogleAndBackupCard(onStatus: _setStatus),
        SettingsIcsFeedsCard(onStatus: _setStatus),
      ],
      SettingsSectionGroup.notificationsAndSync => <Widget>[
        SettingsNotificationsCard(onStatus: _setStatus),
        const SettingsBackgroundCard(),
      ],
      SettingsSectionGroup.privacyBackupsDiagnostics => <Widget>[
        SettingsGoogleAndBackupCard(onStatus: _setStatus),
        SettingsSyncDiagnosticsCard(onStatus: _setStatus),
      ],
      SettingsSectionGroup.aiAndUpdates => <Widget>[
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

    final pageTitle = widget.group == SettingsSectionGroup.appearanceAndSemesters
        ? 'Semesters & Week Parity'
        : widget.group.title;

    return ObservatorySubpageScaffold(
      title: pageTitle,
      isSyncing: _showsSyncHairline && appState.isSyncing,
      body: Column(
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
              padding: EdgeInsets.fromLTRB(
                16,
                _statusMessage != null ? 0 : 12,
                16,
                36 + MediaQuery.paddingOf(context).bottom,
              ),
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
    );
  }
}
