import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/ai/vision_extractor.dart';
import '../../core/models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../import/timetable_import_dialog.dart';
import 'settings_edge_ai_card.dart';

/// Timetable & Syllabus AI Import backend selector (Off, On-Device, Gemini BYOK,
/// Local OpenAI/Ollama server).
class SettingsAiCard extends ConsumerStatefulWidget {
  const SettingsAiCard({super.key, required this.onStatus});
  final ValueChanged<String> onStatus;

  @override
  ConsumerState<SettingsAiCard> createState() => _SettingsAiCardState();
}

class _SettingsAiCardState extends ConsumerState<SettingsAiCard> {
  final _geminiKeyCtrl = TextEditingController();
  final _localUrlCtrl = TextEditingController();
  final _localModelCtrl = TextEditingController();
  bool _localSeeded = false;

  @override
  void dispose() {
    _geminiKeyCtrl.dispose();
    _localUrlCtrl.dispose();
    _localModelCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final (hasSettings, aiBackendMode, hasGeminiKey, localAiUrl, localAiModel) = ref.watch(
      settingsNotifierProvider.select((s) => (
        s.hasValue,
        s.valueOrNull?.aiBackendMode ?? AiBackendMode.off,
        s.valueOrNull?.hasGeminiKey ?? false,
        s.valueOrNull?.localAiUrl ?? 'http://localhost:11434/v1',
        s.valueOrNull?.localAiModel ?? 'qwen2.5vl:3b',
      )),
    );
    final c = context.obs;

    if (!_localSeeded && hasSettings) {
      _localUrlCtrl.text = localAiUrl;
      _localModelCtrl.text = localAiModel;
      _localSeeded = true;
    }

    return Card(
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
                if (aiBackendMode != AiBackendMode.off)
                  OutlinedButton.icon(
                    onPressed: () => showTimetableImport(context),
                    icon: const Icon(Icons.upload_file_outlined, size: 16),
                    label: const Text('Import'),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              aiBackendMode == AiBackendMode.geminiByok
                  ? VisionExtractor.verbatimDisclosure
                  : 'Import your weekly schedule from a timetable screenshot using offline text reading, an optional on-device vision model, a Gemini API key, or a local server.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final entry in const [
                  (AiBackendMode.off, 'Off', Icons.block_rounded),
                  (AiBackendMode.onDeviceEdge, 'On-Device', Icons.memory_rounded),
                  (AiBackendMode.geminiByok, 'Gemini Key', Icons.auto_awesome_outlined),
                  (AiBackendMode.localOpenAi, 'Local Server', Icons.dns_outlined),
                ])
                  ChoiceChip(
                    showCheckmark: true,
                    checkmarkColor: c.accent,
                    selectedColor: c.accentSoft,
                    side: BorderSide(
                      color: aiBackendMode == entry.$1
                          ? c.accent
                          : c.hairlineStrong,
                      width: aiBackendMode == entry.$1 ? 1.5 : 1,
                    ),
                    avatar: aiBackendMode == entry.$1
                        ? null
                        : Icon(entry.$3, size: 15, color: c.inkMuted),
                    label: Text(
                      entry.$2,
                      style: TextStyle(
                        fontWeight: aiBackendMode == entry.$1
                            ? FontWeight.w600
                            : FontWeight.w500,
                        color: aiBackendMode == entry.$1 ? c.accent : c.ink,
                      ),
                    ),
                    selected: aiBackendMode == entry.$1,
                    onSelected: (_) => ref
                        .read(appControllerProvider.notifier)
                        .setAiMode(entry.$1),
                  ),
              ],
            ),
            if (aiBackendMode == AiBackendMode.onDeviceEdge)
              SettingsEdgeAiPanel(onStatus: widget.onStatus),
            if (aiBackendMode == AiBackendMode.geminiByok) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _geminiKeyCtrl,
                      obscureText: true,
                      decoration: InputDecoration(
                        labelText: hasGeminiKey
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
                      widget.onStatus('Gemini key saved securely.');
                    },
                    child: const Text('Save'),
                  ),
                  if (hasGeminiKey) ...[
                    const SizedBox(width: 6),
                    OutlinedButton(
                      onPressed: () async {
                        await ref
                            .read(appControllerProvider.notifier)
                            .clearGeminiApiKey();
                        widget.onStatus('Gemini key cleared.');
                      },
                      child: const Text('Clear'),
                    ),
                  ],
                ],
              ),
            ],
            if (aiBackendMode == AiBackendMode.localOpenAi) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  SizedBox(
                    width: 260,
                    child: TextField(
                      controller: _localUrlCtrl,
                      keyboardType: TextInputType.url,
                      autocorrect: false,
                      enableSuggestions: false,
                      textCapitalization: TextCapitalization.none,
                      textInputAction: TextInputAction.next,
                      autofillHints: const [AutofillHints.url],
                      smartDashesType: SmartDashesType.disabled,
                      smartQuotesType: SmartQuotesType.disabled,
                      decoration: const InputDecoration(
                        labelText: 'Local endpoint (Ollama / OpenAI)',
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 200,
                    child: TextField(
                      controller: _localModelCtrl,
                      decoration: const InputDecoration(labelText: 'Vision model'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              FilledButton(
                onPressed: () async {
                  try {
                    await ref.read(appControllerProvider.notifier).saveLocalAiConfig(
                      url: _localUrlCtrl.text,
                      model: _localModelCtrl.text,
                    );
                    widget.onStatus('Local AI endpoint saved.');
                  } catch (e) {
                    widget.onStatus('$e');
                  }
                },
                child: const Text('Save local AI'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
