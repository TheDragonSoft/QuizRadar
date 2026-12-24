import 'package:flutter/material.dart';

import '../core/models/models.dart';
import 'celestial_sky_painters.dart';
import 'tokens.dart';

export 'ambient_starfield.dart';
export 'radar_emblem_painter.dart';

/// Celestial Observatory hero backdrop with single reduced-motion-safe
/// `AnimationController`, isolated `RepaintBoundary`, and refined optical depth.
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
    duration: const Duration(seconds: 12),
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
      AppThemeMode.solarDawn => c.accent.withValues(alpha: 0.32),
      AppThemeMode.obsidianNight => c.accent.withValues(alpha: 0.42),
      AppThemeMode.pitchBlack => Colors.white.withValues(alpha: 0.14),
    };
    final shadow = switch (widget.mode) {
      AppThemeMode.solarDawn => const [
          BoxShadow(color: Color(0x280F172A), blurRadius: 18, offset: Offset(0, 6)),
        ],
      AppThemeMode.obsidianNight => const [
          BoxShadow(color: Color(0x40020617), blurRadius: 20, offset: Offset(0, 6)),
        ],
      AppThemeMode.pitchBlack => const [
          BoxShadow(color: Color(0x66000000), blurRadius: 16, offset: Offset(0, 4)),
        ],
    };

    return DecoratedBox(
      decoration: BoxDecoration(borderRadius: widget.borderRadius, boxShadow: shadow),
      child: ClipRRect(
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
                          painter: CelestialSkyPainter(
                            mode: widget.mode,
                            phase: 0.24,
                            reducedMotion: true,
                          ),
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
      ),
    );
  }
}
