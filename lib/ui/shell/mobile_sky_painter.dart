import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/tokens.dart';

/// Full-bleed celestial sky painter for mobile headers (`< 600px`).
///
/// - **Solar Dawn (`isDawn: true`):** Warm sunlit atmospheric sky fading into
///   `canvas` with a 3-layer incandescent white-gold Sun and delicate orbital
///   hairline rings anchored in open sky (`x ~ 0.58, y ~ 0.24`),
///   keeping both the semester pill and top-right controls clear for dark `c.ink`.
/// - **Obsidian Night (`isDawn: false`):** Pure-OLED black-to-cosmos sky with
///   upper-right plotted constellations (`x >= 0.56`), Solar Gold & cool-white
///   stars, subtle azimuth arcs, and a strict left-50% text quiet zone
///   (`alpha <= 0.25`, zero constellation lines crossing controls).
class MobileConstellationSkyPainter extends CustomPainter {
  const MobileConstellationSkyPainter({
    required this.isDawn,
    this.phase = 0.25,
  });

  final bool isDawn;
  final double phase;

  static const List<Offset> _constellationA = [
    Offset(0.58, 0.20),
    Offset(0.67, 0.29),
    Offset(0.76, 0.16),
    Offset(0.86, 0.25),
    Offset(0.94, 0.14),
  ];

  static const List<Offset> _constellationB = [
    Offset(0.64, 0.44),
    Offset(0.74, 0.37),
    Offset(0.84, 0.46),
    Offset(0.93, 0.35),
  ];

  // Quiet-zone dust stars strictly <= 0.22 alpha so left-aligned titles/pills stay crisp.
  static const List<Offset> _quietStars = [
    Offset(0.10, 0.24),
    Offset(0.26, 0.13),
    Offset(0.42, 0.36),
  ];

  static const List<Offset> _goldStars = [
    Offset(0.76, 0.16),
    Offset(0.84, 0.46),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    if (isDawn) {
      _paintSolarDawn(canvas, size, rect);
    } else {
      _paintObsidianNight(canvas, size, rect);
    }
  }

  void _paintSolarDawn(Canvas canvas, Size size, Rect rect) {
    final skyGrad = const LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      stops: [0.0, 0.58, 1.0],
      colors: [
        ObservatorySkyTokens.dawnZenith,
        ObservatorySkyTokens.dawnHorizon,
        ObservatorySkyTokens.dawnCanvasFade,
      ],
    );
    canvas.drawRect(rect, Paint()..shader = skyGrad.createShader(rect));

    final sunCenter = Offset(size.width * 0.58, size.height * 0.24);
    final pulse = 1.0 + 0.04 * math.sin(phase * 2 * math.pi);

    // Layer 1: warm atmospheric corona
    final coronaRadius = 92.0 * pulse;
    final coronaPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          ObservatorySkyTokens.dawnSunGlow.withValues(alpha: 0.24),
          ObservatorySkyTokens.dawnSunCorona.withValues(alpha: 0.08),
          ObservatorySkyTokens.dawnCanvasFade,
        ],
        stops: const [0.0, 0.48, 1.0],
      ).createShader(Rect.fromCircle(center: sunCenter, radius: coronaRadius));
    canvas.drawCircle(sunCenter, coronaRadius, coronaPaint);

    // Delicate orbital hairline rings around the Sun
    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9;
    canvas.drawCircle(
      sunCenter,
      26,
      ringPaint..color = ObservatorySkyTokens.dawnSunCorona.withValues(alpha: 0.22),
    );
    canvas.drawCircle(
      sunCenter,
      48,
      ringPaint..color = ObservatorySkyTokens.dawnSunCorona.withValues(alpha: 0.13),
    );
    canvas.drawCircle(
      sunCenter,
      74,
      ringPaint..color = ObservatorySkyTokens.dawnSunCorona.withValues(alpha: 0.07),
    );

    // Layer 2: warm inner halo
    final innerPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          ObservatorySkyTokens.dawnSunInner.withValues(alpha: 0.82),
          ObservatorySkyTokens.dawnSunGlow.withValues(alpha: 0.24),
          ObservatorySkyTokens.dawnCanvasFade,
        ],
        stops: const [0.0, 0.45, 1.0],
      ).createShader(Rect.fromCircle(center: sunCenter, radius: 34));
    canvas.drawCircle(sunCenter, 34, innerPaint);

    // Layer 3: incandescent white-gold core
    canvas.drawCircle(
      sunCenter,
      13.5,
      Paint()..color = ObservatorySkyTokens.dawnSunInner.withValues(alpha: 0.88),
    );
    canvas.drawCircle(
      sunCenter,
      9.5,
      Paint()..color = ObservatorySkyTokens.dawnSunCore,
    );
  }

  void _paintObsidianNight(Canvas canvas, Size size, Rect rect) {
    final skyGrad = const LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      stops: [0.0, 0.55, 1.0],
      colors: [
        ObservatorySkyTokens.nightZenith,
        ObservatorySkyTokens.nightCosmos,
        ObservatorySkyTokens.nightCanvasFade,
      ],
    );
    canvas.drawRect(rect, Paint()..shader = skyGrad.createShader(rect));

    // Subtle concentric radar azimuth arcs anchored upper-right
    final arcCenter = Offset(size.width * 0.90, size.height * 0.82);
    final arcPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9;
    canvas.drawCircle(
      arcCenter,
      108,
      arcPaint..color = ObservatorySkyTokens.nightRadarArc.withValues(alpha: 0.13),
    );
    canvas.drawCircle(
      arcCenter,
      166,
      arcPaint..color = ObservatorySkyTokens.nightRadarArc.withValues(alpha: 0.07),
    );

    // Upper-right plotted constellations (x >= 0.56)
    final linePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9
      ..color = ObservatorySkyTokens.nightConstellationLine.withValues(alpha: 0.28);

    void drawChain(List<Offset> pts) {
      final path = Path();
      for (var i = 0; i < pts.length; i++) {
        final p = Offset(pts[i].dx * size.width, pts[i].dy * size.height);
        if (i == 0) {
          path.moveTo(p.dx, p.dy);
        } else {
          path.lineTo(p.dx, p.dy);
        }
      }
      canvas.drawPath(path, linePaint);
    }

    drawChain(_constellationA);
    drawChain(_constellationB);

    double twinkle(int seed, double base, double amp) =>
        (base + amp * math.sin(phase * 2 * math.pi + seed * 1.37)).clamp(0.08, 1.0);

    // Quiet-zone stars strictly capped at <= 0.22 alpha
    for (var i = 0; i < _quietStars.length; i++) {
      final p = _quietStars[i];
      final alpha = twinkle(i, 0.17, 0.05).clamp(0.08, 0.22);
      canvas.drawCircle(
        Offset(p.dx * size.width, p.dy * size.height),
        1.1,
        Paint()..color = ObservatorySkyTokens.nightCoolStar.withValues(alpha: alpha),
      );
    }

    // Upper-right cool-white constellation stars
    final brightStars = [..._constellationA, ..._constellationB];
    for (var i = 0; i < brightStars.length; i++) {
      final p = brightStars[i];
      final alpha = twinkle(i + 5, 0.78, 0.16);
      canvas.drawCircle(
        Offset(p.dx * size.width, p.dy * size.height),
        1.35,
        Paint()..color = ObservatorySkyTokens.nightCoolStar.withValues(alpha: alpha),
      );
    }

    // Radial-bloom Solar Gold stars in upper-right
    for (var i = 0; i < _goldStars.length; i++) {
      final g = _goldStars[i];
      final pt = Offset(g.dx * size.width, g.dy * size.height);
      final bloomAlpha = twinkle(i + 17, 0.68, 0.14);
      final bloom = Paint()
        ..shader = RadialGradient(
          colors: [
            ObservatorySkyTokens.nightGoldStar.withValues(alpha: bloomAlpha),
            ObservatorySkyTokens.nightCanvasFade,
          ],
        ).createShader(Rect.fromCircle(center: pt, radius: 7.5));
      canvas.drawCircle(pt, 7.5, bloom);
      canvas.drawCircle(
        pt,
        1.65,
        Paint()..color = ObservatorySkyTokens.nightGoldStar,
      );
    }
  }

  @override
  bool shouldRepaint(covariant MobileConstellationSkyPainter oldDelegate) =>
      oldDelegate.isDawn != isDawn || oldDelegate.phase != phase;
}

/// Reduced-motion-safe animated backdrop wrapping [MobileConstellationSkyPainter]
/// in a `RepaintBoundary` with subtle twinkle when animations are enabled.
class MobileCelestialSkyBackdrop extends StatefulWidget {
  const MobileCelestialSkyBackdrop({super.key, required this.isDawn});

  final bool isDawn;

  @override
  State<MobileCelestialSkyBackdrop> createState() =>
      _MobileCelestialSkyBackdropState();
}

class _MobileCelestialSkyBackdropState extends State<MobileCelestialSkyBackdrop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 12),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ObservatoryMotion.isReduced(context)) {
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
    final reduced = ObservatoryMotion.isReduced(context);
    return RepaintBoundary(
      child: reduced
          ? CustomPaint(
              painter: MobileConstellationSkyPainter(isDawn: widget.isDawn),
            )
          : AnimatedBuilder(
              animation: _controller,
              builder: (_, __) => CustomPaint(
                painter: MobileConstellationSkyPainter(
                  isDawn: widget.isDawn,
                  phase: _controller.value,
                ),
              ),
            ),
    );
  }
}
