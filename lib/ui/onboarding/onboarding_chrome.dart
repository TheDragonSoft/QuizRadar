import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../theme/celestial_sky.dart';
import '../../theme/tokens.dart';
import 'onboarding_mobile_tablet_chrome.dart';

/// Adaptive 3-tier Onboarding chrome matching Desktop Lunar Observatory
/// (`>= 960px`), Tablet Canopy Deck (`600..959px`), and Mobile Starry Sky (`< 600px`).
class OnboardingScaffold extends StatelessWidget {
  const OnboardingScaffold({
    super.key,
    required this.step,
    required this.themeMode,
    required this.termPreview,
    required this.child,
  });

  final int step;
  final AppThemeMode themeMode;
  final String termPreview;
  final Widget child;

  static const _stepTitles = ['Term & Theme', 'Campus Sources', 'Launch Radar'];

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final width = MediaQuery.sizeOf(context).width;
    final isDesktop = width >= 960;
    final isTablet = width >= 600 && !isDesktop;

    return Scaffold(
      backgroundColor: c.canvas,
      body: AmbientObservatoryBackdrop(
        mode: themeMode,
        child: isDesktop
            ? _DesktopSplitChrome(
                step: step,
                themeMode: themeMode,
                termPreview: termPreview,
                stepTitles: _stepTitles,
                child: child,
              )
            : isTablet
                ? OnboardingTabletChrome(step: step, themeMode: themeMode, stepTitles: _stepTitles, child: child)
                : OnboardingMobileChrome(step: step, themeMode: themeMode, child: child),
      ),
    );
  }
}

class _DesktopSplitChrome extends StatelessWidget {
  const _DesktopSplitChrome({
    required this.step,
    required this.themeMode,
    required this.termPreview,
    required this.stepTitles,
    required this.child,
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
    final term = termPreview.trim().isEmpty ? 'Current Semester' : termPreview.trim();

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: 410,
          child: CelestialSky(
            mode: themeMode,
            borderRadius: BorderRadius.zero,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(34, 34, 34, 28),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        ObservatoryEmblem(mode: themeMode, size: 36, onDarkSky: true),
                        const SizedBox(width: 12),
                        Text('QuizRadar', style: ObservatoryType.display(context, size: 25, color: Colors.white)),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Every exam, class, and conflict — locked on your radar.',
                      style: ObservatoryType.display(context, size: 22, color: Colors.white).copyWith(height: 1.25),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Reconciles Moodle, Gmail, ICS feeds, and offline timetable scans into one local SQLite database.',
                      style: TextStyle(fontSize: 13.5, height: 1.5, color: Colors.white.withValues(alpha: 0.78)),
                    ),
                    const SizedBox(height: 28),
                    for (var i = 0; i < stepTitles.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: _ConstellationStepRow(index: i, title: stepTitles[i], active: i == step, done: i < step),
                      ),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: isDark ? 0.42 : 0.24),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
                      ),
                      child: Row(
                        children: [
                          Container(width: 10, height: 10, decoration: const BoxDecoration(color: Color(0xFFF59E0B), shape: BoxShape.circle)),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(term, maxLines: 1, overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: Colors.white)),
                                Text('${themeMode.label} · Local-first · Zero cloud', maxLines: 1, overflow: TextOverflow.ellipsis,
                                    style: ObservatoryType.mono(context, size: 11, color: Colors.white.withValues(alpha: 0.72))),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        VerticalDivider(width: 1, thickness: 1, color: c.hairline),
        Expanded(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 32),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 500),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: c.accentSoft,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: c.accent.withValues(alpha: 0.3)),
                        ),
                        child: Text('Step ${step + 1} of 3', style: ObservatoryType.mono(context, size: 11, weight: FontWeight.w700, color: c.accent)),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(20), border: Border.all(color: c.hairline)),
                      child: child,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ConstellationStepRow extends StatelessWidget {
  const _ConstellationStepRow({required this.index, required this.title, required this.active, required this.done});

  final int index;
  final String title;
  final bool active, done;

  @override
  Widget build(BuildContext context) {
    final badgeBg = done ? const Color(0xFF10B981) : (active ? const Color(0xFFF59E0B) : Colors.white.withValues(alpha: 0.12));
    return Row(
      children: [
        Container(
          width: 26,
          height: 26,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: badgeBg, shape: BoxShape.circle),
          child: done
              ? const Icon(Icons.check_rounded, size: 15, color: Colors.white)
              : Text('${index + 1}', style: ObservatoryType.mono(context, size: 11.5, weight: FontWeight.w800, color: active ? const Color(0xFF090D16) : Colors.white)),
        ),
        const SizedBox(width: 12),
        Text(
          title,
          style: TextStyle(fontSize: 14, fontWeight: active ? FontWeight.w700 : FontWeight.w500, color: active || done ? Colors.white : Colors.white.withValues(alpha: 0.62)),
        ),
      ],
    );
  }
}
