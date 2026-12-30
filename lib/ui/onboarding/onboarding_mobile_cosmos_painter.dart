import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/tokens.dart';

/// Mobile-specific celestial onboarding painter (`< 600px`) with strict
/// upper-right open-sky anchor (`x >= 0.58`) and a calm readability quiet zone
/// behind the mobile hero headline & subtitle.
class MobileOnboardingCosmosPainter extends CustomPainter {
  const MobileOnboardingCosmosPainter({required this.isDark});

  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    if (!isDark) {
      _paintSunlitDawn(canvas, w, h);
      return;
    }
    _paintOledNight(canvas, w, h);
  }

  void _paintSunlitDawn(Canvas canvas, double w, double h) {
    // Anchored in upper open sky between brand mark & step pill, clear of hero text.
    final sunCenter = Offset(w * 0.58, h * 0.055);
    final corona = Paint()
      ..shader = RadialGradient(
        colors: [
          ObservatorySkyTokens.dawnSunGlow.withValues(alpha: 0.24),
          ObservatorySkyTokens.dawnSunCorona.withValues(alpha: 0.08),
          ObservatorySkyTokens.dawnCanvasFade,
        ],
        stops: const [0.0, 0.48, 1.0],
      ).createShader(Rect.fromCircle(center: sunCenter, radius: 112));
    canvas.drawCircle(sunCenter, 112, corona);

    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9;
    for (final (radius, alpha) in const [(30.0, 0.20), (58.0, 0.11), (90.0, 0.06)]) {
      canvas.drawCircle(
        sunCenter,
        radius,
        ringPaint..color = ObservatorySkyTokens.dawnSunCorona.withValues(alpha: alpha),
      );
    }

    final innerHalo = Paint()
      ..shader = RadialGradient(
        colors: [
          ObservatorySkyTokens.dawnSunInner.withValues(alpha: 0.85),
          ObservatorySkyTokens.dawnSunGlow.withValues(alpha: 0.22),
          ObservatorySkyTokens.dawnCanvasFade,
        ],
        stops: const [0.0, 0.48, 1.0],
      ).createShader(Rect.fromCircle(center: sunCenter, radius: 38));
    canvas.drawCircle(sunCenter, 38, innerHalo);
    canvas.drawCircle(sunCenter, 13, Paint()..color = ObservatorySkyTokens.dawnSunInner.withValues(alpha: 0.90));
    canvas.drawCircle(sunCenter, 9, Paint()..color = ObservatorySkyTokens.dawnSunCore);
  }

  void _paintOledNight(Canvas canvas, double w, double h) {
    final auraOrigin = Offset(w * 0.62, h * 0.055);
    final aura = Paint()
      ..shader = RadialGradient(
        colors: [
          ObservatorySkyTokens.nightRadarArc.withValues(alpha: 0.12),
          ObservatorySkyTokens.nightCanvasFade,
        ],
      ).createShader(Rect.fromCircle(center: auraOrigin, radius: w * 0.44));
    canvas.drawCircle(auraOrigin, w * 0.44, aura);

    final arcPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9;
    canvas.drawCircle(auraOrigin, w * 0.18, arcPaint..color = ObservatorySkyTokens.nightRadarArc.withValues(alpha: 0.13));
    canvas.drawCircle(auraOrigin, w * 0.32, arcPaint..color = ObservatorySkyTokens.nightRadarArc.withValues(alpha: 0.07));

    // Upper open-sky constellation tucked cleanly above hero headline (y <= 0.070h).
    final constellation = [
      Offset(w * 0.47, h * 0.048),
      Offset(w * 0.55, h * 0.028),
      Offset(w * 0.63, h * 0.062),
      Offset(w * 0.71, h * 0.036),
    ];
    final linePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9
      ..color = ObservatorySkyTokens.nightConstellationLine.withValues(alpha: 0.24);
    final path = Path()..moveTo(constellation.first.dx, constellation.first.dy);
    for (var i = 1; i < constellation.length; i++) {
      path.lineTo(constellation[i].dx, constellation[i].dy);
    }
    canvas.drawPath(path, linePaint);

    for (var i = 0; i < constellation.length; i++) {
      final isGold = i == 1 || i == 2;
      final col = isGold ? ObservatorySkyTokens.nightGoldStar : ObservatorySkyTokens.nightCoolStar;
      canvas.drawCircle(constellation[i], isGold ? 2.1 : 1.5, Paint()..color = col.withValues(alpha: 0.85));
    }

    // Strict quiet zone: exclude full-width hero headline/subtitle band (0.072..0.23)
    // and left upper quadrant (x < 0.58 && y < 0.42).
    final rng = math.Random(7302027);
    for (var i = 0; i < 64; i++) {
      final nx = rng.nextDouble();
      final ny = rng.nextDouble();
      if ((ny >= 0.072 && ny <= 0.23) || (nx < 0.58 && ny < 0.42)) continue;
      final r = 0.65 + rng.nextDouble() * 1.1;
      final tint = i % 7 == 0
          ? ObservatorySkyTokens.nightGoldStar
          : (i % 5 == 0 ? ObservatorySkyTokens.nightRadarArc : ObservatorySkyTokens.nightCoolStar);
      final alpha = (0.18 + rng.nextDouble() * 0.45) * (nx >= 0.58 ? 1.0 : 0.45);
      canvas.drawCircle(Offset(nx * w, ny * h), r, Paint()..color = tint.withValues(alpha: alpha));
    }

    // 4-point sparkles strictly anchored in upper open sky (y <= 0.068h).
    for (final s in [Offset(w * 0.55, h * 0.028), Offset(w * 0.69, h * 0.060)]) {
      _drawSparkle(canvas, s, 4.8, ObservatorySkyTokens.nightGoldStar.withValues(alpha: 0.78));
    }
  }

  void _drawSparkle(Canvas canvas, Offset c, double r, Color color) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 1.1
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(c.dx - r, c.dy), Offset(c.dx + r, c.dy), p);
    canvas.drawLine(Offset(c.dx, c.dy - r), Offset(c.dx, c.dy + r), p);
    canvas.drawCircle(c, 1.6, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant MobileOnboardingCosmosPainter old) => old.isDark != isDark;
}
