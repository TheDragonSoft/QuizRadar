import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/models/models.dart';
import 'celestial_sky_stars.dart';

/// Rich Celestial Observatory hero backdrop painter (`05-DESIGN-AND-BRAND.md`).
///
/// Features 44 night stars (with soft radial blooms & warm Solar Gold stars),
/// dual-frequency twinkle, plotted upper-right constellations, concentric radar
/// azimuth arcs, a 3-layer Solar Dawn incandescent Sun, and a whisper-subtle
/// diagonal sheen disabled cleanly under reduced motion.
///
/// Drives animations directly via `super(repaint: phaseAnimation)` and reuses
/// `Paint` instances with zero per-star shader allocations per frame.
class CelestialSkyPainter extends CustomPainter {
  const CelestialSkyPainter({
    required this.mode,
    this.phase = 0.24,
    this.phaseAnimation,
    this.reducedMotion = false,
  }) : super(repaint: phaseAnimation);

  final AppThemeMode mode;
  final double phase;
  final Animation<double>? phaseAnimation;
  final bool reducedMotion;

  static final Paint _fillPaint = Paint();
  static final Paint _strokePaint = Paint()..style = PaintingStyle.stroke;
  static final Paint _glintPaint = Paint()
    ..strokeWidth = 0.95
    ..strokeCap = StrokeCap.round;

  double get _effectivePhase => phaseAnimation?.value ?? phase;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final p = _effectivePhase;
    // Dual-frequency organic oscillators derived from a single 0..1 cycle
    final waveA = 0.5 + 0.5 * math.sin(p * 4 * math.pi);
    final waveB = 0.5 + 0.5 * math.sin(p * 6 * math.pi + 1.1);

    final gradientColors = switch (mode) {
      AppThemeMode.solarDawn => const [Color(0xFF132864), Color(0xFF19378A), Color(0xFF1D4ED8)],
      AppThemeMode.obsidianNight => const [Color(0xFF03050B), Color(0xFF080E1E), Color(0xFF050812)],
    };

    _fillPaint.shader = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: gradientColors,
    ).createShader(rect);
    canvas.drawRect(rect, _fillPaint);
    _fillPaint.shader = null;

    if (mode == AppThemeMode.solarDawn) {
      _paintSolarDaySky(canvas, size, waveA, waveB);
    } else {
      _paintStarryNightSky(canvas, size, waveA, waveB);
    }

    if (!reducedMotion) _paintDiagonalSheen(canvas, size, p);
  }

  void _paintSolarDaySky(Canvas canvas, Size size, double waveA, double waveB) {
    for (final s in kDayHeroStars) {
      final pos = Offset(s.x * size.width, s.y * size.height);
      final leftCap = s.x < 0.48 ? 0.65 : 1.0;
      final a = (s.baseAlpha * leftCap * (0.76 + 0.24 * (s.layerB ? waveB : waveA))).clamp(0.08, 0.55);
      _paintSoftStar(canvas, pos, s.radius, a, warmGold: s.warmGold, sparkle: false);
    }

    // 3-layer incandescent white-gold Sun positioned in open upper-right sky
    // cleanly clear of top-right hero action buttons (`+ Add` / `Sync`)
    final sunCenter = Offset(size.width * 0.72, size.height * 0.14);
    final outerR = math.min(size.width * 0.28, 210.0) * (0.97 + 0.03 * waveA);
    _fillPaint.shader = RadialGradient(
      colors: [
        Color.fromRGBO(254, 240, 138, 0.42 + 0.04 * waveA),
        Color.fromRGBO(251, 191, 36, 0.22 + 0.03 * waveA),
        const Color(0x14F59E0B),
        const Color(0x00F59E0B),
      ],
      stops: const [0.0, 0.34, 0.66, 1.0],
    ).createShader(Rect.fromCircle(center: sunCenter, radius: outerR));
    canvas.drawCircle(sunCenter, outerR, _fillPaint);

    final coreR = 28.0 + 1.5 * waveA;
    _fillPaint.shader = const RadialGradient(
      colors: [Color(0xF5FFFFFF), Color(0xE8FEF9C3), Color(0xB8FACC15), Color(0x00F59E0B)],
      stops: [0.0, 0.36, 0.70, 1.0],
    ).createShader(Rect.fromCircle(center: sunCenter, radius: coreR));
    canvas.drawCircle(sunCenter, coreR, _fillPaint);

    _strokePaint
      ..strokeWidth = 0.85
      ..color = Color.fromRGBO(254, 243, 199, 0.24 + 0.05 * waveA);
    canvas.drawCircle(sunCenter, 64 + 2 * waveA, _strokePaint);

    // Gentle left text readability wash (never crushes stars)
    _fillPaint.shader = const LinearGradient(
      begin: Alignment.centerLeft,
      end: Alignment.centerRight,
      colors: [Color(0x420F1F4A), Color(0x1C172D68), Color(0x001E3A8A)],
      stops: [0.0, 0.48, 0.82],
    ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, _fillPaint);
    _fillPaint.shader = null;
  }

  void _paintStarryNightSky(Canvas canvas, Size size, double waveA, double waveB) {
    // Subtle deep-space cosmic zenith depth on pure OLED black sky
    final rightNebula = Offset(size.width * 0.79, size.height * 0.24);
    final rightR = size.width * 0.46;
    _fillPaint.shader = const RadialGradient(
      colors: [Color(0x2A1E1B4B), Color(0x12172554), Color(0x00000000)],
      stops: [0.0, 0.50, 1.0],
    ).createShader(Rect.fromCircle(center: rightNebula, radius: rightR));
    canvas.drawCircle(rightNebula, rightR, _fillPaint);
    _fillPaint.shader = null;

    // Concentric subtle radar azimuth arcs anchored lower-right
    final arcCenter = Offset(size.width * 0.86, size.height * 1.45);
    _strokePaint
      ..strokeWidth = 0.75
      ..color = const Color(0x1C93C5FD);
    for (final factor in const [0.42, 0.66]) {
      final r = size.width * factor;
      canvas.drawArc(
        Rect.fromCircle(center: arcCenter, radius: r),
        math.pi * 1.08,
        math.pi * 0.62,
        false,
        _strokePaint,
      );
    }

    // Plotted upper-right constellation edges
    _strokePaint
      ..strokeWidth = 0.8
      ..color = const Color(0x32C7D2FE);
    for (final (a, b) in kConstellationEdges) {
      final sa = kNightHeroStars[a];
      final sb = kNightHeroStars[b];
      canvas.drawLine(
        Offset(sa.x * size.width, sa.y * size.height),
        Offset(sb.x * size.width, sb.y * size.height),
        _strokePaint,
      );
    }

    // 44 stars with calm left ~48% text quiet zone (alpha <= 0.35)
    final alphaA = 0.62 + 0.38 * waveA;
    final alphaB = 0.62 + 0.38 * waveB;
    for (final s in kNightHeroStars) {
      final layerAlpha = s.layerB ? alphaB : alphaA;
      final inQuietZone = s.x < 0.48;
      var a = s.baseAlpha * layerAlpha * 0.94;
      if (inQuietZone) a = math.min(a * 0.45, 0.35);
      final pos = Offset(s.x * size.width, s.y * size.height);
      _paintSoftStar(
        canvas,
        pos,
        s.radius,
        a.clamp(0.08, 1.0),
        warmGold: s.warmGold,
        sparkle: s.sparkle && !inQuietZone,
      );
    }
  }

  void _paintSoftStar(
    Canvas canvas,
    Offset pos,
    double radius,
    double alpha, {
    required bool warmGold,
    required bool sparkle,
  }) {
    // Layered soft bloom circles with reused Paint (zero RadialGradient shader allocations)
    _fillPaint.color = warmGold
        ? Color.fromRGBO(245, 158, 11, alpha * 0.14)
        : Color.fromRGBO(129, 140, 248, alpha * 0.15);
    canvas.drawCircle(pos, radius * 3.6, _fillPaint);

    _fillPaint.color = warmGold
        ? Color.fromRGBO(254, 240, 138, alpha * 0.36)
        : Color.fromRGBO(224, 231, 255, alpha * 0.36);
    canvas.drawCircle(pos, radius * 2.0, _fillPaint);

    final coreColor = warmGold
        ? Color.fromRGBO(254, 249, 195, alpha)
        : Color.fromRGBO(255, 255, 255, alpha);
    _fillPaint.color = coreColor;
    canvas.drawCircle(pos, radius * 1.15, _fillPaint);

    if (sparkle) {
      final arm = radius * 4.2;
      _glintPaint.color = coreColor.withValues(alpha: alpha * 0.72);
      canvas.drawLine(Offset(pos.dx - arm, pos.dy), Offset(pos.dx + arm, pos.dy), _glintPaint);
      canvas.drawLine(Offset(pos.dx, pos.dy - arm), Offset(pos.dx, pos.dy + arm), _glintPaint);
    }
  }

  void _paintDiagonalSheen(Canvas canvas, Size size, double p) {
    // Whisper-subtle glass sweep across first 42% of cycle, calm rest for 58%
    if (p > 0.42) return;
    final t = p / 0.42;
    final peak = mode == AppThemeMode.obsidianNight ? 0.025 : 0.048;
    final cx = size.width * (-0.25 + 1.50 * t);
    final bandW = size.width * 0.34;
    final rect = Offset.zero & size;
    _fillPaint.shader = LinearGradient(
      begin: Alignment(((cx - bandW) / size.width) * 2 - 1, -1),
      end: Alignment(((cx + bandW) / size.width) * 2 - 1, 1),
      colors: [
        const Color(0x00FFFFFF),
        Color.fromRGBO(255, 255, 255, peak),
        const Color(0x00FFFFFF),
      ],
      stops: const [0.0, 0.5, 1.0],
    ).createShader(rect);
    canvas.drawRect(rect, _fillPaint);
    _fillPaint.shader = null;
  }

  @override
  bool shouldRepaint(covariant CelestialSkyPainter old) =>
      old.mode != mode ||
      old.phase != phase ||
      old.phaseAnimation != phaseAnimation ||
      old.reducedMotion != reducedMotion;
}
