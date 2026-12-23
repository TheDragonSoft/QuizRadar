import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../core/models/models.dart';
import 'tokens.dart';

/// Signature Celestial Observatory backdrop:
/// - **Solar Dawn:** serene sunlit atmosphere with a gently breathing warm sun
///   orb, soft corona rings, and crisp horizon warmth.
/// - **Obsidian Night:** deep indigo observatory sky with deterministic
///   multi-tier twinkling starfield and two subtle 4-point Polaris glints.
/// - **Pitch Black:** true `#000000` OLED canvas with delicate pinprick stardust.
///
/// Respects system `disableAnimations` so accessibility and screenshots stay rock-steady.
class CelestialSky extends StatefulWidget {
  const CelestialSky({
    super.key,
    required this.mode,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(16)),
  });

  final AppThemeMode mode;
  final Widget child;
  final BorderRadius borderRadius;

  @override
  State<CelestialSky> createState() => _CelestialSkyState();
}

class _CelestialSkyState extends State<CelestialSky>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 10),
    )..repeat();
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

    return ClipRRect(
      borderRadius: widget.borderRadius,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: widget.borderRadius,
          border: Border.all(color: c.hairline, width: 1),
        ),
        child: Stack(
          children: [
            Positioned.fill(
              child: reducedMotion
                  ? CustomPaint(
                      painter: _CelestialPainter(
                        mode: widget.mode,
                        colors: c,
                        phase: 0.25,
                      ),
                    )
                  : AnimatedBuilder(
                      animation: _controller,
                      builder: (_, __) => CustomPaint(
                        painter: _CelestialPainter(
                          mode: widget.mode,
                          colors: c,
                          phase: _controller.value,
                        ),
                      ),
                    ),
            ),
            widget.child,
          ],
        ),
      ),
    );
  }
}

class _Star {
  const _Star(this.x, this.y, this.radius, this.baseAlpha, this.phaseOffset,
      {this.sparkle = false});
  final double x;
  final double y;
  final double radius;
  final double baseAlpha;
  final double phaseOffset;
  final bool sparkle;
}

const _stars = <_Star>[
  _Star(0.06, 0.22, 1.1, 0.72, 0.0),
  _Star(0.13, 0.64, 0.9, 0.45, 0.2),
  _Star(0.19, 0.30, 1.3, 0.85, 0.4),
  _Star(0.27, 0.78, 0.85, 0.40, 0.6),
  _Star(0.34, 0.16, 1.2, 0.70, 0.8),
  _Star(0.41, 0.52, 0.9, 0.48, 0.1),
  _Star(0.48, 0.24, 1.0, 0.60, 0.35),
  _Star(0.56, 0.72, 0.85, 0.42, 0.55),
  _Star(0.63, 0.18, 1.5, 0.92, 0.75, sparkle: true),
  _Star(0.71, 0.46, 1.0, 0.64, 0.15),
  _Star(0.78, 0.26, 1.2, 0.80, 0.45),
  _Star(0.84, 0.68, 1.1, 0.58, 0.65),
  _Star(0.89, 0.20, 1.6, 0.95, 0.90, sparkle: true),
  _Star(0.94, 0.54, 0.95, 0.55, 0.30),
  _Star(0.10, 0.86, 0.85, 0.38, 0.50),
  _Star(0.52, 0.88, 0.95, 0.44, 0.82),
  _Star(0.74, 0.84, 0.9, 0.46, 0.25),
  _Star(0.24, 0.12, 0.8, 0.50, 0.70),
  _Star(0.68, 0.34, 0.85, 0.52, 0.05),
  _Star(0.92, 0.82, 1.0, 0.60, 0.42),
];

class _CelestialPainter extends CustomPainter {
  const _CelestialPainter({
    required this.mode,
    required this.colors,
    required this.phase,
  });

  final AppThemeMode mode;
  final ObservatoryColors colors;
  final double phase;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;

    // 1. Atmospheric sky gradient
    final bgPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [colors.skyTop, colors.skyBottom],
      ).createShader(rect);
    canvas.drawRect(rect, bgPaint);

    final breath = 0.5 + 0.5 * math.sin(phase * 2 * math.pi);

    if (mode == AppThemeMode.solarDawn) {
      _paintSolarDawn(canvas, size, breath);
    } else {
      _paintNightSky(canvas, size, breath, isPitchBlack: mode == AppThemeMode.pitchBlack);
    }
  }

  void _paintSolarDawn(Canvas canvas, Size size, double breath) {
    final sunCenter = Offset(size.width * 0.88, size.height * 0.24);
    final outerRadius = math.max(size.width, size.height) * (0.42 + 0.03 * breath);

    // Warm atmospheric dawn wash
    final wash = Paint()
      ..shader = const RadialGradient(
        colors: [
          Color(0x55FBBF24),
          Color(0x22FDE68A),
          Color(0x00FFFBEB),
        ],
        stops: [0.0, 0.45, 1.0],
      ).createShader(Rect.fromCircle(center: sunCenter, radius: outerRadius));
    canvas.drawCircle(sunCenter, outerRadius, wash);

    // Subtle concentric solar corona ring
    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..color = Color.fromRGBO(245, 158, 11, 0.14 + 0.06 * breath);
    canvas.drawCircle(sunCenter, 46 + 4 * breath, ringPaint);
    canvas.drawCircle(sunCenter, 74 + 6 * breath, ringPaint..color = const Color(0x14F59E0B));

    // Crisp sun disc
    final discPaint = Paint()
      ..shader = const RadialGradient(
        colors: [Color(0xFFFFFBEB), Color(0xFFFCD34D), Color(0xFFF59E0B)],
        stops: [0.0, 0.65, 1.0],
      ).createShader(Rect.fromCircle(center: sunCenter, radius: 22));
    canvas.drawCircle(sunCenter, 22, discPaint);

    // Very faint daytime horizon arc
    final horizonPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..color = const Color(0x181E4ED8);
    canvas.drawArc(
      Rect.fromCenter(
        center: Offset(size.width * 0.5, size.height * 1.9),
        width: size.width * 1.4,
        height: size.height * 2.2,
      ),
      math.pi * 1.15,
      math.pi * 0.7,
      false,
      horizonPaint,
    );
  }

  void _paintNightSky(
    Canvas canvas,
    Size size,
    double breath, {
    required bool isPitchBlack,
  }) {
    // Subtle celestial horizon nebula glow (restrained — never muddy)
    if (!isPitchBlack) {
      final glowCenter = Offset(size.width * 0.84, size.height * 0.22);
      final glow = Paint()
        ..shader = const RadialGradient(
          colors: [Color(0x283B82F6), Color(0x0A60A5FA), Color(0x00000000)],
          stops: [0.0, 0.5, 1.0],
        ).createShader(Rect.fromCircle(center: glowCenter, radius: size.width * 0.45));
      canvas.drawCircle(glowCenter, size.width * 0.45, glow);
    }

    final starPaint = Paint()..style = PaintingStyle.fill;
    for (final s in _stars) {
      final twinkle = 0.65 + 0.35 * math.sin((phase + s.phaseOffset) * 2 * math.pi);
      final alpha = (s.baseAlpha * twinkle * (isPitchBlack ? 0.78 : 1.0)).clamp(0.1, 1.0);
      final pos = Offset(s.x * size.width, s.y * size.height);

      starPaint.color = Color.fromRGBO(226, 238, 255, alpha);
      canvas.drawCircle(pos, s.radius, starPaint);

      if (s.sparkle) {
        final arm = 4.5 + 1.5 * twinkle;
        final glint = Paint()
          ..color = Color.fromRGBO(219, 234, 254, alpha * 0.65)
          ..strokeWidth = 0.9
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(
          Offset(pos.dx - arm, pos.dy),
          Offset(pos.dx + arm, pos.dy),
          glint,
        );
        canvas.drawLine(
          Offset(pos.dx, pos.dy - arm),
          Offset(pos.dx, pos.dy + arm),
          glint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _CelestialPainter old) =>
      old.mode != mode || old.phase != phase || old.colors != colors;
}
