import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../shell/desktop_command_bar.dart';
import 'mobile_settings_view.dart';
import 'settings_ai_card.dart';
import 'settings_appearance_card.dart';
import 'settings_background_card.dart';
import 'settings_gmail_ics_card.dart';
import 'settings_ics_card.dart';
import 'settings_moodle_card.dart';
import 'settings_notifications_card.dart';
import 'settings_semesters_card.dart';
import 'settings_sync_diagnostics_card.dart';
import 'settings_updates_card.dart';

enum _SettingsSection {
  appearanceAndTerms,
  moodle,
  googleBackup,
  alerts,
  aiAndFeeds,
  updates,
}

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  _SettingsSection _activeSection = _SettingsSection.appearanceAndTerms;
  String? _statusMessage;

  void _setStatus(String msg) {
    if (mounted) setState(() => _statusMessage = msg);
  }

  @override
  Widget build(BuildContext context) {
    final appState = ref.watch(appControllerProvider).value ?? const AppState();
    final c = context.obs;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = constraints.maxWidth < 600;
        final isDesktopSettings = constraints.maxWidth >= 820;

        final statusBanner = _statusMessage == null
            ? null
            : Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: c.accentSoft,
                  borderRadius: ObservatoryRadius.chip,
                  border: Border.all(color: c.accent.withValues(alpha: 0.35)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _statusMessage!,
                        style: TextStyle(fontSize: 13, color: c.ink),
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Dismiss message',
                      onPressed: () => setState(() => _statusMessage = null),
                      icon: Icon(Icons.close_rounded, size: 16, color: c.inkMuted),
                    ),
                  ],
                ),
              );

        final appearanceCard = SettingsAppearanceCard(
          currentMode: appState.themeMode,
          onSelect: (m) => ref.read(appControllerProvider.notifier).setTheme(m),
        );
        final semestersCard = SettingsSemestersCard(onStatus: _setStatus);
        final moodleCard = SettingsMoodleCard(onStatus: _setStatus);
        final googleCard = SettingsGoogleAndBackupCard(onStatus: _setStatus);
        final alertsCard = SettingsNotificationsCard(onStatus: _setStatus);
        const backgroundCard = SettingsBackgroundCard();
        final diagnosticsCard = SettingsSyncDiagnosticsCard(onStatus: _setStatus);
        final aiCard = SettingsAiCard(onStatus: _setStatus);
        final icsCard = SettingsIcsFeedsCard(onStatus: _setStatus);
        final updatesCard = SettingsUpdatesCard(
          onStatus: _setStatus,
          includePreReleases: appState.includePreReleases,
          onTogglePreReleases: (v) =>
              ref.read(settingsNotifierProvider.notifier).setIncludePreReleases(v),
        );

        if (isDesktopSettings) {
          final navItems = [
            (_SettingsSection.appearanceAndTerms, 'General & Semesters', Icons.palette_outlined, false),
            (_SettingsSection.moodle, 'Moodle', Icons.school_outlined, appState.moodleConnected),
            (_SettingsSection.googleBackup, 'Google & Backup', Icons.cloud_outlined, appState.gmailConnected),
            (_SettingsSection.alerts, 'Alerts & Sync', Icons.notifications_outlined, false),
            (_SettingsSection.aiAndFeeds, 'Timetable AI & Feeds', Icons.auto_awesome_outlined, false),
            (_SettingsSection.updates, 'Updates', Icons.system_update_alt_rounded, false),
          ];

          Widget wrapSection(List<Widget> children) => Align(
            alignment: Alignment.topLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(28, 24, 28, 48),
                children: [
                  if (statusBanner != null) statusBanner,
                  ...children,
                ],
              ),
            ),
          );

          final activeLabel = navItems.firstWhere((e) => e.$1 == _activeSection).$2;
          return Column(
            children: [
              DesktopCommandBar(title: 'Settings', badgeText: activeLabel),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: 244,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 16, 14, 24),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (final item in navItems)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 4),
                                child: _SettingsNavItem(
                                  label: item.$2,
                                  icon: item.$3,
                                  selected: _activeSection == item.$1,
                                  connectedDot: item.$4,
                                  onTap: () => setState(() => _activeSection = item.$1),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    VerticalDivider(width: 1, thickness: 1, color: c.hairline),
                    Expanded(
                      child: IndexedStack(
                        index: _activeSection.index,
                        children: [
                          wrapSection([appearanceCard, const SizedBox(height: 16), semestersCard]),
                          wrapSection([moodleCard]),
                          wrapSection([googleCard]),
                          wrapSection([alertsCard, const SizedBox(height: 16), backgroundCard, const SizedBox(height: 16), diagnosticsCard]),
                          wrapSection([aiCard, const SizedBox(height: 16), icsCard]),
                          wrapSection([updatesCard]),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        }

        if (isCompact) {
          return MobileSettingsHub(
            appState: appState,
            statusBanner: statusBanner,
            appearanceCard: appearanceCard,
            semestersCard: semestersCard,
            moodleCard: moodleCard,
            googleCard: googleCard,
            alertsCard: alertsCard,
            backgroundCard: backgroundCard,
            diagnosticsCard: diagnosticsCard,
            icsCard: icsCard,
            aiCard: aiCard,
            updatesCard: updatesCard,
            onSync: () => ref.read(syncNotifierProvider.notifier).syncAllSources(),
          );
        }

        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: isCompact ? double.infinity : 680),
            child: ListView(
              padding: EdgeInsets.fromLTRB(isCompact ? 16 : 24, 20, isCompact ? 16 : 24, 48),
              children: [
                Text('Settings', style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 18),
                if (statusBanner != null) statusBanner,
                appearanceCard,
                const SizedBox(height: 16),
                semestersCard,
                const SizedBox(height: 16),
                moodleCard,
                const SizedBox(height: 16),
                googleCard,
                const SizedBox(height: 16),
                alertsCard,
                const SizedBox(height: 16),
                backgroundCard,
                const SizedBox(height: 16),
                diagnosticsCard,
                const SizedBox(height: 16),
                icsCard,
                const SizedBox(height: 16),
                aiCard,
                const SizedBox(height: 16),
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
    required this.connectedDot,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final bool connectedDot;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return Material(
      color: selected ? c.accentSoft : Colors.transparent,
      borderRadius: ObservatoryRadius.chip,
      child: InkWell(
        onTap: onTap,
        borderRadius: ObservatoryRadius.chip,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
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
              if (connectedDot)
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(color: c.calm, shape: BoxShape.circle),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
