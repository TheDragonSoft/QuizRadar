import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../theme/celestial_sky.dart';
import '../../theme/tokens.dart';

/// Shared live miniature Radar preview card shown on Desktop & Tablet onboarding.
class OnboardingLiveRadarPreview extends StatelessWidget {
  const OnboardingLiveRadarPreview({super.key, required this.term, required this.themeMode});

  final String term;
  final AppThemeMode themeMode;

  @override
  Widget build(BuildContext context) {
    final isDark = themeMode != AppThemeMode.solarDawn;
    final dark = ObservatoryColors.obsidianNight;
    final dawn = ObservatoryColors.solarDawn;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: ObservatoryRadius.sheet,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? [dark.surfaceElevated.withValues(alpha: 0.90), dark.skyBottom.withValues(alpha: 0.90)]
              : [dawn.accent, Color.lerp(dawn.accent, Colors.black, 0.45)!],
        ),
        border: Border.all(color: Colors.white.withValues(alpha: isDark ? 0.14 : 0.22)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: const BoxDecoration(color: ObservatorySkyTokens.goldPillFill, borderRadius: ObservatoryRadius.pill),
                child: const Text('Next up', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: ObservatorySkyTokens.goldPillInk)),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(term, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Color.lerp(dark.accent, Colors.white, 0.55)!)),
              ),
              Text(themeMode.label, style: ObservatoryType.mono(context, size: 10.5, color: ObservatorySkyTokens.goldSoftText, weight: FontWeight.w700)),
            ],
          ),
          const SizedBox(height: 10),
          const Text(
            'Your calm exam & class command deck',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Colors.white),
          ),
          const SizedBox(height: 4),
          Text(
            'Side-by-side conflict checks · Week A/B grid · Honest What-If grades',
            style: ObservatoryType.mono(context, size: 11, color: dark.inkSecondary),
          ),
        ],
      ),
    );
  }
}

/// Shared step badge pill for Desktop & Tablet horizontal constellation stepper.
class OnboardingStepDot extends StatelessWidget {
  const OnboardingStepDot({super.key, required this.index, required this.label, required this.active, required this.done});

  final int index;
  final String label;
  final bool active, done;

  @override
  Widget build(BuildContext context) {
    final dark = ObservatoryColors.obsidianNight;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 22,
          height: 22,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: done
                ? dark.calm
                : (active ? ObservatorySkyTokens.goldPillFill : Colors.white.withValues(alpha: 0.16)),
          ),
          child: done
              ? const Icon(Icons.check_rounded, size: 13, color: ObservatorySkyTokens.goldPillInk)
              : Text(
                  '${index + 1}',
                  style: ObservatoryType.mono(
                    context,
                    size: 10.5,
                    weight: FontWeight.w800,
                    color: active ? ObservatorySkyTokens.goldPillInk : Colors.white,
                  ),
                ),
        ),
        const SizedBox(width: 7),
        Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            color: active || done ? Colors.white : Colors.white.withValues(alpha: 0.65),
          ),
        ),
      ],
    );
  }
}

/// Tablet Full-Screen Starry Observatory Deck (`600..959px`).
class OnboardingTabletChrome extends StatelessWidget {
  const OnboardingTabletChrome({
    super.key, required this.step, required this.themeMode,
    required this.termPreview, required this.stepTitles, required this.child,
  });

  final int step;
  final AppThemeMode themeMode;
  final String termPreview;
  final List<String> stepTitles;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final dark = ObservatoryColors.obsidianNight;
    final isDark = themeMode != AppThemeMode.solarDawn;
    final term = termPreview.trim().isEmpty ? 'Spring 2027' : termPreview.trim();

    return SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 700),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    ObservatoryEmblem(mode: themeMode, size: 34, onDarkSky: true),
                    const SizedBox(width: 11),
                    Text('QuizRadar', style: ObservatoryType.display(context, size: 24, color: Colors.white)),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: isDark ? 0.5 : 0.22),
                        borderRadius: ObservatoryRadius.pill,
                        border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
                      ),
                      child: Text('Step ${step + 1} of 3', style: ObservatoryType.mono(context, size: 11, color: Colors.white, weight: FontWeight.w700)),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: isDark ? 0.52 : 0.22),
                    borderRadius: ObservatoryRadius.sheet,
                    border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
                  ),
                  child: Row(
                    children: [
                      for (var i = 0; i < stepTitles.length; i++) ...[
                        if (i > 0) Expanded(child: Container(height: 1.5, margin: const EdgeInsets.symmetric(horizontal: 8), color: Colors.white.withValues(alpha: i <= step ? 0.65 : 0.22))),
                        OnboardingStepDot(index: i, label: stepTitles[i], active: i == step, done: i < step),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                OnboardingLiveRadarPreview(term: term, themeMode: themeMode),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(26),
                  decoration: BoxDecoration(
                    color: isDark ? dark.surface.withValues(alpha: 0.92) : c.surface.withValues(alpha: 0.96),
                    borderRadius: ObservatoryRadius.sheet,
                    border: Border.all(color: isDark ? dark.dockBorder : c.hairline),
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

/// Mobile Full-Screen Celestial Observatory Onboarding (`< 600px`).
class OnboardingMobileChrome extends StatelessWidget {
  const OnboardingMobileChrome({
    super.key, required this.step, required this.themeMode,
    required this.termPreview, required this.child,
  });

  final int step;
  final AppThemeMode themeMode;
  final String termPreview;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final dark = ObservatoryColors.obsidianNight;
    final isDawn = themeMode == AppThemeMode.solarDawn;
    final fg = ObservatorySkyTokens.headerForeground(themeMode);
    final topPad = MediaQuery.paddingOf(context).top;
    final progressDuration = ObservatoryMotion.resolve(context, ObservatoryMotion.standard);

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(18, topPad + 18, 18, MediaQuery.paddingOf(context).bottom + 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ObservatoryEmblem(mode: themeMode, size: 34, onDarkSky: !isDawn),
              const SizedBox(width: 10),
              Expanded(child: Text('QuizRadar', style: ObservatoryType.display(context, size: 23, color: fg))),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4.5),
                decoration: BoxDecoration(
                  color: ObservatorySkyTokens.headerPillFill(themeMode),
                  borderRadius: ObservatoryRadius.pill,
                  border: Border.all(color: ObservatorySkyTokens.headerPillBorder(themeMode)),
                ),
                child: Text('Step ${step + 1} / 3', style: ObservatoryType.mono(context, size: 11, color: fg, weight: FontWeight.w700)),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            'Every quiz and deadline, in one calm view.',
            style: ObservatoryType.display(context, size: 22, color: fg).copyWith(height: 1.2),
          ),
          const SizedBox(height: 6),
          Text(
            'Syncs Moodle, Gmail, ICS, and your timetable locally on this device.',
            style: TextStyle(fontSize: 13, height: 1.4, color: isDawn ? c.inkSecondary : dark.inkSecondary),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              for (var i = 0; i < 3; i++)
                Expanded(
                  child: AnimatedContainer(
                    duration: progressDuration,
                    curve: ObservatoryMotion.springCurve,
                    height: 4,
                    margin: EdgeInsets.only(right: i < 2 ? 7 : 0),
                    decoration: BoxDecoration(
                      borderRadius: ObservatoryRadius.pill,
                      color: i <= step
                          ? (isDawn ? c.solarGold : ObservatorySkyTokens.goldPillFill)
                          : (isDawn ? c.hairlineStrong : Colors.white.withValues(alpha: 0.24)),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: isDawn ? c.surface : dark.surface.withValues(alpha: 0.94),
              borderRadius: ObservatoryRadius.sheet,
              border: Border.all(color: isDawn ? c.hairline : dark.dockBorder),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDawn ? 0.06 : 0.50),
                  blurRadius: 24,
                  offset: const Offset(0, 12),
                ),
              ],
            ),
            child: child,
          ),
        ],
      ),
    );
  }
}
