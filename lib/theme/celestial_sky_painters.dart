import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/models/models.dart';

class EmblemPainter extends CustomPainter {
  const EmblemPainter({required this.ringColor, required this.star});

  final Color ringColor;
  final Color star;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    canvas.drawCircle(
      center,
      size.width * 0.44,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = ringColor,
    );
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
  bool shouldRepaint(covariant EmblemPainter old) =>
      old.ringColor != ringColor || old.star != star;
}

class _Star {
  const _Star(this.x, this.y, this.radius, this.baseAlpha, this.layerB, {this.sparkle = false});
  final double x;
  final double y;
  final double radius;
  final double baseAlpha;
  final bool layerB;
  final bool sparkle;
}

const _nightStars = <_Star>[
  _Star(0.47, 0.24, 1.45, 0.94, false, sparkle: true),
  _Star(0.54, 0.38, 1.20, 0.86, true),
  _Star(0.62, 0.20, 1.65, 0.98, false, sparkle: true),
  _Star(0.69, 0.36, 1.25, 0.88, true),
  _Star(0.76, 0.22, 1.45, 0.92, false, sparkle: true),
  _Star(0.84, 0.16, 1.70, 0.98, false, sparkle: true),
  _Star(0.91, 0.32, 1.25, 0.85, true),
  _Star(0.86, 0.58, 1.35, 0.88, false),
  _Star(0.05, 0.18, 1.30, 0.85, false),
  _Star(0.14, 0.42, 1.15, 0.82, true),
  _Star(0.28, 0.26, 1.40, 0.86, false, sparkle: true),
  _Star(0.36, 0.10, 1.55, 0.88, true, sparkle: true),
  _Star(0.41, 0.68, 1.15, 0.78, true),
  _Star(0.60, 0.62, 1.45, 0.88, true, sparkle: true),
  _Star(0.75, 0.50, 1.40, 0.90, true, sparkle: true),
  _Star(0.93, 0.72, 1.35, 0.86, true),
  _Star(0.95, 0.48, 1.45, 0.86, true, sparkle: true),
];

const _constellationEdges = <(int, int)>[(0, 1), (1, 2), (2, 3), (3, 4), (5, 6), (6, 7)];

const _dayStars = <_Star>[
  _Star(0.08, 0.24, 1.0, 0.30, false),
  _Star(0.26, 0.30, 0.95, 0.34, false),
  _Star(0.44, 0.20, 1.1, 0.32, false),
  _Star(0.54, 0.44, 1.0, 0.28, true),
  _Star(0.62, 0.24, 1.2, 0.38, false),
  _Star(0.76, 0.38, 1.05, 0.30, false),
];

/// Restrained Celestial Observatory backdrop painter (zero sheen glare).
class CelestialSkyPainter extends CustomPainter {
  const CelestialSkyPainter({required this.mode, required this.phase});

  final AppThemeMode mode;
  final double phase;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final breath = 0.5 + 0.5 * math.sin(phase * 2 * math.pi);

    final gradientColors = switch (mode) {
      AppThemeMode.solarDawn => const [Color(0xFF1E3A8A), Color(0xFF1E40AF), Color(0xFF1D4ED8)],
      AppThemeMode.obsidianNight => const [Color(0xFF0F172A), Color(0xFF172554), Color(0xFF1E1B4B)],
      AppThemeMode.pitchBlack => const [Color(0xFF04060D), Color(0xFF090E1B), Color(0xFF060913)],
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
      _paintStarryNightSky(canvas, size, breath, isPitchBlack: mode == AppThemeMode.pitchBlack);
    }
  }

  void _paintSolarDaySky(Canvas canvas, Size size, double breath) {
    for (final s in _dayStars) {
      final pos = Offset(s.x * size.width, s.y * size.height);
      final a = s.baseAlpha * (0.75 + 0.25 * breath);
      canvas.drawCircle(pos, s.radius * 2.4, Paint()..color = Color.fromRGBO(224, 231, 255, a * 0.40));
      canvas.drawCircle(pos, s.radius * 1.2, Paint()..color = Color.fromRGBO(255, 255, 255, a));
    }
    final sunCenter = Offset(size.width * 0.94, size.height * 0.08);
    final coronaR = math.min(size.width * 0.30, 210.0) * (0.96 + 0.04 * breath);
    canvas.drawCircle(
      sunCenter,
      coronaR,
      Paint()
        ..shader = RadialGradient(
          colors: [
            Color.fromRGBO(254, 240, 138, 0.44 + 0.05 * breath),
            Color.fromRGBO(251, 191, 36, 0.26 + 0.04 * breath),
            const Color(0x18F59E0B),
            const Color(0x00F59E0B),
          ],
          stops: const [0.0, 0.35, 0.65, 1.0],
        ).createShader(Rect.fromCircle(center: sunCenter, radius: coronaR)),
    );
    canvas.drawCircle(
      sunCenter,
      64 + 2 * breath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.85
        ..color = Color.fromRGBO(254, 243, 199, 0.24 + 0.05 * breath),
    );
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [Color(0x4A172554), Color(0x281E3A8A), Color(0x001E3A8A)],
          stops: [0.0, 0.58, 0.92],
        ).createShader(Offset.zero & size),
    );
  }

  void _paintStarryNightSky(Canvas canvas, Size size, double breath, {required bool isPitchBlack}) {
    if (!isPitchBlack) {
      final glowCenter = Offset(size.width * 0.78, size.height * 0.22);
      canvas.drawCircle(
        glowCenter,
        size.width * 0.45,
        Paint()
          ..shader = const RadialGradient(
            colors: [Color(0x326366F1), Color(0x123B82F6), Color(0x00000000)],
            stops: [0.0, 0.52, 1.0],
          ).createShader(Rect.fromCircle(center: glowCenter, radius: size.width * 0.45)),
      );
    }
    canvas.drawArc(
      Rect.fromCenter(center: Offset(size.width * 0.55, size.height * 2.15), width: size.width * 1.38, height: size.height * 2.5),
      math.pi * 1.15,
      math.pi * 0.72,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.75
        ..color = isPitchBlack ? const Color(0x1A93C5FD) : const Color(0x2893C5FD),
    );
    final linePaint = Paint()
      ..strokeWidth = 0.75
      ..color = isPitchBlack ? const Color(0x28C7D2FE) : const Color(0x38C7D2FE);
    for (final (a, b) in _constellationEdges) {
      final sa = _nightStars[a];
      final sb = _nightStars[b];
      canvas.drawLine(Offset(sa.x * size.width, sa.y * size.height), Offset(sb.x * size.width, sb.y * size.height), linePaint);
    }
    final alphaA = 0.65 + 0.35 * breath;
    final alphaB = 0.65 + 0.35 * (1.0 - breath);
    for (final s in _nightStars) {
      final layerAlpha = s.layerB ? alphaB : alphaA;
      final leftMask = s.x < 0.38 ? 0.48 : 1.0;
      final a = (s.baseAlpha * layerAlpha * leftMask * (isPitchBlack ? 0.90 : 1.0)).clamp(0.10, 1.0);
      final pos = Offset(s.x * size.width, s.y * size.height);
      canvas.drawCircle(pos, s.radius * 3.0, Paint()..color = Color.fromRGBO(199, 210, 254, a * 0.34));
      canvas.drawCircle(pos, s.radius * 1.3, Paint()..color = Color.fromRGBO(255, 255, 255, a));
      if (s.sparkle) {
        final arm = s.radius * 4.0 * (0.85 + 0.15 * layerAlpha);
        final glint = Paint()
          ..color = Color.fromRGBO(255, 255, 255, a * 0.75)
          ..strokeWidth = 1.0
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(Offset(pos.dx - arm, pos.dy), Offset(pos.dx + arm, pos.dy), glint);
        canvas.drawLine(Offset(pos.dx, pos.dy - arm), Offset(pos.dx, pos.dy + arm), glint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant CelestialSkyPainter old) =>
      old.mode != mode || old.phase != phase;
}
