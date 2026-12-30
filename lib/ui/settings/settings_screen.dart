import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../shared/observatory_ui.dart';
import '../shell/desktop_command_bar.dart';
import 'mobile_settings_view.dart';
import 'settings_ai_card.dart';
import 'settings_appearance_card.dart';
import 'settings_background_card.dart';
import 'settings_gmail_ics_card.dart';
import 'settings_ics_card.dart';
import 'settings_moodle_card.dart';
import 'settings_notifications_card.dart';
import 'settings_perf_monitor_card.dart';
import 'settings_section_group.dart';
import 'settings_semesters_card.dart';
import 'settings_status_banner.dart';
import 'settings_sync_diagnostics_card.dart';
import 'settings_updates_card.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  SettingsSectionGroup _activeSection = SettingsSectionGroup.appearanceAndSemesters;
  String? _statusMessage;

  void _setStatus(String msg) {
    if (mounted) setState(() => _statusMessage = msg);
  }

  @override
  Widget build(BuildContext context) {
    final (themeMode, includePreReleases, hasIcs) = ref.watch(
      settingsNotifierProvider.select((s) => (
        s.valueOrNull?.themeMode ?? AppThemeMode.obsidianNight,
        s.valueOrNull?.includePreReleases ?? false,
        s.valueOrNull?.icsSubscriptions.isNotEmpty ?? false,
      )),
    );
    final (moodleConnected, gmailConnected) = ref.watch(
      authNotifierProvider.select((a) => (
        a.valueOrNull?.moodleConnected ?? false,
        a.valueOrNull?.gmailConnected ?? false,
      )),
    );
    final c = context.obs;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = constraints.maxWidth < 600;
        final isDesktopSettings = constraints.maxWidth >= 820;

        final statusBanner = _statusMessage == null
            ? null
            : SettingsStatusBanner(
                message: _statusMessage!,
                onDismiss: () => setState(() => _statusMessage = null),
              );

        final appearanceCard = SettingsAppearanceCard(
          currentMode: themeMode,
          onSelect: (m) => ref.read(appControllerProvider.notifier).setTheme(m),
        );

        if (isCompact) {
          return Consumer(
            builder: (_, cRef, __) => MobileSettingsHub(
              appState: cRef.watch(appControllerProvider).value ?? const AppState(),
              statusBanner: statusBanner,
              appearanceCard: appearanceCard,
              onSync: () => cRef.read(syncNotifierProvider.notifier).syncAllSources(),
            ),
          );
        }

        final semestersCard = SettingsSemestersCard(onStatus: _setStatus);
        final moodleCard = SettingsMoodleCard(onStatus: _setStatus);
        final googleCard = SettingsGoogleAndBackupCard(onStatus: _setStatus);
        final alertsCard = SettingsNotificationsCard(onStatus: _setStatus);
        const backgroundCard = SettingsBackgroundCard();
        final diagnosticsCard = SettingsSyncDiagnosticsCard(onStatus: _setStatus);
        final perfCard = SettingsPerfMonitorCard(onStatus: _setStatus);
        final aiCard = SettingsAiCard(onStatus: _setStatus);
        final icsCard = SettingsIcsFeedsCard(onStatus: _setStatus);
        final updatesCard = SettingsUpdatesCard(
          onStatus: _setStatus,
          includePreReleases: includePreReleases,
          onTogglePreReleases: (v) =>
              ref.read(settingsNotifierProvider.notifier).setIncludePreReleases(v),
        );
        final liveSources = (moodleConnected ? 1 : 0) +
            (gmailConnected ? 1 : 0) +
            (hasIcs ? 1 : 0);

        if (isDesktopSettings) {
          Widget wrapSection(List<Widget> children) => Align(
            alignment: Alignment.topLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 740),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(28, 24, 28, 48),
                children: [
                  if (statusBanner != null) statusBanner,
                  ...children,
                ],
              ),
            ),
          );

          return Column(
            children: [
              DesktopCommandBar(title: 'Settings', badgeText: _activeSection.title),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: 304,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 16, 14, 24),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (final group in SettingsSectionGroup.values)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 4),
                                child: _SettingsNavItem(
                                  label: group.title,
                                  icon: group.icon,
                                  selected: _activeSection == group,
                                  liveCount: group == SettingsSectionGroup.connectedSources
                                      ? liveSources
                                      : 0,
                                  onTap: () => setState(() => _activeSection = group),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    VerticalDivider(width: 1, thickness: 1, color: c.hairline),
                    Expanded(
                      child: AnimatedSwitcher(
                        duration: ObservatoryMotion.resolve(context, ObservatoryMotion.fast),
                        switchInCurve: ObservatoryMotion.enterCurve,
                        switchOutCurve: ObservatoryMotion.exitCurve,
                        child: KeyedSubtree(
                          key: ValueKey(_activeSection),
                          child: switch (_activeSection) {
                            SettingsSectionGroup.appearanceAndSemesters =>
                              wrapSection([appearanceCard, const SizedBox(height: 16), semestersCard]),
                            SettingsSectionGroup.connectedSources => wrapSection([
                              moodleCard,
                              const SizedBox(height: 16),
                              googleCard,
                              const SizedBox(height: 16),
                              icsCard,
                            ]),
                            SettingsSectionGroup.notificationsAndSync => wrapSection([
                              alertsCard,
                              const SizedBox(height: 16),
                              backgroundCard,
                            ]),
                            SettingsSectionGroup.privacyBackupsDiagnostics => wrapSection([
                              googleCard,
                              const SizedBox(height: 16),
                              diagnosticsCard,
                              const SizedBox(height: 16),
                              perfCard,
                            ]),
                            SettingsSectionGroup.aiAndUpdates =>
                              wrapSection([aiCard, const SizedBox(height: 16), updatesCard]),
                          },
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        }

        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 48),
              children: [
                Text('Settings', style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 18),
                if (statusBanner != null) statusBanner,
                appearanceCard, const SizedBox(height: 16),
                semestersCard, const SizedBox(height: 16),
                moodleCard, const SizedBox(height: 16),
                googleCard, const SizedBox(height: 16),
                icsCard, const SizedBox(height: 16),
                alertsCard, const SizedBox(height: 16),
                backgroundCard, const SizedBox(height: 16),
                diagnosticsCard, const SizedBox(height: 16),
                perfCard, const SizedBox(height: 16),
                aiCard, const SizedBox(height: 16),
                updatesCard,
              ],
            ),
          ),
        );
      },
    );
  }
}

class _SettingsNavItem extends StatelessWidget {
  const _SettingsNavItem({
    required this.label,
    required this.icon,
    required this.selected,
    required this.liveCount,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final int liveCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return Tooltip(
      message: label,
      child: ObservatoryHoverTile(
        selected: selected,
        borderRadius: ObservatoryRadius.chip,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        onTap: onTap,
        child: Row(
          children: [
            Icon(icon, size: 17, color: selected ? c.accent : c.inkMuted),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected ? c.ink : c.inkMuted,
                ),
              ),
            ),
            if (liveCount > 0) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: c.calm.withValues(alpha: 0.14),
                  borderRadius: ObservatoryRadius.pill,
                ),
                child: Text(
                  '$liveCount',
                  style: ObservatoryType.mono(context, size: 10.5, weight: FontWeight.w700, color: c.calm),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
