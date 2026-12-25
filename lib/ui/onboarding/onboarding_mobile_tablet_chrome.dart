import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../theme/celestial_sky.dart';
import '../../theme/tokens.dart';

/// Tablet Observatory Canopy Deck (`600..959px`) for Onboarding.
class OnboardingTabletChrome extends StatelessWidget {
  const OnboardingTabletChrome({
    super.key,
    required this.step,
    required this.themeMode,
    required this.stepTitles,
    required this.child,
  });

  final int step;
  final AppThemeMode themeMode;
  final List<String> stepTitles;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 660),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                CelestialSky(
                  mode: themeMode,
                  borderRadius: BorderRadius.circular(22),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 22, 24, 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            ObservatoryEmblem(mode: themeMode, size: 32, onDarkSky: true),
                            const SizedBox(width: 11),
                            Expanded(
                              child: Text('QuizRadar', style: ObservatoryType.display(context, size: 24, color: Colors.white)),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text('Step ${step + 1} of 3', style: ObservatoryType.mono(context, size: 11, color: Colors.white)),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            for (var i = 0; i < stepTitles.length; i++) ...[
                              if (i > 0)
                                Expanded(
                                  child: Container(
                                    height: 1.5,
                                    margin: const EdgeInsets.symmetric(horizontal: 8),
                                    color: Colors.white.withValues(alpha: i <= step ? 0.65 : 0.22),
                                  ),
                                ),
                              _MiniStepChip(index: i, label: stepTitles[i], active: i == step, done: i < step),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: c.surface,
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(color: c.hairline),
                  ),
                  child: child,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Mobile Starry Sky Canopy (`< 600px`) for Onboarding with seamless 4-stop fade.
class OnboardingMobileChrome extends StatelessWidget {
  const OnboardingMobileChrome({super.key, required this.step, required this.themeMode, required this.child});

  final int step;
  final AppThemeMode themeMode;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final isDark = themeMode != AppThemeMode.solarDawn;
    final topPad = MediaQuery.paddingOf(context).top;

    return SingleChildScrollView(
      padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: EdgeInsets.fromLTRB(20, topPad + 16, 20, 28),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const [0.0, 0.50, 0.80, 1.0],
                colors: isDark
                    ? const [Color(0xFF0A142E), Color(0xFF060B18), Color(0xFF020408), Color(0xFF000000)]
                    : [const Color(0xFF1D4ED8), const Color(0xFF2563EB), c.canvas.withValues(alpha: 0.72), c.canvas],
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    ObservatoryEmblem(mode: themeMode, size: 30, onDarkSky: true),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text('QuizRadar', style: ObservatoryType.display(context, size: 22, color: Colors.white)),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        'Step ${step + 1} / 3',
                        style: ObservatoryType.mono(context, size: 11, color: Colors.white, weight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    for (var i = 0; i < 3; i++)
                      Expanded(
                        child: Container(
                          height: 4,
                          margin: EdgeInsets.only(right: i < 2 ? 6 : 0),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(999),
                            color: i <= step ? const Color(0xFFF59E0B) : Colors.white.withValues(alpha: 0.24),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: c.surface,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: c.hairline),
              ),
              child: child,
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniStepChip extends StatelessWidget {
  const _MiniStepChip({required this.index, required this.label, required this.active, required this.done});

  final int index;
  final String label;
  final bool active, done;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 20,
        height: 20,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: done ? const Color(0xFF10B981) : (active ? const Color(0xFFF59E0B) : Colors.white.withValues(alpha: 0.16)),
        ),
        child: done
            ? const Icon(Icons.check_rounded, size: 12, color: Colors.white)
            : Text(
                '${index + 1}',
                style: ObservatoryType.mono(context, size: 10, weight: FontWeight.w800, color: active ? const Color(0xFF090D16) : Colors.white),
              ),
      ),
      const SizedBox(width: 6),
      Text(
        label,
        style: TextStyle(fontSize: 12, fontWeight: active ? FontWeight.w700 : FontWeight.w500, color: active || done ? Colors.white : Colors.white.withValues(alpha: 0.65)),
      ),
    ],
  );
}
