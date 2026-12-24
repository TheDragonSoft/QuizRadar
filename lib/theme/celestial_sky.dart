import 'package:flutter/material.dart';

import '../core/models/models.dart';
import 'celestial_sky_painters.dart';
import 'tokens.dart';

/// Custom-drawn geometric Observatory brand emblem (astrolabe ring + Polaris star).
class ObservatoryEmblem extends StatelessWidget {
  const ObservatoryEmblem({
    super.key,
    required this.mode,
    this.size = 24,
    this.onDarkSky = false,
  });

  final AppThemeMode mode;
  final double size;
  final bool onDarkSky;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final starColor = onDarkSky
        ? ObservatoryColors.obsidianNight.solarGold
        : mode == AppThemeMode.solarDawn
            ? c.solarGold
            : c.accent;
    final ringColor = onDarkSky
        ? Colors.white.withValues(alpha: 0.45)
        : c.accent.withValues(alpha: 0.55);
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: EmblemPainter(ringColor: ringColor, star: starColor),
      ),
    );
  }
}

/// Restrained Celestial Observatory hero backdrop with reduced-motion support
/// and isolated `RepaintBoundary` (`05-DESIGN-AND-BRAND.md`).
class CelestialSky extends StatefulWidget {
  const CelestialSky({
    super.key,
    required this.mode,
    required this.child,
    this.borderRadius = ObservatoryRadius.sheet,
  });

  final AppThemeMode mode;
  final Widget child;
  final BorderRadius borderRadius;

  @override
  State<CelestialSky> createState() => _CelestialSkyState();
}

class _CelestialSkyState extends State<CelestialSky>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 8),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reducedMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reducedMotion) {
      if (_controller.isAnimating) _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final reducedMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final borderCol = switch (widget.mode) {
      AppThemeMode.solarDawn => c.accent.withValues(alpha: 0.35),
      AppThemeMode.obsidianNight => c.accent.withValues(alpha: 0.42),
      AppThemeMode.pitchBlack => c.hairlineStrong,
    };

    return ClipRRect(
      borderRadius: widget.borderRadius,
      child: Container(
        foregroundDecoration: BoxDecoration(
          borderRadius: widget.borderRadius,
          border: Border.all(color: borderCol, width: 1),
        ),
        child: Stack(
          children: [
            Positioned.fill(
              child: RepaintBoundary(
                child: reducedMotion
                    ? CustomPaint(
                        painter: CelestialSkyPainter(mode: widget.mode, phase: 0.32),
                      )
                    : AnimatedBuilder(
                        animation: _controller,
                        builder: (_, __) => CustomPaint(
                          painter: CelestialSkyPainter(
                            mode: widget.mode,
                            phase: _controller.value,
                          ),
                        ),
                      ),
              ),
            ),
            Material(type: MaterialType.transparency, child: widget.child),
          ],
        ),
      ),
    );
  }
}
