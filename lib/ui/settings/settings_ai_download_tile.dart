import 'package:flutter/material.dart';

import '../../core/ai/edge_ai_service.dart';
import '../../theme/tokens.dart';

/// Single curated on-device LiteRT-LM vision model tile with accessible
/// progress announcement and download/use/delete actions.
class SettingsAiDownloadTile extends StatelessWidget {
  const SettingsAiDownloadTile({
    super.key,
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
                  borderRadius: ObservatoryRadius.pill,
                ),
                child: Text(
                  isActive
                      ? 'Ready'
                      : (entry.installed ? 'Installed' : model.sizeLabel),
                  style: ObservatoryType.mono(
                    context,
                    size: 11,
                    weight: FontWeight.w600,
                    color: entry.installed ? c.calm : c.inkMuted,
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
                    borderRadius: ObservatoryRadius.pill,
                    child: LinearProgressIndicator(
                      value: progressPercent > 0 ? progressPercent / 100 : null,
                      minHeight: 6,
                      semanticsLabel: 'Downloading ${model.name}',
                      semanticsValue: '$progressPercent%',
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  '$progressPercent%',
                  style: ObservatoryType.mono(
                    context,
                    size: 12,
                    weight: FontWeight.w600,
                    color: c.ink,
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
