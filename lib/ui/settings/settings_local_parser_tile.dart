import 'package:flutter/material.dart';

import '../../core/ai/local_parser_service.dart';
import '../../theme/tokens.dart';

/// Single curated local GGUF parser tier tile with explicit selection pill,
/// accessible progress indicator, and import/select/delete controls.
class SettingsLocalParserTile extends StatelessWidget {
  const SettingsLocalParserTile({
    super.key,
    required this.entry,
    required this.isSelected,
    required this.isBusy,
    required this.anyBusy,
    required this.onSelect,
    required this.onImport,
    required this.onDelete,
  });

  final LocalParserInstallState entry;
  final bool isSelected;
  final bool isBusy;
  final bool anyBusy;
  final VoidCallback onSelect;
  final VoidCallback onImport;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final model = entry.model;
    final badgeText = entry.installed
        ? (isSelected ? 'Selected · Stored' : 'Stored')
        : (isSelected ? 'Selected · ${model.sizeLabel}' : model.sizeLabel);

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isSelected ? c.accentSoft : c.surfaceElevated,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(
          color: isSelected ? c.accent.withValues(alpha: 0.55) : c.hairline,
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
                    fontSize: 13.2,
                    fontWeight: FontWeight.w600,
                    color: c.ink,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 2.5,
                ),
                decoration: BoxDecoration(
                  color: (entry.installed ? c.calm : c.inkMuted)
                      .withValues(alpha: 0.13),
                  borderRadius: ObservatoryRadius.pill,
                ),
                child: Text(
                  badgeText,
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
          const SizedBox(height: 8),
          if (isBusy)
            ClipRRect(
              borderRadius: ObservatoryRadius.pill,
              child: LinearProgressIndicator(
                minHeight: 6,
                semanticsLabel: 'Updating ${model.name}',
              ),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (!isSelected)
                  FilledButton.tonalIcon(
                    onPressed: anyBusy ? null : onSelect,
                    icon: const Icon(Icons.check_circle_outline, size: 16),
                    label: const Text('Use tier'),
                  ),
                OutlinedButton.icon(
                  onPressed: anyBusy ? null : onImport,
                  icon: const Icon(Icons.folder_open_rounded, size: 16),
                  label: Text(
                    entry.installed ? 'Replace .gguf' : 'Import .gguf',
                  ),
                ),
                if (entry.installed)
                  OutlinedButton.icon(
                    onPressed: anyBusy ? null : onDelete,
                    icon: const Icon(Icons.delete_outline_rounded, size: 16),
                    label: const Text('Delete'),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
