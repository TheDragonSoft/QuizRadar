import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../theme/celestial_sky.dart';
import '../../theme/tokens.dart';
import 'onboarding_cosmos.dart';
import 'onboarding_mobile_tablet_chrome.dart';

/// Adaptive 3-tier Full-Screen Starry Observatory Onboarding chrome for
/// Desktop (`>= 960px`), Tablet (`600..959px`), and Mobile (`< 600px`).
class OnboardingScaffold extends StatelessWidget {
  const OnboardingScaffold({
    super.key,
    required this.step,
    required this.themeMode,
    this.termPreview = '',
    this.termListenable,
    required this.child,
  });

  final int step;
  final AppThemeMode themeMode;
  final String termPreview;
  final ValueListenable<TextEditingValue>? termListenable;
  final Widget child;

  static const _stepTitles = ['Term & Theme', 'Campus Sources', 'Launch Radar'];

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final isDesktop = width >= 960;
    final isTablet = width >= 600 && !isDesktop;

    return Scaffold(
      backgroundColor: context.obs.canvas,
      body: ObservatoryCosmosBackdrop(
        mode: themeMode,
        child: isDesktop
            ? _DesktopCosmosStage(step: step, themeMode: themeMode, termPreview: termPreview, termListenable: termListenable, stepTitles: _stepTitles, child: child)
            : isTablet
                ? OnboardingTabletChrome(step: step, themeMode: themeMode, termPreview: termPreview, termListenable: termListenable, stepTitles: _stepTitles, child: child)
                : OnboardingMobileChrome(step: step, themeMode: themeMode, termPreview: termPreview, child: child),
      ),
    );
  }
}

class _DesktopCosmosStage extends StatelessWidget {
  const _DesktopCosmosStage({
    required this.step,
    required this.themeMode,
    required this.termPreview,
    this.termListenable,
    required this.stepTitles,
    required this.child,
  });

  final int step;
  final AppThemeMode themeMode;
  final String termPreview;
  final ValueListenable<TextEditingValue>? termListenable;
  final List<String> stepTitles;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final isDark = themeMode != AppThemeMode.solarDawn;

    return SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(36, 22, 36, 8),
            child: Row(
              children: [
                ObservatoryEmblem(mode: themeMode, size: 32, onDarkSky: true),
                const SizedBox(width: 11),
                Text('QuizRadar', style: ObservatoryType.display(context, size: 22, color: Colors.white)),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: isDark ? 0.55 : 0.22),
                    borderRadius: ObservatoryRadius.pill,
                    border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < stepTitles.length; i++) ...[
                        if (i > 0)
                          Container(
                            width: 24,
                            height: 1.5,
                            margin: const EdgeInsets.symmetric(horizontal: 10),
                            color: Colors.white.withValues(alpha: i <= step ? 0.65 : 0.20),
                          ),
                        OnboardingStepDot(index: i, label: stepTitles[i], active: i == step, done: i < step),
                      ],
                    ],
                  ),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.18),
                    borderRadius: ObservatoryRadius.pill,
                    border: Border.all(color: Colors.white.withValues(alpha: 0.15)),
                  ),
                  child: Text(
                    'Step ${step + 1} of 3',
                    style: ObservatoryType.mono(context, size: 11, weight: FontWeight.w700, color: Colors.white),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(44, 18, 44, 34),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1120),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        flex: 11,
                        child: _EditorialStoryColumn(
                          termPreview: termPreview,
                          termListenable: termListenable,
                          themeMode: themeMode,
                        ),
                      ),
                      const SizedBox(width: 52),
                      Expanded(
                        flex: 12,
                        child: Container(
                          padding: const EdgeInsets.all(28),
                          decoration: BoxDecoration(
                            color: isDark
                                ? ObservatoryColors.obsidianNight.surface.withValues(alpha: 0.92)
                                : c.surface.withValues(alpha: 0.96),
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(
                              color: isDark ? ObservatoryColors.obsidianNight.hairlineStrong : c.hairline,
                              width: 1.1,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: isDark ? 0.55 : 0.10),
                                blurRadius: 36,
                                offset: const Offset(0, 18),
                              ),
                            ],
                          ),
                          child: child,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EditorialStoryColumn extends StatelessWidget {
  const _EditorialStoryColumn({
    required this.termPreview,
    this.termListenable,
    required this.themeMode,
  });

  final String termPreview;
  final ValueListenable<TextEditingValue>? termListenable;
  final AppThemeMode themeMode;

  @override
  Widget build(BuildContext context) {
    final isDark = themeMode != AppThemeMode.solarDawn;
    final dark = ObservatoryColors.obsidianNight;
    final dawn = ObservatoryColors.solarDawn;
    const headColor = Colors.white;
    final subColor = isDark ? dark.inkSecondary : Colors.white.withValues(alpha: 0.88);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(
            color: (isDark ? dawn.accent : Colors.white).withValues(alpha: isDark ? 0.35 : 0.82),
            borderRadius: ObservatoryRadius.pill,
            border: Border.all(color: (isDark ? dark.accent : dawn.accent).withValues(alpha: 0.35)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.auto_awesome_rounded, size: 13, color: dark.solarGold),
              const SizedBox(width: 7),
              Text(
                'Celestial Observatory · Local-First',
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: isDark ? dark.accent : dawn.accent),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        Text(
          'Every exam, class, and conflict — locked on your radar.',
          style: ObservatoryType.display(context, size: 36, color: headColor).copyWith(height: 1.14, letterSpacing: -0.9),
        ),
        const SizedBox(height: 14),
        Text(
          'Reconciles Moodle deadlines, professor Gmail updates, ICS feeds, and offline timetable scans into one calm local database.',
          style: TextStyle(fontSize: 15, height: 1.55, color: subColor),
        ),
        const SizedBox(height: 26),
        if (termListenable != null)
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: termListenable!,
            builder: (_, val, __) {
              final t = val.text.trim().isEmpty ? 'Spring 2027' : val.text.trim();
              return OnboardingLiveRadarPreview(term: t, themeMode: themeMode);
            },
          )
        else
          OnboardingLiveRadarPreview(
            term: termPreview.trim().isEmpty ? 'Spring 2027' : termPreview.trim(),
            themeMode: themeMode,
          ),
        const SizedBox(height: 18),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _TrustChip(label: 'Stored locally on device', isDark: isDark),
            _TrustChip(label: 'Protected in system keychain', isDark: isDark),
            _TrustChip(label: 'Zero cloud account', isDark: isDark),
          ],
        ),
      ],
    );
  }
}

class _TrustChip extends StatelessWidget {
  const _TrustChip({required this.label, required this.isDark});
  final String label;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final dark = ObservatoryColors.obsidianNight;
    final dawn = ObservatoryColors.solarDawn;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      decoration: BoxDecoration(
        color: isDark ? dark.surface.withValues(alpha: 0.80) : Colors.white.withValues(alpha: 0.78),
        borderRadius: ObservatoryRadius.pill,
        border: Border.all(color: isDark ? dark.hairlineStrong : dawn.hairlineStrong),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.verified_user_rounded, size: 13, color: dark.calm),
          const SizedBox(width: 6),
          Text(label, style: ObservatoryType.mono(context, size: 11, color: isDark ? dark.inkSecondary : dawn.inkSecondary)),
        ],
      ),
    );
  }
}
