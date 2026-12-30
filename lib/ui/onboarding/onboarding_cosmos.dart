import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../theme/tokens.dart';
import 'onboarding_mobile_cosmos_painter.dart';

/// Full-screen Celestial Observatory backdrop for Onboarding across Desktop,
/// Tablet, and Mobile.
class ObservatoryCosmosBackdrop extends StatelessWidget {
  const ObservatoryCosmosBackdrop({
    super.key,
    required this.mode,
    required this.child,
  });

  final AppThemeMode mode;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final isDark = mode != AppThemeMode.solarDawn;
    final isCompact = MediaQuery.sizeOf(context).width < 600;

    return Stack(
      fit: StackFit.expand,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: isCompact ? _mobileGradient(isDark) : _desktopGradient(isDark),
          ),
        ),
        Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: isCompact
                    ? MobileOnboardingCosmosPainter(isDark: isDark)
                    : _CosmosPainter(isDark: isDark),
              ),
            ),
          ),
        ),
        child,
      ],
    );
  }

  static LinearGradient _mobileGradient(bool isDark) => isDark
      ? const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: [0.0, 0.36, 0.72, 1.0],
          colors: [
            ObservatorySkyTokens.nightZenith,
            ObservatorySkyTokens.nightCosmos,
            ObservatorySkyTokens.nightZenith,
            ObservatorySkyTokens.nightZenith,
          ],
        )
      : LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0.0, 0.34, 0.64, 1.0],
          colors: [
            ObservatorySkyTokens.dawnZenith,
            ObservatorySkyTokens.dawnHorizon,
            ObservatoryColors.solarDawn.canvas,
            ObservatoryColors.solarDawn.canvas,
          ],
        );

  static LinearGradient _desktopGradient(bool isDark) => isDark
      ? const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: [0.0, 0.42, 0.78, 1.0],
          colors: [Color(0xFF060C1D), Color(0xFF030610), Color(0xFF010206), Color(0xFF000000)],
        )
      : const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: [0.0, 0.48, 0.78, 1.0],
          colors: [Color(0xFF132D72), Color(0xFF1E48AC), Color(0xFFD5E3FA), Color(0xFFF6F7F4)],
        );
}

class _CosmosPainter extends CustomPainter {
  const _CosmosPainter({required this.isDark});

  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final blueGlow = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.65, -0.78),
        radius: 0.95,
        colors: [
          (isDark ? const Color(0xFF2563EB) : const Color(0xFF60A5FA))
              .withValues(alpha: isDark ? 0.20 : 0.24),
          Colors.transparent,
        ],
      ).createShader(Rect.fromLTWH(0, 0, w, h));
    canvas.drawRect(Rect.fromLTWH(0, 0, w, h), blueGlow);

    final goldGlow = Paint()
      ..shader = RadialGradient(
        center: const Alignment(0.75, -0.55),
        radius: 0.72,
        colors: [
          const Color(0xFFFBBF24).withValues(alpha: isDark ? 0.14 : 0.26),
          Colors.transparent,
        ],
      ).createShader(Rect.fromLTWH(0, 0, w, h));
    canvas.drawRect(Rect.fromLTWH(0, 0, w, h), goldGlow);

    final arcPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..color = (isDark ? const Color(0xFF93C5FD) : Colors.white)
          .withValues(alpha: isDark ? 0.10 : 0.16);
    final origin = Offset(w * 0.84, h * 0.18);
    for (final rFactor in [0.18, 0.32, 0.48, 0.68]) {
      canvas.drawCircle(origin, math.max(w, h) * rFactor, arcPaint);
    }

    final linePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9
      ..color = (isDark ? const Color(0xFFC7D2FE) : Colors.white)
          .withValues(alpha: isDark ? 0.18 : 0.24);
    final constellations = [
      [Offset(w * 0.06, h * 0.16), Offset(w * 0.13, h * 0.23), Offset(w * 0.21, h * 0.14), Offset(w * 0.29, h * 0.20)],
      [Offset(w * 0.68, h * 0.11), Offset(w * 0.77, h * 0.07), Offset(w * 0.85, h * 0.16), Offset(w * 0.93, h * 0.10)],
      if (isDark) [Offset(w * 0.08, h * 0.74), Offset(w * 0.16, h * 0.82), Offset(w * 0.24, h * 0.78), Offset(w * 0.31, h * 0.88)],
      if (isDark) [Offset(w * 0.72, h * 0.78), Offset(w * 0.81, h * 0.85), Offset(w * 0.91, h * 0.79)],
    ];
    for (final chain in constellations) {
      final path = Path()..moveTo(chain.first.dx, chain.first.dy);
      for (var i = 1; i < chain.length; i++) {
        path.lineTo(chain[i].dx, chain[i].dy);
      }
      canvas.drawPath(path, linePaint);
      for (var i = 0; i < chain.length; i++) {
        final isGold = i == 1 || i == 2;
        final starColor = isGold ? const Color(0xFFFEF08A) : Colors.white;
        canvas.drawCircle(chain[i], isGold ? 2.4 : 1.7, Paint()..color = starColor.withValues(alpha: isDark ? 0.85 : 0.75));
      }
    }

    final rng = math.Random(7302027);
    final count = isDark ? 150 : 62;
    for (var i = 0; i < count; i++) {
      final x = rng.nextDouble() * w;
      final yRaw = rng.nextDouble();
      final y = isDark ? yRaw * h : yRaw * yRaw * h * 0.56;
      final r = 0.65 + rng.nextDouble() * 1.35;
      final tint = i % 9 == 0 ? const Color(0xFFFEF08A) : (i % 7 == 0 ? const Color(0xFF93C5FD) : Colors.white);
      final alpha = (0.20 + rng.nextDouble() * 0.58) * (isDark ? 1.0 : (1.0 - y / (h * 0.62)).clamp(0.0, 1.0));
      if (alpha <= 0.04) continue;
      canvas.drawCircle(Offset(x, y), r, Paint()..color = tint.withValues(alpha: alpha));
    }

    final sparkles = [
      Offset(w * 0.19, h * 0.11),
      Offset(w * 0.82, h * 0.13),
      if (isDark) Offset(w * 0.47, h * 0.09),
      if (isDark) Offset(w * 0.89, h * 0.66),
    ];
    for (final s in sparkles) {
      final color = (isDark ? const Color(0xFFFEF08A) : Colors.white).withValues(alpha: 0.75);
      final p = Paint()
        ..color = color
        ..strokeWidth = 1.1
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(Offset(s.dx - 5.5, s.dy), Offset(s.dx + 5.5, s.dy), p);
      canvas.drawLine(Offset(s.dx, s.dy - 5.5), Offset(s.dx, s.dy + 5.5), p);
      canvas.drawCircle(s, 1.6, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(covariant _CosmosPainter old) => old.isDark != isDark;
}
