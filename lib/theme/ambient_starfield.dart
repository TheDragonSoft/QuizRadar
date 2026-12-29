import 'package:flutter/material.dart';

import '../core/models/models.dart';
import 'celestial_sky_stars.dart';

/// 100% static full-viewport celestial backdrop layered behind `AppShell`
/// (`05-DESIGN-AND-BRAND.md`): crisp gold/white stars on pure OLED black in
/// Obsidian Night, and a whisper-quiet sunlit zenith wash in Solar Dawn.
///
/// Uses zero `AnimationController`s and isolates paint via `RepaintBoundary` +
/// `IgnorePointer`, keeping foreground cards crisp and WCAG AA legible.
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
    if (mode == AppThemeMode.solarDawn) {
      _paintSolarDawnAtmosphere(canvas, size);
      return;
    }
    _paintObsidianNightStars(canvas, size);
  }

  void _paintSolarDawnAtmosphere(Canvas canvas, Size size) {
    final sunOrigin = Offset(size.width * 0.88, size.height * 0.08);
    final sunR = size.width * 0.42;
    canvas.drawCircle(
      sunOrigin,
      sunR,
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0x28FDE68A), Color(0x0FFEF3C7), Color(0x00F8F6F0)],
          stops: [0.0, 0.46, 1.0],
        ).createShader(Rect.fromCircle(center: sunOrigin, radius: sunR)),
    );
    canvas.drawCircle(
      sunOrigin,
      sunR * 0.48,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..color = const Color(0x10B45309),
    );
  }

  void _paintObsidianNightStars(Canvas canvas, Size size) {
    // Whisper-subtle deep zenith depth so pure OLED black stays dominant
    final topRight = Offset(size.width * 0.85, size.height * 0.12);
    final r1 = size.width * 0.42;
    canvas.drawCircle(
      topRight,
      r1,
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0x101E1B4B), Color(0x00000000)],
        ).createShader(Rect.fromCircle(center: topRight, radius: r1)),
    );

    final bottomLeft = Offset(size.width * 0.16, size.height * 0.84);
    final r2 = size.width * 0.34;
    canvas.drawCircle(
      bottomLeft,
      r2,
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0x0C172554), Color(0x00000000)],
        ).createShader(Rect.fromCircle(center: bottomLeft, radius: r2)),
    );

    // 60 static gold & cool-white stars visible in open black canvas margins
    const minAlpha = 0.16;
    const maxAlpha = 0.38;
    for (var i = 0; i < kAmbientStars.length; i++) {
      final s = kAmbientStars[i];
      final a = (minAlpha + (s.baseAlpha - 0.55) / 0.45 * (maxAlpha - minAlpha))
          .clamp(minAlpha, maxAlpha);
      final pos = Offset(s.x * size.width, s.y * size.height);
      final color = s.warmGold
          ? Color.fromRGBO(254, 240, 138, a)
          : Color.fromRGBO(226, 232, 240, a);
      canvas.drawCircle(pos, s.radius * 2.4, Paint()..color = color.withValues(alpha: a * 0.36));
      canvas.drawCircle(pos, s.radius, Paint()..color = color);
      if (s.warmGold && i % 9 == 0) {
        final arm = s.radius * 3.4;
        final glint = Paint()
          ..color = color.withValues(alpha: a * 0.65)
          ..strokeWidth = 0.8
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(Offset(pos.dx - arm, pos.dy), Offset(pos.dx + arm, pos.dy), glint);
        canvas.drawLine(Offset(pos.dx, pos.dy - arm), Offset(pos.dx, pos.dy + arm), glint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _AmbientStarfieldPainter old) => old.mode != mode;
}
