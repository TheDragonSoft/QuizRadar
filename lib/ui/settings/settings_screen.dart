import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/ai/vision_extractor.dart';
import '../../core/models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../import/timetable_import_dialog.dart';
import 'settings_background_card.dart';
import 'settings_edge_ai_card.dart';
import 'settings_notifications_card.dart';
import 'settings_sync_cards.dart';

enum _SettingsSection {
  appearance,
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
  final _moodleUrlCtrl = TextEditingController();
  final _moodleUserCtrl = TextEditingController();
  final _moodlePassCtrl = TextEditingController();
  final _icsFeedCtrl = TextEditingController();
  final _geminiKeyCtrl = TextEditingController();
  final _localUrlCtrl = TextEditingController();
  final _localModelCtrl = TextEditingController();
  _SettingsSection _activeSection = _SettingsSection.appearance;
  String? _statusMessage;
  bool _busy = false;
  bool _localSeeded = false;

  @override
  void dispose() {
    _moodleUrlCtrl.dispose();
    _moodleUserCtrl.dispose();
    _moodlePassCtrl.dispose();
    _icsFeedCtrl.dispose();
    _geminiKeyCtrl.dispose();
    _localUrlCtrl.dispose();
    _localModelCtrl.dispose();
    super.dispose();
  }

  void _setStatus(String msg) {
    if (mounted) setState(() => _statusMessage = msg);
  }

  Future<void> _connectMoodle() async {
    setState(() {
      _busy = true;
      _statusMessage = null;
    });
    try {
      await ref.read(appControllerProvider.notifier).connectMoodle(
            baseUrl: _moodleUrlCtrl.text,
            username: _moodleUserCtrl.text,
            password: _moodlePassCtrl.text,
          );
      _moodlePassCtrl.clear();
      _setStatus('Connected and synced Moodle.');
    } catch (e) {
      _setStatus('Moodle error: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final asyncApp = ref.watch(appControllerProvider);
    final appState = asyncApp.value ?? const AppState();
    final c = context.obs;

    if (!_localSeeded && asyncApp.hasValue) {
      _localUrlCtrl.text = appState.localAiUrl;
      _localModelCtrl.text = appState.localAiModel;
      _localSeeded = true;
    }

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
                  borderRadius: BorderRadius.circular(10),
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
                      onPressed: () => setState(() => _statusMessage = null),
                      icon: Icon(Icons.close_rounded, size: 16, color: c.inkMuted),
                    ),
                  ],
                ),
              );

        // 1. Clean 3-Card Visual Appearance Picker (readable in every theme)
        final appearanceCard = Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Appearance', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 4),
                Text(
                  'Choose your Celestial Observatory theme.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    for (var i = 0; i < AppThemeMode.values.length; i++) ...[
                      if (i > 0) const SizedBox(width: 10),
                      Expanded(
                        child: _ThemePreviewTile(
                          mode: AppThemeMode.values[i],
                          selected:
                              appState.themeMode == AppThemeMode.values[i],
                          onTap: () => ref
                              .read(appControllerProvider.notifier)
                              .setTheme(AppThemeMode.values[i]),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        );

        // 2. Moodle Connector
        final moodleCard = Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Moodle',
                        style: Theme.of(context).textTheme.titleMedium,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: (appState.moodleConnected ? c.calm : c.inkMuted)
                            .withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        appState.moodleConnected
                            ? (appState.moodleSiteName ?? 'Connected')
                            : 'Not connected',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: appState.moodleConnected
                              ? c.calm
                              : c.inkMuted,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (appState.moodleConnected)
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: appState.isSyncing
                            ? null
                            : () => ref
                                .read(appControllerProvider.notifier)
                                .syncAllSources(),
                        icon: const Icon(Icons.sync_rounded, size: 16),
                        label: Text(
                          appState.isSyncing ? 'Syncing…' : 'Sync now',
                        ),
                      ),
                      OutlinedButton(
                        onPressed: () => ref
                            .read(appControllerProvider.notifier)
                            .disconnectMoodle(),
                        child: const Text('Disconnect'),
                      ),
                    ],
                  )
                else ...[
                  TextField(
                    controller: _moodleUrlCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Moodle URL',
                      hintText: 'https://e-learning.youruni.edu',
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      SizedBox(
                        width: isCompact ? double.infinity : 220,
                        child: TextField(
                          controller: _moodleUserCtrl,
                          decoration:
                              const InputDecoration(labelText: 'Username'),
                        ),
                      ),
                      SizedBox(
                        width: isCompact ? double.infinity : 220,
                        child: TextField(
                          controller: _moodlePassCtrl,
                          obscureText: true,
                          decoration:
                              const InputDecoration(labelText: 'Password'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: _busy ? null : _connectMoodle,
                    child: Text(_busy ? 'Connecting…' : 'Connect Moodle'),
                  ),
                ],
              ],
            ),
          ),
        );

        // 3. Google Sign-In (Gmail & Drive) & JSON Backup
        final googleCard = SettingsGoogleAndBackupCard(onStatus: _setStatus);

        // 4. Local Alerts & Reminders + Background Sync / System Tray
        final alertsCard = SettingsNotificationsCard(onStatus: _setStatus);
        const backgroundCard = SettingsBackgroundCard();

        // 5. Calendar Feeds (.ics)
        final icsCard = Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Calendar feeds (.ics)',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  'Add up to 10 HTTPS calendar links. Feed URLs stay private on this device.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _icsFeedCtrl,
                        decoration: const InputDecoration(
                          hintText: 'https://…/export.ics',
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    FilledButton(
                      onPressed: () async {
                        try {
                          await ref
                              .read(appControllerProvider.notifier)
                              .addIcsFeed(_icsFeedCtrl.text);
                          _icsFeedCtrl.clear();
                          _setStatus('Calendar feed added.');
                        } catch (e) {
                          _setStatus('$e');
                        }
                      },
                      child: const Text('Add'),
                    ),
                  ],
                ),
                for (final feed in appState.icsFeedUrls)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            feed,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12.5, color: c.inkMuted),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Remove feed',
                          onPressed: () => ref
                              .read(appControllerProvider.notifier)
                              .removeIcsFeed(feed),
                          icon: Icon(
                            Icons.close_rounded,
                            size: 17,
                            color: c.inkMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        );

        // 6. Timetable & Syllabus AI Import
        final aiCard = Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Timetable AI import',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    if (appState.aiBackendMode != AiBackendMode.off)
                      OutlinedButton.icon(
                        onPressed: () => showDialog<void>(
                          context: context,
                          builder: (_) => const TimetableImportDialog(),
                        ),
                        icon: const Icon(Icons.upload_file_outlined, size: 16),
                        label: const Text('Import'),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  appState.aiBackendMode == AiBackendMode.geminiByok
                      ? VisionExtractor.verbatimDisclosure
                      : 'Import your weekly schedule from a timetable screenshot using an on-device LiteRT-LM model, a Gemini API key, or a local Ollama server.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final entry in const [
                      (AiBackendMode.off, 'Off', Icons.block_rounded),
                      (
                        AiBackendMode.onDeviceEdge,
                        'On-Device',
                        Icons.memory_rounded,
                      ),
                      (
                        AiBackendMode.geminiByok,
                        'Gemini Key',
                        Icons.auto_awesome_outlined,
                      ),
                      (
                        AiBackendMode.localOpenAi,
                        'Local Server',
                        Icons.dns_outlined,
                      ),
                    ])
                      ChoiceChip(
                        showCheckmark: true,
                        checkmarkColor: c.accent,
                        selectedColor: c.accentSoft,
                        side: BorderSide(
                          color: appState.aiBackendMode == entry.$1
                              ? c.accent
                              : c.hairlineStrong,
                          width: appState.aiBackendMode == entry.$1 ? 1.5 : 1,
                        ),
                        avatar: appState.aiBackendMode == entry.$1
                            ? null
                            : Icon(entry.$3, size: 15, color: c.inkMuted),
                        label: Text(
                          entry.$2,
                          style: TextStyle(
                            fontWeight: appState.aiBackendMode == entry.$1
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: appState.aiBackendMode == entry.$1
                                ? c.accent
                                : c.ink,
                          ),
                        ),
                        selected: appState.aiBackendMode == entry.$1,
                        onSelected: (_) => ref
                            .read(appControllerProvider.notifier)
                            .setAiMode(entry.$1),
                      ),
                  ],
                ),
                if (appState.aiBackendMode == AiBackendMode.onDeviceEdge)
                  SettingsEdgeAiPanel(onStatus: _setStatus),
                if (appState.aiBackendMode == AiBackendMode.geminiByok) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _geminiKeyCtrl,
                          obscureText: true,
                          decoration: InputDecoration(
                            labelText: appState.hasGeminiKey
                                ? 'API key saved (paste to replace)'
                                : 'Gemini API key',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: () async {
                          final key = _geminiKeyCtrl.text.trim();
                          if (key.isEmpty) return;
                          await ref
                              .read(appControllerProvider.notifier)
                              .saveGeminiApiKey(key);
                          _geminiKeyCtrl.clear();
                          _setStatus('Gemini key saved securely.');
                        },
                        child: const Text('Save'),
                      ),
                      if (appState.hasGeminiKey) ...[
                        const SizedBox(width: 6),
                        OutlinedButton(
                          onPressed: () async {
                            await ref
                                .read(appControllerProvider.notifier)
                                .clearGeminiApiKey();
                            _setStatus('Gemini key cleared.');
                          },
                          child: const Text('Clear'),
                        ),
                      ],
                    ],
                  ),
                ],
                if (appState.aiBackendMode == AiBackendMode.localOpenAi) ...[
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      SizedBox(
                        width: isCompact ? double.infinity : 260,
                        child: TextField(
                          controller: _localUrlCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Local endpoint (Ollama / OpenAI)',
                          ),
                        ),
                      ),
                      SizedBox(
                        width: isCompact ? double.infinity : 200,
                        child: TextField(
                          controller: _localModelCtrl,
                          decoration:
                              const InputDecoration(labelText: 'Vision model'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  FilledButton(
                    onPressed: () async {
                      try {
                        await ref
                            .read(appControllerProvider.notifier)
                            .saveLocalAiConfig(
                              url: _localUrlCtrl.text,
                              model: _localModelCtrl.text,
                            );
                        _setStatus('Local AI endpoint saved.');
                      } catch (e) {
                        _setStatus('$e');
                      }
                    },
                    child: const Text('Save local AI'),
                  ),
                ],
              ],
            ),
          ),
        );

        // 7. Updates
        final updatesCard = SettingsUpdatesCard(onStatus: _setStatus);

        if (isDesktopSettings) {
          final navItems = [
            (
              _SettingsSection.appearance,
              'Appearance',
              Icons.palette_outlined,
              false,
            ),
            (
              _SettingsSection.moodle,
              'Moodle',
              Icons.school_outlined,
              appState.moodleConnected,
            ),
            (
              _SettingsSection.googleBackup,
              'Google & Backup',
              Icons.cloud_outlined,
              appState.gmailConnected,
            ),
            (
              _SettingsSection.alerts,
              'Alerts',
              Icons.notifications_outlined,
              false,
            ),
            (
              _SettingsSection.aiAndFeeds,
              'Timetable AI & Feeds',
              Icons.auto_awesome_outlined,
              false,
            ),
            (
              _SettingsSection.updates,
              'Updates',
              Icons.system_update_alt_rounded,
              false,
            ),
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

          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: 224,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 22, 14, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(left: 10, bottom: 16),
                        child: Text(
                          'Settings',
                          style: Theme.of(context).textTheme.headlineSmall,
                        ),
                      ),
                      for (final item in navItems)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 3),
                          child: _SettingsNavItem(
                            label: item.$2,
                            icon: item.$3,
                            selected: _activeSection == item.$1,
                            connectedDot: item.$4,
                            onTap: () =>
                                setState(() => _activeSection = item.$1),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              VerticalDivider(width: 1, thickness: 1, color: c.hairline),
              Expanded(
                // IndexedStack preserves active child state (e.g., an in-flight
                // Edge AI model download) when switching between sections.
                child: IndexedStack(
                  index: _activeSection.index,
                  children: [
                    wrapSection([appearanceCard]),
                    wrapSection([moodleCard]),
                    wrapSection([googleCard]),
                    wrapSection([
                      alertsCard,
                      const SizedBox(height: 16),
                      backgroundCard,
                    ]),
                    wrapSection([aiCard, const SizedBox(height: 16), icsCard]),
                    wrapSection([updatesCard]),
                  ],
                ),
              ),
            ],
          );
        }

        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: isCompact ? double.infinity : 680,
            ),
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                isCompact ? 16 : 24,
                20,
                isCompact ? 16 : 24,
                48,
              ),
              children: [
                Text('Settings', style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 18),
                if (statusBanner != null) statusBanner,
                appearanceCard,
                const SizedBox(height: 16),
                moodleCard,
                const SizedBox(height: 16),
                googleCard,
                const SizedBox(height: 16),
                alertsCard,
                const SizedBox(height: 16),
                backgroundCard,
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
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          child: Row(
            children: [
              Icon(icon, size: 17, color: selected ? c.accent : c.inkMuted),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: selected ? c.ink : c.inkMuted,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (connectedDot)
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: c.calm,
                    shape: BoxShape.circle,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ThemePreviewTile extends StatelessWidget {
  const _ThemePreviewTile({
    required this.mode,
    required this.selected,
    required this.onTap,
  });

  final AppThemeMode mode;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final palette = ObservatoryColors.forMode(mode);
    final heroColors = switch (mode) {
      AppThemeMode.solarDawn => const [Color(0xFF1E3A8A), Color(0xFF2563EB)],
      AppThemeMode.obsidianNight => const [Color(0xFF0F172A), Color(0xFF1E1B4B)],
      AppThemeMode.pitchBlack => const [Color(0xFF000000), Color(0xFF0B1120)],
    };

    return Material(
      color: selected ? c.accentSoft : c.surfaceElevated,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? c.accent : c.hairlineStrong,
              width: selected ? 1.8 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Mini visual preview of the theme's canvas + celestial hero swatch
              Container(
                height: 52,
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: palette.canvas,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: palette.hairline),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(5),
                          gradient: LinearGradient(colors: heroColors),
                        ),
                        child: Stack(
                          children: [
                            if (selected)
                              const Positioned(
                                top: 3,
                                left: 4,
                                child: Icon(
                                  Icons.check_circle_rounded,
                                  size: 13,
                                  color: Colors.white,
                                ),
                              ),
                            Align(
                              alignment: Alignment.topRight,
                              child: Padding(
                                padding: const EdgeInsets.all(4),
                                child: Container(
                                  width: 9,
                                  height: 9,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: mode == AppThemeMode.solarDawn
                                        ? const Color(0xFFFDE047)
                                        : const Color(0xFFC7D2FE),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Expanded(
                          child: Container(
                            height: 6,
                            decoration: BoxDecoration(
                              color: palette.surface,
                              borderRadius: BorderRadius.circular(3),
                              border: Border.all(color: palette.hairline),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 7),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  mode.label,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected ? c.accent : c.ink,
                  ),
                  maxLines: 1,
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
