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
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: isDark
            ? const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xE60E1830), Color(0xE6070B14)],
              )
            : const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF1E3A8A), Color(0xFF172554)],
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
                decoration: BoxDecoration(color: const Color(0xFFF59E0B), borderRadius: BorderRadius.circular(999)),
                child: const Text('NEXT UP', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Color(0xFF090D16))),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  term,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Color(0xFFBFDBFE)),
                ),
              ),
              Text(themeMode.label, style: ObservatoryType.mono(context, size: 10.5, color: const Color(0xFFFCD34D), weight: FontWeight.w700)),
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
            style: ObservatoryType.mono(context, size: 11, color: const Color(0xFFCBD5E1)),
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
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 22,
        height: 22,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: done ? const Color(0xFF10B981) : (active ? const Color(0xFFF59E0B) : Colors.white.withValues(alpha: 0.16)),
        ),
        child: done
            ? const Icon(Icons.check_rounded, size: 13, color: Colors.white)
            : Text(
                '${index + 1}',
                style: ObservatoryType.mono(context, size: 10.5, weight: FontWeight.w800, color: active ? const Color(0xFF090D16) : Colors.white),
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
                        borderRadius: BorderRadius.circular(999),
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
                    borderRadius: BorderRadius.circular(16),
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
                    color: isDark ? const Color(0xEB080C16) : c.surface.withValues(alpha: 0.96),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: isDark ? const Color(0xFF1F2D48) : c.hairline),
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

/// Mobile Full-Screen Starry Observatory Onboarding (`< 600px`).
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
    final isDark = themeMode != AppThemeMode.solarDawn;
    final topPad = MediaQuery.paddingOf(context).top;

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(18, topPad + 18, 18, MediaQuery.paddingOf(context).bottom + 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ObservatoryEmblem(mode: themeMode, size: 34, onDarkSky: true),
              const SizedBox(width: 10),
              Expanded(
                child: Text('QuizRadar', style: ObservatoryType.display(context, size: 23, color: Colors.white)),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4.5),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: isDark ? 0.50 : 0.22),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.20)),
                ),
                child: Text(
                  'Step ${step + 1} / 3',
                  style: ObservatoryType.mono(context, size: 11, color: Colors.white, weight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            'Every exam & class — locked on your radar.',
            style: ObservatoryType.display(context, size: 22, color: Colors.white).copyWith(height: 1.2),
          ),
          const SizedBox(height: 6),
          Text(
            'Local-first Moodle, Gmail, ICS, and offline timetable sync.',
            style: TextStyle(fontSize: 13, color: Colors.white.withValues(alpha: 0.80)),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              for (var i = 0; i < 3; i++)
                Expanded(
                  child: Container(
                    height: 4,
                    margin: EdgeInsets.only(right: i < 2 ? 7 : 0),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(999),
                      color: i <= step ? const Color(0xFFF59E0B) : Colors.white.withValues(alpha: 0.24),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xEB080C16) : c.surface.withValues(alpha: 0.96),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: isDark ? const Color(0xFF1F2D48) : c.hairline),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.50 : 0.08),
                  blurRadius: 28,
                  offset: const Offset(0, 14),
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
