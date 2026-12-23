import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../core/models/models.dart';
import 'tokens.dart';

/// Custom-drawn geometric Observatory brand emblem (astrolabe ring + Polaris
/// compass star).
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
        ? const Color(0xFFFACC15)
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
        painter: _EmblemPainter(
          ringColor: ringColor,
          star: starColor,
        ),
      ),
    );
  }
}

class _EmblemPainter extends CustomPainter {
  const _EmblemPainter({
    required this.ringColor,
    required this.star,
  });
  final Color ringColor;
  final Color star;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final r = size.width * 0.44;
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = ringColor,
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
    canvas.drawPath(path, Paint()..color = star);
  }

  @override
  bool shouldRepaint(covariant _EmblemPainter old) =>
      old.ringColor != ringColor || old.star != star;
}

/// Luminous Celestial Hero Backdrop combining v5's beloved cobalt/indigo/AMOLED
/// glow, breathing golden sun corona, blooming sparkling stars, and sweeping
/// diagonal glimmer sheen with v6's plotted vector constellations.
///
/// Always renders a deep luminous sky behind crisp white hero foreground text.
class CelestialSky extends StatefulWidget {
  const CelestialSky({
    super.key,
    required this.mode,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(18)),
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
      duration: const Duration(seconds: 7),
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
    final reducedMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final borderCol = switch (widget.mode) {
      AppThemeMode.solarDawn => const Color(0x551D4ED8),
      AppThemeMode.obsidianNight => const Color(0x703B82F6),
      AppThemeMode.pitchBlack => const Color(0xFF1F2937),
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
                        painter: _CelestialPainter(
                          mode: widget.mode,
                          phase: 0.32,
                        ),
                      )
                    : AnimatedBuilder(
                        animation: _controller,
                        builder: (_, __) => CustomPaint(
                          painter: _CelestialPainter(
                            mode: widget.mode,
                            phase: _controller.value,
                          ),
                        ),
                      ),
              ),
            ),
            Material(
              type: MaterialType.transparency,
              child: widget.child,
            ),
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
    this.layerB, {
    this.sparkle = false,
  });

  final double x;
  final double y;
  final double radius;
  final double baseAlpha;
  final bool layerB;
  final bool sparkle;
}

// Plotted constellation landmarks (0..7) + v5's beloved rich night starfield
const _nightStars = <_Star>[
  // Constellation A (upper-center Cassiopeia-inspired arc, indices 0..4)
  _Star(0.47, 0.24, 1.45, 0.94, false, sparkle: true),
  _Star(0.54, 0.38, 1.20, 0.86, true),
  _Star(0.62, 0.20, 1.65, 0.98, false, sparkle: true),
  _Star(0.69, 0.36, 1.25, 0.88, true),
  _Star(0.76, 0.22, 1.45, 0.92, false, sparkle: true),
  // Constellation B (right horizon triad, indices 5..7)
  _Star(0.84, 0.16, 1.70, 0.98, false, sparkle: true),
  _Star(0.91, 0.32, 1.25, 0.85, true),
  _Star(0.86, 0.58, 1.35, 0.88, false),
  // Rich blooming field stars (layer A + alternating layer B shimmer)
  _Star(0.05, 0.18, 1.30, 0.85, false),
  _Star(0.14, 0.42, 1.15, 0.82, true),
  _Star(0.19, 0.14, 1.05, 0.72, false),
  _Star(0.28, 0.26, 1.40, 0.86, false, sparkle: true),
  _Star(0.36, 0.10, 1.55, 0.88, true, sparkle: true),
  _Star(0.41, 0.68, 1.15, 0.78, true),
  _Star(0.51, 0.86, 1.20, 0.76, false),
  _Star(0.60, 0.62, 1.45, 0.88, true, sparkle: true),
  _Star(0.68, 0.78, 1.20, 0.80, false),
  _Star(0.75, 0.50, 1.40, 0.90, true, sparkle: true),
  _Star(0.81, 0.84, 1.25, 0.82, false),
  _Star(0.93, 0.72, 1.35, 0.86, true),
  _Star(0.96, 0.12, 1.15, 0.78, false),
  _Star(0.11, 0.84, 1.20, 0.75, true),
  _Star(0.24, 0.76, 1.15, 0.74, false),
  _Star(0.33, 0.52, 1.30, 0.80, true),
  _Star(0.56, 0.08, 1.15, 0.76, false),
  _Star(0.95, 0.48, 1.45, 0.86, true, sparkle: true),
];

const _constellationEdges = <(int, int)>[
  (0, 1),
  (1, 2),
  (2, 3),
  (3, 4),
  (5, 6),
  (6, 7),
];

const _dayStars = <_Star>[
  _Star(0.08, 0.24, 1.0, 0.30, false),
  _Star(0.16, 0.66, 1.1, 0.22, true),
  _Star(0.26, 0.30, 0.95, 0.34, false),
  _Star(0.35, 0.74, 1.0, 0.24, true),
  _Star(0.44, 0.20, 1.1, 0.32, false),
  _Star(0.54, 0.44, 1.0, 0.28, true),
  _Star(0.62, 0.24, 1.2, 0.38, false),
  _Star(0.70, 0.68, 0.95, 0.24, true),
  _Star(0.76, 0.38, 1.05, 0.30, false),
  _Star(0.22, 0.86, 0.95, 0.26, true),
];

class _CelestialPainter extends CustomPainter {
  const _CelestialPainter({
    required this.mode,
    required this.phase,
  });

  final AppThemeMode mode;
  final double phase;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final breath = 0.5 + 0.5 * math.sin(phase * 2 * math.pi);

    // 1. Rich celestial base gradient (matches v5's signature look per theme)
    final gradientColors = switch (mode) {
      AppThemeMode.solarDawn => const [
        Color(0xFF1E3A8A),
        Color(0xFF1E40AF),
        Color(0xFF1D4ED8),
      ],
      AppThemeMode.obsidianNight => const [
        Color(0xFF0F172A),
        Color(0xFF172554),
        Color(0xFF1E1B4B),
      ],
      AppThemeMode.pitchBlack => const [
        Color(0xFF04060D),
        Color(0xFF090E1B),
        Color(0xFF060913),
      ],
    };

    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: gradientColors,
        ).createShader(rect),
    );

    if (mode == AppThemeMode.solarDawn) {
      _paintSolarDaySky(canvas, size, breath);
    } else {
      _paintStarryNightSky(
        canvas,
        size,
        breath,
        isPitchBlack: mode == AppThemeMode.pitchBlack,
      );
    }

    // 4. Sweeping diagonal glimmer sheen (v5 signature shine!)
    _paintSheen(canvas, size, phase);
  }

  void _paintSolarDaySky(Canvas canvas, Size size, double breath) {
    // Crystalline faint day stars + subtle constellation geometry
    for (final s in _dayStars) {
      final pos = Offset(s.x * size.width, s.y * size.height);
      final a = s.baseAlpha * (0.75 + 0.25 * breath);
      canvas.drawCircle(
        pos,
        s.radius * 2.6,
        Paint()..color = Color.fromRGBO(224, 231, 255, a * 0.42),
      );
      canvas.drawCircle(
        pos,
        s.radius * 1.25,
        Paint()..color = Color.fromRGBO(255, 255, 255, a),
      );
    }

    // Expansive warm golden sun glowing from the top-right edge (v5 signature)
    final sunCenter = Offset(size.width * 0.94, size.height * 0.08);
    final coronaRadius = math.min(size.width * 0.32, 220.0) * (0.96 + 0.05 * breath);

    canvas.drawCircle(
      sunCenter,
      coronaRadius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            Color.fromRGBO(254, 240, 138, 0.50 + 0.06 * breath),
            Color.fromRGBO(251, 191, 36, 0.30 + 0.05 * breath),
            const Color(0x1EF59E0B),
            const Color(0x00F59E0B),
          ],
          stops: const [0.0, 0.34, 0.65, 1.0],
        ).createShader(Rect.fromCircle(center: sunCenter, radius: coronaRadius)),
    );

    // Subtle astrolabe orbital ring around the sun
    canvas.drawCircle(
      sunCenter,
      68 + 3 * breath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.85
        ..color = Color.fromRGBO(254, 243, 199, 0.24 + 0.06 * breath),
    );

    // Soft glowing solar disc
    final discR = 40.0 + 2.0 * breath;
    canvas.drawCircle(
      sunCenter,
      discR,
      Paint()
        ..shader = const RadialGradient(
          colors: [
            Color(0xDDFFFBEB),
            Color(0xCCFDE047),
            Color(0x88F59E0B),
            Color(0x00F59E0B),
          ],
          stops: [0.0, 0.45, 0.78, 1.0],
        ).createShader(Rect.fromCircle(center: sunCenter, radius: discR)),
    );

    // Gentle left-side cobalt scrim guarantees AA contrast for hero copy
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            Color(0x4A172554),
            Color(0x281E3A8A),
            Color(0x001E3A8A),
          ],
          stops: [0.0, 0.58, 0.92],
        ).createShader(Offset.zero & size),
    );
  }

  void _paintStarryNightSky(
    Canvas canvas,
    Size size,
    double breath, {
    required bool isPitchBlack,
  }) {
    // Subtle indigo-violet nebula glow on right for Obsidian Night
    if (!isPitchBlack) {
      final glowCenter = Offset(size.width * 0.78, size.height * 0.22);
      canvas.drawCircle(
        glowCenter,
        size.width * 0.45,
        Paint()
          ..shader = const RadialGradient(
            colors: [
              Color(0x366366F1),
              Color(0x143B82F6),
              Color(0x00000000),
            ],
            stops: [0.0, 0.52, 1.0],
          ).createShader(
            Rect.fromCircle(center: glowCenter, radius: size.width * 0.45),
          ),
      );
    }

    // Subtle astrolabe celestial arc
    canvas.drawArc(
      Rect.fromCenter(
        center: Offset(size.width * 0.55, size.height * 2.15),
        width: size.width * 1.38,
        height: size.height * 2.5,
      ),
      math.pi * 1.15,
      math.pi * 0.72,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.75
        ..color = isPitchBlack
            ? const Color(0x1A93C5FD)
            : const Color(0x2893C5FD),
    );

    // v6 vector constellation lines connecting landmark stars
    final linePaint = Paint()
      ..strokeWidth = 0.75
      ..color = isPitchBlack
          ? const Color(0x28C7D2FE)
          : const Color(0x38C7D2FE);
    for (final (a, b) in _constellationEdges) {
      final sa = _nightStars[a];
      final sb = _nightStars[b];
      canvas.drawLine(
        Offset(sa.x * size.width, sa.y * size.height),
        Offset(sb.x * size.width, sb.y * size.height),
        linePaint,
      );
    }

    // Alternating dual-layer blooming stars + 4-point sparkle crosses
    final alphaA = 0.62 + 0.38 * breath;
    final alphaB = 0.62 + 0.38 * (1.0 - breath);

    for (final s in _nightStars) {
      final layerAlpha = s.layerB ? alphaB : alphaA;
      final leftMask = s.x < 0.38 ? 0.48 : 1.0;
      final a = (s.baseAlpha *
              layerAlpha *
              leftMask *
              (isPitchBlack ? 0.90 : 1.0))
          .clamp(0.10, 1.0);
      final pos = Offset(s.x * size.width, s.y * size.height);

      // Soft lavender diffraction bloom (v5 signature glow!)
      canvas.drawCircle(
        pos,
        s.radius * 3.4,
        Paint()..color = Color.fromRGBO(199, 210, 254, a * 0.38),
      );
      // Brilliant white focal core
      canvas.drawCircle(
        pos,
        s.radius * 1.35,
        Paint()..color = Color.fromRGBO(255, 255, 255, a),
      );

      // Prominent 4-point sparkle cross on landmark stars
      if (s.sparkle) {
        final arm = s.radius * 4.4 * (0.85 + 0.15 * layerAlpha);
        final glint = Paint()
          ..color = Color.fromRGBO(255, 255, 255, a * 0.78)
          ..strokeWidth = 1.05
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

  /// Diagonal luminous glimmer sweeping left → right across the hero card.
  void _paintSheen(Canvas canvas, Size size, double progress) {
    final span = size.width * 1.7;
    final x = -size.width * 0.35 + progress * span;
    final rect = Offset.zero & size;
    final peakAlpha = mode == AppThemeMode.pitchBlack ? 0.10 : 0.17;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment(-1.0 + (x / math.max(size.width, 1)) * 2.0, -0.4),
          end: Alignment(
            -1.0 + ((x + size.width * 0.34) / math.max(size.width, 1)) * 2.0,
            1.0,
          ),
          colors: [
            Colors.transparent,
            Colors.white.withValues(alpha: peakAlpha * 0.35),
            Colors.white.withValues(alpha: peakAlpha),
            Colors.white.withValues(alpha: peakAlpha * 0.35),
            Colors.transparent,
          ],
          stops: const [0.0, 0.25, 0.5, 0.75, 1.0],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant _CelestialPainter old) =>
      old.mode != mode || old.phase != phase;
}
