import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/ai/vision_extractor.dart';
import '../../core/models/models.dart';
import '../../platform/updater.dart';
import '../../state/app_controller.dart';
import '../../theme/celestial_sky.dart';
import '../../theme/tokens.dart';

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
  String? _statusMessage;
  bool _busy = false;

  @override
  void dispose() {
    _moodleUrlCtrl.dispose();
    _moodleUserCtrl.dispose();
    _moodlePassCtrl.dispose();
    _icsFeedCtrl.dispose();
    _geminiKeyCtrl.dispose();
    super.dispose();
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
      if (mounted) setState(() => _statusMessage = 'Connected and synced Moodle.');
    } catch (e) {
      if (mounted) setState(() => _statusMessage = 'Moodle error: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _checkUpdates() async {
    setState(() => _statusMessage = 'Checking GitHub Releases…');
    try {
      final rel = await AppUpdater().checkForUpdate('6.0.0');
      if (!mounted) return;
      setState(
        () => _statusMessage = rel == null
            ? 'You are on the latest version (6.0.0).'
            : 'Update ${rel.version} available.',
      );
    } catch (e) {
      if (mounted) setState(() => _statusMessage = 'Update check failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final appState = ref.watch(appControllerProvider).value ?? const AppState();
    final c = context.obs;

    final isCompact = MediaQuery.sizeOf(context).width < 600;
    return ListView(
      padding: EdgeInsets.fromLTRB(isCompact ? 16 : 24, 22, isCompact ? 16 : 24, 48),
      children: [
        Text('Settings', style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 18),

        if (_statusMessage != null) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            margin: const EdgeInsets.only(bottom: 16),
            decoration: BoxDecoration(
              color: c.accentSoft,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: c.accent.withValues(alpha: 0.35)),
            ),
            child: Text(_statusMessage!, style: TextStyle(fontSize: 13, color: c.ink)),
          ),
        ],

        // 1. Celestial Theme Switcher
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Appearance', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 12),
                CelestialSky(
                  mode: appState.themeMode,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          appState.themeMode.label,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: c.ink,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final m in AppThemeMode.values)
                              ChoiceChip(
                                label: Text(m.label),
                                selected: appState.themeMode == m,
                                onSelected: (_) => ref
                                    .read(appControllerProvider.notifier)
                                    .setTheme(m),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),

        // 2. Moodle Connector
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text('Moodle', style: Theme.of(context).textTheme.titleMedium),
                    const Spacer(),
                    Text(
                      appState.moodleConnected
                          ? (appState.moodleSiteName ?? 'Connected')
                          : 'Not connected',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: appState.moodleConnected ? c.calm : c.inkMuted,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (appState.moodleConnected)
                  Row(
                    children: [
                      FilledButton.icon(
                        onPressed: appState.isSyncing
                            ? null
                            : () => ref
                                .read(appControllerProvider.notifier)
                                .syncAllSources(),
                        icon: const Icon(Icons.sync_rounded, size: 16),
                        label: const Text('Sync now'),
                      ),
                      const SizedBox(width: 10),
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
                        width: isCompact ? double.infinity : 240,
                        child: TextField(
                          controller: _moodleUserCtrl,
                          decoration: const InputDecoration(labelText: 'Username'),
                        ),
                      ),
                      SizedBox(
                        width: isCompact ? double.infinity : 240,
                        child: TextField(
                          controller: _moodlePassCtrl,
                          obscureText: true,
                          decoration: const InputDecoration(labelText: 'Password'),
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
        ),
        const SizedBox(height: 16),

        // 2b. HTTPS .ics Calendar Feeds
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Calendar feeds (.ics)', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 4),
                Text(
                  'Add up to 10 HTTPS .ics calendar export links. Feed URLs stay local on this device.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _icsFeedCtrl,
                        decoration: const InputDecoration(
                          labelText: 'https://…/export.ics',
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
                          if (mounted) {
                            setState(() => _statusMessage = 'Calendar feed added.');
                          }
                        } catch (e) {
                          if (mounted) setState(() => _statusMessage = '$e');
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
                          icon: Icon(Icons.close_rounded, size: 17, color: c.inkMuted),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),

        // 3. Optional AI Timetable / Syllabus Extractor
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Optional timetable & syllabus AI import',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 6),
                Text(
                  VisionExtractor.verbatimDisclosure,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final m in AiBackendMode.values)
                      ChoiceChip(
                        label: Text(
                          switch (m) {
                            AiBackendMode.off => 'Off',
                            AiBackendMode.geminiByok => 'Gemini BYOK',
                            AiBackendMode.localOpenAi => 'Local AI',
                          },
                        ),
                        selected: appState.aiBackendMode == m,
                        onSelected: (_) => ref
                            .read(appControllerProvider.notifier)
                            .setAiMode(m),
                      ),
                  ],
                ),
                if (appState.aiBackendMode == AiBackendMode.geminiByok) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _geminiKeyCtrl,
                          obscureText: true,
                          decoration: const InputDecoration(
                            labelText: 'Gemini API key (stored in OS keyring)',
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      FilledButton(
                        onPressed: () async {
                          final key = _geminiKeyCtrl.text.trim();
                          if (key.isEmpty) return;
                          await ref.read(secureStoreProvider).writeGeminiApiKey(key);
                          _geminiKeyCtrl.clear();
                          if (mounted) {
                            setState(() => _statusMessage = 'Gemini key saved securely.');
                          }
                        },
                        child: const Text('Save key'),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),

        // 4. Updates & Version
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('QuizRadar v6.0.0', style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: 2),
                      Text(
                        'Local-first · SHA-256 verified updates via GitHub Releases',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                OutlinedButton(
                  onPressed: _checkUpdates,
                  child: const Text('Check for updates'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
