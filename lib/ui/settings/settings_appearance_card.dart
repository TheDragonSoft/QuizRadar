import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../theme/tokens.dart';

/// Celestial Observatory 3-theme visual picker card (`Solar Dawn`,
/// `Obsidian Night`, `Pitch Black`).
class SettingsAppearanceCard extends StatelessWidget {
  const SettingsAppearanceCard({
    super.key,
    required this.currentMode,
    required this.onSelect,
  });

  final AppThemeMode currentMode;
  final ValueChanged<AppThemeMode> onSelect;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return Card(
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
                    child: _ThemeTile(
                      mode: AppThemeMode.values[i],
                      selected: currentMode == AppThemeMode.values[i],
                      borderColor: currentMode == AppThemeMode.values[i]
                          ? c.accent
                          : c.hairlineStrong,
                      onTap: () => onSelect(AppThemeMode.values[i]),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ThemeTile extends StatelessWidget {
  const _ThemeTile({
    required this.mode,
    required this.selected,
    required this.borderColor,
    required this.onTap,
  });

  final AppThemeMode mode;
  final bool selected;
  final Color borderColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final p = ObservatoryColors.forMode(mode);
    return Semantics(
      button: true,
      selected: selected,
      label: '${mode.label} theme',
      child: Material(
        color: selected ? c.accentSoft : c.surfaceElevated,
        borderRadius: ObservatoryRadius.card,
        child: InkWell(
          onTap: onTap,
          borderRadius: ObservatoryRadius.card,
          child: Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              borderRadius: ObservatoryRadius.card,
              border: Border.all(color: borderColor, width: selected ? 1.8 : 1),
            ),
            child: Column(
              children: [
                Container(
                  height: 44,
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: p.canvas,
                    borderRadius: ObservatoryRadius.chip,
                    border: Border.all(color: p.hairline),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 12,
                        decoration: BoxDecoration(
                          color: p.accent,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Container(
                          decoration: BoxDecoration(
                            color: p.surface,
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(color: p.hairline),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    mode.label,
                    maxLines: 1,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: selected ? c.accent : c.ink,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
