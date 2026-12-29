import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../theme/celestial_sky_painters.dart';
import '../../theme/tokens.dart';
import '../shared/observatory_ui.dart';

/// Celestial Observatory 2-theme visual picker card (`Solar Dawn` & `Obsidian Night`)
/// with live miniature Sun / Starry Constellation sky previews.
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
                  if (i > 0) const SizedBox(width: 12),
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

  String get _subtitle => switch (mode) {
    AppThemeMode.solarDawn => 'Sunlit parchment sky',
    AppThemeMode.obsidianNight => 'Pure black starlight',
  };

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final p = ObservatoryColors.forMode(mode);

    return ObservatoryInteractiveCard(
      selected: selected,
      haptic: true,
      borderRadius: ObservatoryRadius.card,
      padding: const EdgeInsets.all(8),
      backgroundColor: c.surfaceElevated,
      selectedBackgroundColor: c.accentSoft,
      borderColor: borderColor,
      selectedBorderColor: c.accent,
      semanticLabel: '${mode.label} theme',
      semanticSelected: selected,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: ObservatoryRadius.chip,
            child: Container(
              height: 88,
              decoration: BoxDecoration(
                color: p.canvas,
                borderRadius: ObservatoryRadius.chip,
                border: Border.all(color: p.hairlineStrong),
              ),
              child: Column(
                children: [
                  SizedBox(
                    height: 36,
                    width: double.infinity,
                    child: RepaintBoundary(
                      child: CustomPaint(
                        painter: CelestialSkyPainter(
                          mode: mode,
                          phase: 0.24,
                          reducedMotion: true,
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: Row(
                        children: [
                          Container(
                            width: 24,
                            decoration: BoxDecoration(
                              color: p.rail,
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(color: p.hairline),
                            ),
                            padding: const EdgeInsets.all(4),
                            child: Column(
                              children: [
                                Container(
                                  height: 4,
                                  decoration: BoxDecoration(
                                    color: p.accent,
                                    borderRadius: BorderRadius.circular(2),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Container(
                                  height: 3,
                                  decoration: BoxDecoration(
                                    color: p.hairlineStrong,
                                    borderRadius: BorderRadius.circular(2),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Container(
                              decoration: BoxDecoration(
                                color: p.surface,
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(color: p.hairline),
                              ),
                              padding: const EdgeInsets.all(5),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Container(
                                    height: 4,
                                    width: 56,
                                    decoration: BoxDecoration(
                                      color: p.ink.withValues(alpha: 0.72),
                                      borderRadius: BorderRadius.circular(2),
                                    ),
                                  ),
                                  const SizedBox(height: 5),
                                  Container(
                                    height: 3,
                                    width: 36,
                                    decoration: BoxDecoration(
                                      color: p.inkMuted.withValues(alpha: 0.55),
                                      borderRadius: BorderRadius.circular(2),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  mode.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                    color: selected ? c.accent : c.ink,
                  ),
                ),
              ),
              if (selected) Icon(Icons.check_circle_rounded, size: 15, color: c.accent),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            _subtitle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, color: c.inkMuted),
          ),
        ],
      ),
    );
  }
}
