import 'package:flutter/material.dart';
import 'package:flutter_edge_ai/flutter_edge_ai.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/ai/edge_ai_service.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';

/// Google AI Edge Gallery-style on-device vision model manager embedded in
/// Settings → Timetable AI import when `On-Device` mode is selected.
class SettingsEdgeAiPanel extends ConsumerStatefulWidget {
  const SettingsEdgeAiPanel({super.key, required this.onStatus});
  final ValueChanged<String> onStatus;

  @override
  ConsumerState<SettingsEdgeAiPanel> createState() =>
      _SettingsEdgeAiPanelState();
}

class _SettingsEdgeAiPanelState extends ConsumerState<SettingsEdgeAiPanel> {
  List<EdgeModelInstallState> _states = EdgeAiService.curatedModels
      .map(
        (m) => EdgeModelInstallState(
          model: m,
          installed: false,
          active: false,
        ),
      )
      .toList();
  List<EdgeLegacyInstallation> _legacy = const [];
  bool _loading = true;
  String? _downloadingId;
  int _downloadPercent = 0;
  CancelToken? _cancelToken;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void dispose() {
    _cancelToken?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      final svc = ref.read(edgeAiServiceProvider);
      final states = await svc.listModelStates();
      final legacy = await svc.listLegacyInstallations();
      if (mounted) {
        setState(() {
          _states = states;
          _legacy = legacy;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _download(EdgeVisionModel model) async {
    if (_downloadingId != null) return;
    final token = CancelToken();
    setState(() {
      _downloadingId = model.id;
      _downloadPercent = 0;
      _cancelToken = token;
    });
    try {
      await ref.read(edgeAiServiceProvider).downloadAndActivate(
        model,
        cancelToken: token,
        onProgress: (pct) {
          if (mounted) setState(() => _downloadPercent = pct.clamp(0, 100));
        },
      );
      await ref.read(appControllerProvider.notifier).setEdgeAiModelId(model.id);
      widget.onStatus('${model.name} downloaded and ready for offline use.');
    } on DownloadCancelledException {
      widget.onStatus('Download cancelled.');
    } catch (e) {
      widget.onStatus('Model download failed: $e');
    } finally {
      if (mounted) {
        setState(() {
          _downloadingId = null;
          _cancelToken = null;
        });
      }
      await _refresh();
    }
  }

  Future<void> _use(EdgeVisionModel model) async {
    try {
      await ref.read(edgeAiServiceProvider).activate(model);
      await ref.read(appControllerProvider.notifier).setEdgeAiModelId(model.id);
      widget.onStatus('Switched on-device model to ${model.name}.');
    } catch (e) {
      widget.onStatus('Could not activate model: $e');
    }
    await _refresh();
  }

  Future<void> _delete(EdgeVisionModel model) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Remove ${model.name}?'),
        content: Text(
          'This frees ${model.sizeLabel} of local storage. You can re-download it anytime.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await ref.read(edgeAiServiceProvider).delete(model);
      widget.onStatus('Removed ${model.name} from device storage.');
    } catch (e) {
      widget.onStatus('Could not remove model: $e');
    }
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final appState = ref.watch(appControllerProvider).value ?? const AppState();
    final c = context.obs;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: c.surfaceElevated,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: c.hairline),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.memory_rounded, size: 18, color: c.accent),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Runs 100% locally via LiteRT-LM (same runtime as Google AI Edge Gallery). '
                  'Models are SHA-256 verified and stay private on your device — timetable screenshots never leave your phone or PC.',
                  style: TextStyle(fontSize: 12.2, color: c.inkMuted, height: 1.38),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        if (_loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: LinearProgressIndicator(),
          )
        else ...[
          for (final entry in _states) ...[
            _EdgeModelTile(
              entry: entry,
              isActive: entry.installed &&
                  (_states.any((s) => s.installed && s.active)
                      ? entry.active
                      : appState.edgeAiModelId == entry.model.id),
              isDownloading: _downloadingId == entry.model.id,
              anyDownloading: _downloadingId != null,
              progressPercent: _downloadPercent,
              onDownload: () => _download(entry.model),
              onCancel: () => _cancelToken?.cancel(),
              onUse: () => _use(entry.model),
              onDelete: () => _delete(entry.model),
            ),
            const SizedBox(height: 8),
          ],
          for (final old in _legacy) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: c.surfaceElevated,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: c.hairline),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          old.displayName,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: c.ink,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          'Older downloaded model — safe to remove to free space.',
                          style: TextStyle(fontSize: 11.5, color: c.inkMuted),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: () async {
                      await ref
                          .read(edgeAiServiceProvider)
                          .deleteInstallationById(old.installationId);
                      widget.onStatus('Removed ${old.displayName}.');
                      await _refresh();
                    },
                    child: const Text('Remove'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],
        ],
      ],
    );
  }
}

class _EdgeModelTile extends StatelessWidget {
  const _EdgeModelTile({
    required this.entry,
    required this.isActive,
    required this.isDownloading,
    required this.anyDownloading,
    required this.progressPercent,
    required this.onDownload,
    required this.onCancel,
    required this.onUse,
    required this.onDelete,
  });

  final EdgeModelInstallState entry;
  final bool isActive;
  final bool isDownloading;
  final bool anyDownloading;
  final int progressPercent;
  final VoidCallback onDownload;
  final VoidCallback onCancel;
  final VoidCallback onUse;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final model = entry.model;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isActive ? c.accentSoft : c.surfaceElevated,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(
          color: isActive ? c.accent.withValues(alpha: 0.55) : c.hairline,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  model.name,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: c.ink,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                decoration: BoxDecoration(
                  color: (entry.installed ? c.calm : c.inkMuted)
                      .withValues(alpha: 0.13),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  isActive
                      ? 'Ready'
                      : (entry.installed ? 'Installed' : model.sizeLabel),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: entry.installed ? c.calm : c.inkMuted,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            '${model.tag} · ${model.sizeLabel} · ${model.ramHint}',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              color: c.accent,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            model.summary,
            style: TextStyle(fontSize: 12, color: c.inkMuted, height: 1.3),
          ),
          if (isDownloading) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: LinearProgressIndicator(
                      value: progressPercent > 0 ? progressPercent / 100 : null,
                      minHeight: 6,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  '$progressPercent%',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: c.ink,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(width: 6),
                TextButton(
                  onPressed: onCancel,
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  child: const Text('Cancel'),
                ),
              ],
            ),
          ] else ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (!entry.installed)
                  FilledButton.tonalIcon(
                    onPressed: anyDownloading ? null : onDownload,
                    icon: const Icon(Icons.download_rounded, size: 16),
                    label: Text('Download (${model.sizeLabel})'),
                  )
                else ...[
                  if (!isActive)
                    FilledButton.tonalIcon(
                      onPressed: onUse,
                      icon: const Icon(Icons.check_circle_outline, size: 16),
                      label: const Text('Use model'),
                    ),
                  OutlinedButton.icon(
                    onPressed: onDelete,
                    icon: const Icon(Icons.delete_outline_rounded, size: 16),
                    label: const Text('Delete'),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}
