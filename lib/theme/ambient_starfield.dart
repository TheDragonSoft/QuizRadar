import 'package:flutter/material.dart';

import '../core/models/models.dart';
import 'celestial_sky_stars.dart';

/// 100% static full-viewport ambient starfield layered behind `AppShell` in
/// Pitch Black and Obsidian Night (`05-DESIGN-AND-BRAND.md`).
///
/// Uses zero `AnimationController`s and isolates paint via `RepaintBoundary` +
/// `IgnorePointer`, keeping foreground cards opaque and WCAG AA crisp.
class AmbientObservatoryBackdrop extends StatelessWidget {
  const AmbientObservatoryBackdrop({
    super.key,
    required this.mode,
    required this.child,
  });

  final AppThemeMode mode;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (mode == AppThemeMode.solarDawn) return child;
    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(painter: _AmbientStarfieldPainter(mode: mode)),
            ),
          ),
        ),
        child,
      ],
    );
  }
}

class _AmbientStarfieldPainter extends CustomPainter {
  const _AmbientStarfieldPainter({required this.mode});

  final AppThemeMode mode;

  @override
  void paint(Canvas canvas, Size size) {
    final isPitch = mode == AppThemeMode.pitchBlack;
    // Ultra-subtle deep zenith nebulae
    final topRight = Offset(size.width * 0.85, size.height * 0.12);
    final r1 = size.width * 0.45;
    canvas.drawCircle(
      topRight,
      r1,
      Paint()
        ..shader = RadialGradient(
          colors: isPitch
              ? const [Color(0x1E1E1B4B), Color(0x00000000)]
              : const [Color(0x181D4ED8), Color(0x00000000)],
        ).createShader(Rect.fromCircle(center: topRight, radius: r1)),
    );

    final bottomLeft = Offset(size.width * 0.16, size.height * 0.84);
    final r2 = size.width * 0.38;
    canvas.drawCircle(
      bottomLeft,
      r2,
      Paint()
        ..shader = RadialGradient(
          colors: isPitch
              ? const [Color(0x14172554), Color(0x00000000)]
              : const [Color(0x10312E81), Color(0x00000000)],
        ).createShader(Rect.fromCircle(center: bottomLeft, radius: r2)),
    );

    // 60 static gold & cool-white micro-stars at Design Council alpha ceiling
    final minAlpha = isPitch ? 0.08 : 0.05;
    final maxAlpha = isPitch ? 0.20 : 0.12;
    for (final s in kAmbientStars) {
      final a = (minAlpha + (s.baseAlpha - 0.55) / 0.45 * (maxAlpha - minAlpha))
          .clamp(minAlpha, maxAlpha);
      final pos = Offset(s.x * size.width, s.y * size.height);
      final color = s.warmGold
          ? Color.fromRGBO(254, 240, 138, a)
          : Color.fromRGBO(226, 232, 240, a);
      canvas.drawCircle(pos, s.radius * 2.1, Paint()..color = color.withValues(alpha: a * 0.35));
      canvas.drawCircle(pos, s.radius, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(covariant _AmbientStarfieldPainter old) => old.mode != mode;
}
