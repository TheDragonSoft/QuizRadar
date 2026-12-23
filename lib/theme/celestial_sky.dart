import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../core/models/models.dart';
import 'tokens.dart';

/// Custom-drawn geometric Observatory brand emblem (astrolabe ring + Polaris
/// compass star) — replaces stock icons in the rail and onboarding.
class ObservatoryEmblem extends StatelessWidget {
  const ObservatoryEmblem({
    super.key,
    required this.mode,
    this.size = 24,
  });

  final AppThemeMode mode;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _EmblemPainter(
          primary: mode == AppThemeMode.solarDawn ? c.solarGold : c.accent,
          ring: c.hairlineStrong,
        ),
      ),
    );
  }
}

class _EmblemPainter extends CustomPainter {
  const _EmblemPainter({required this.primary, required this.ring});
  final Color primary;
  final Color ring;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final r = size.width * 0.44;
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3
        ..color = ring,
    );
    // 4-point Polaris diamond star
    final outer = size.width * 0.34;
    final inner = size.width * 0.11;
    final path = Path()
      ..moveTo(center.dx, center.dy - outer)
      ..lineTo(center.dx + inner, center.dy - inner)
      ..lineTo(center.dx + outer, center.dy)
      ..lineTo(center.dx + inner, center.dy + inner)
      ..lineTo(center.dx, center.dy + outer)
      ..lineTo(center.dx - inner, center.dy + inner)
      ..lineTo(center.dx - outer, center.dy)
      ..lineTo(center.dx - inner, center.dy - inner)
      ..close();
    canvas.drawPath(path, Paint()..color = primary);
  }

  @override
  bool shouldRepaint(covariant _EmblemPainter old) =>
      old.primary != primary || old.ring != ring;
}

/// Elevated Celestial Observatory backdrop:
/// - **Solar Dawn:** sunlit warm ivory sky with layered golden dawn orb,
///   precision astrolabe orbital rings, radial degree ticks, and horizon arc.
/// - **Obsidian Night:** deep nocturnal observatory canvas with multi-magnitude
///   spectral stars, two subtle vector constellations, astrolabe meridian arcs,
///   and Polaris diffraction glints.
/// - **Pitch Black:** true `#000000` OLED canvas with crisp pinprick stardust
///   and whisper-faint constellation geometry.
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
      duration: const Duration(seconds: 12),
    );
  }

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

    return ClipRRect(
      borderRadius: widget.borderRadius,
      child: Container(
        foregroundDecoration: BoxDecoration(
          borderRadius: widget.borderRadius,
          border: Border.all(color: c.hairlineStrong, width: 1),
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
  const _Star(
    this.x,
    this.y,
    this.radius,
    this.baseAlpha,
    this.phaseOffset, {
    this.sparkle = false,
    this.warm = false,
  });

  final double x;
  final double y;
  final double radius;
  final double baseAlpha;
  final double phaseOffset;
  final bool sparkle;
  final bool warm;
}

const _stars = <_Star>[
  // Constellation A (upper-center Cassiopeia-inspired arc, indices 0..4)
  _Star(0.46, 0.24, 1.3, 0.82, 0.10),
  _Star(0.53, 0.34, 1.1, 0.70, 0.30, warm: true),
  _Star(0.61, 0.22, 1.6, 0.94, 0.60, sparkle: true),
  _Star(0.68, 0.36, 1.15, 0.76, 0.20),
  _Star(0.75, 0.24, 1.3, 0.84, 0.80, warm: true),
  // Constellation B (right horizon triad, indices 5..7)
  _Star(0.84, 0.18, 1.7, 0.96, 0.90, sparkle: true, warm: true),
  _Star(0.91, 0.32, 1.15, 0.72, 0.45),
  _Star(0.86, 0.56, 1.25, 0.78, 0.65),
  // Ambient field stars
  _Star(0.06, 0.22, 1.0, 0.55, 0.00),
  _Star(0.13, 0.68, 0.85, 0.38, 0.22),
  _Star(0.20, 0.28, 1.1, 0.62, 0.44, warm: true),
  _Star(0.28, 0.78, 0.8, 0.35, 0.66),
  _Star(0.35, 0.16, 1.05, 0.58, 0.82),
  _Star(0.41, 0.64, 0.9, 0.42, 0.14),
  _Star(0.56, 0.76, 0.85, 0.40, 0.52),
  _Star(0.72, 0.74, 0.95, 0.48, 0.36, warm: true),
  _Star(0.94, 0.66, 0.95, 0.52, 0.28),
  _Star(0.96, 0.14, 0.9, 0.50, 0.74),
  _Star(0.11, 0.86, 0.8, 0.34, 0.58),
  _Star(0.64, 0.86, 0.9, 0.40, 0.92),
];

const _constellationEdges = <(int, int)>[
  (0, 1),
  (1, 2),
  (2, 3),
  (3, 4),
  (5, 6),
  (6, 7),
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
      _paintNightSky(
        canvas,
        size,
        breath,
        isPitchBlack: mode == AppThemeMode.pitchBlack,
      );
    }
  }

  void _paintSolarDawn(Canvas canvas, Size size, double breath) {
    final sunCenter = Offset(size.width * 0.86, size.height * 0.30);
    final outerRadius =
        math.max(size.width, size.height) * (0.48 + 0.025 * breath);

    // Warm sunlit dawn atmosphere
    final wash = Paint()
      ..shader = const RadialGradient(
        colors: [
          Color(0x52F59E0B),
          Color(0x28FDE68A),
          Color(0x00FDF8EC),
        ],
        stops: [0.0, 0.42, 1.0],
      ).createShader(Rect.fromCircle(center: sunCenter, radius: outerRadius));
    canvas.drawCircle(sunCenter, outerRadius, wash);

    // Precision astrolabe orbital rings + subtle radial degree ticks
    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9
      ..color = Color.fromRGBO(217, 119, 6, 0.20 + 0.05 * breath);
    canvas.drawCircle(sunCenter, 44 + 2.5 * breath, ringPaint);
    canvas.drawCircle(
      sunCenter,
      78 + 3.5 * breath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.75
        ..color = const Color(0x1CD97706),
    );
    canvas.drawCircle(
      sunCenter,
      126,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.65
        ..color = const Color(0x121D4ED8),
    );

    final tickPaint = Paint()
      ..strokeWidth = 0.9
      ..color = const Color(0x30B45309);
    for (var i = 0; i < 12; i++) {
      final angle = (i * math.pi / 6);
      final p1 = Offset(
        sunCenter.dx + math.cos(angle) * 52,
        sunCenter.dy + math.sin(angle) * 52,
      );
      final p2 = Offset(
        sunCenter.dx + math.cos(angle) * 58,
        sunCenter.dy + math.sin(angle) * 58,
      );
      canvas.drawLine(p1, p2, tickPaint);
    }

    // Crisp golden sun disc
    final discPaint = Paint()
      ..shader = const RadialGradient(
        colors: [Color(0xFFFFFBEB), Color(0xFFFCD34D), Color(0xFFD97706)],
        stops: [0.0, 0.62, 1.0],
      ).createShader(Rect.fromCircle(center: sunCenter, radius: 22));
    canvas.drawCircle(sunCenter, 22, discPaint);

    // Ecliptic horizon sweep
    canvas.drawArc(
      Rect.fromCenter(
        center: Offset(size.width * 0.52, size.height * 2.15),
        width: size.width * 1.45,
        height: size.height * 2.55,
      ),
      math.pi * 1.12,
      math.pi * 0.76,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.85
        ..color = const Color(0x1E1D4ED8),
    );
  }

  void _paintNightSky(
    Canvas canvas,
    Size size,
    double breath, {
    required bool isPitchBlack,
  }) {
    // Restrained celestial nebula + horizon luminance
    if (!isPitchBlack) {
      final glowCenter = Offset(size.width * 0.80, size.height * 0.24);
      canvas.drawCircle(
        glowCenter,
        size.width * 0.44,
        Paint()
          ..shader = const RadialGradient(
            colors: [Color(0x2E3B82F6), Color(0x1060A5FA), Color(0x00000000)],
            stops: [0.0, 0.52, 1.0],
          ).createShader(
            Rect.fromCircle(center: glowCenter, radius: size.width * 0.44),
          ),
      );
    }

    // Astrolabe celestial coordinate arcs
    final arcPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.7
      ..color = isPitchBlack
          ? const Color(0x1693C5FD)
          : const Color(0x1F93C5FD);
    canvas.drawCircle(
      Offset(size.width * 0.84, size.height * 0.24),
      92,
      arcPaint,
    );
    canvas.drawArc(
      Rect.fromCenter(
        center: Offset(size.width * 0.55, size.height * 2.1),
        width: size.width * 1.35,
        height: size.height * 2.45,
      ),
      math.pi * 1.15,
      math.pi * 0.72,
      false,
      arcPaint,
    );

    // Subtle constellation lines connecting plotted stars
    final linePaint = Paint()
      ..strokeWidth = 0.65
      ..color = isPitchBlack
          ? const Color(0x2293C5FD)
          : const Color(0x2C93C5FD);
    for (final (a, b) in _constellationEdges) {
      final sa = _stars[a];
      final sb = _stars[b];
      canvas.drawLine(
        Offset(sa.x * size.width, sa.y * size.height),
        Offset(sb.x * size.width, sb.y * size.height),
        linePaint,
      );
    }

    // Multi-magnitude spectral stars (softened on the left behind typography)
    final starPaint = Paint()..style = PaintingStyle.fill;
    for (final s in _stars) {
      final twinkle =
          0.68 + 0.32 * math.sin((phase + s.phaseOffset) * 2 * math.pi);
      final leftMask = s.x < 0.44 ? 0.38 : 1.0;
      final alpha = (s.baseAlpha *
              twinkle *
              leftMask *
              (isPitchBlack ? 0.84 : 1.0))
          .clamp(0.08, 1.0);
      final pos = Offset(s.x * size.width, s.y * size.height);

      starPaint.color = s.warm
          ? Color.fromRGBO(255, 241, 214, alpha)
          : Color.fromRGBO(214, 232, 255, alpha);
      canvas.drawCircle(pos, s.radius, starPaint);

      if (s.sparkle) {
        final arm = 5.5 + 1.5 * twinkle;
        final glint = Paint()
          ..color = s.warm
              ? Color.fromRGBO(254, 240, 199, alpha * 0.70)
              : Color.fromRGBO(219, 234, 254, alpha * 0.70)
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
