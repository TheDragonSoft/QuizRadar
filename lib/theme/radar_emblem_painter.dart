import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/models/models.dart';

/// Restored v5 Calendar-Radar squircle brand emblem rendered directly on Canvas
/// so in-app chrome matches `assets/brand/mark_master.svg` pixel-for-pixel.
///
/// Sweep rotation runs strictly while [isSyncing] is true and reduced-motion is
/// disabled; cleanly stops and resets when idle so `pumpAndSettle()` never hangs.
class ObservatoryEmblem extends StatefulWidget {
  const ObservatoryEmblem({
    super.key,
    required this.mode,
    this.size = 24,
    this.onDarkSky = false,
    this.isSyncing = false,
  });

  final AppThemeMode mode;
  final double size;
  final bool onDarkSky;
  final bool isSyncing;

  @override
  State<ObservatoryEmblem> createState() => _ObservatoryEmblemState();
}

class _ObservatoryEmblemState extends State<ObservatoryEmblem>
    with SingleTickerProviderStateMixin {
  late final AnimationController _sweepCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3600),
  );

  void _syncAnimation() {
    final reducedMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (widget.isSyncing && !reducedMotion) {
      if (!_sweepCtrl.isAnimating) _sweepCtrl.repeat();
    } else {
      if (_sweepCtrl.isAnimating) _sweepCtrl.stop();
      _sweepCtrl.value = 0.0;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimation();
  }

  @override
  void didUpdateWidget(covariant ObservatoryEmblem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isSyncing != widget.isSyncing) _syncAnimation();
  }

  @override
  void dispose() {
    _sweepCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: SizedBox(
          width: widget.size,
          height: widget.size,
          child: CustomPaint(
            painter: RadarEmblemPainter(sweepAnimation: _sweepCtrl),
          ),
        ),
      ),
    );
  }
}

/// CustomPainter implementing the Royal Cobalt Calendar-Radar squircle.
/// Drives sweep animation directly via `super(repaint: sweepAnimation)` and
/// reuses `Paint` objects across paint calls.
class RadarEmblemPainter extends CustomPainter {
  const RadarEmblemPainter({this.sweepTurns = 0.0, this.sweepAnimation})
      : super(repaint: sweepAnimation);

  final double sweepTurns;
  final Animation<double>? sweepAnimation;

  static final Shader _bgShader = const LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF1E3A8A), Color(0xFF1D4ED8), Color(0xFF2563EB)],
  ).createShader(const Rect.fromLTWH(12, 12, 232, 232));

  static final Shader _sweepShader = const LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.centerRight,
    colors: [Color(0x8C60A5FA), Color(0x0038BDF8)],
  ).createShader(const Rect.fromLTWH(128, 60, 76, 76));

  static final Path _sweepPath = Path()
    ..moveTo(128, 136)
    ..lineTo(128, 60)
    ..arcToPoint(
      const Offset(198, 106),
      radius: const Radius.circular(76),
      clockwise: true,
    )
    ..close();

  static final RRect _bgRRect = RRect.fromRectAndRadius(
    const Rect.fromLTWH(12, 12, 232, 232),
    const Radius.circular(56),
  );

  static final RRect _rimRRect = RRect.fromRectAndRadius(
    const Rect.fromLTWH(14, 14, 228, 228),
    const Radius.circular(54),
  );

  static final Paint _fillPaint = Paint();
  static final Paint _strokePaint = Paint()..style = PaintingStyle.stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final s = math.min(size.width, size.height);
    final scale = s / 256.0;
    final isSmall = s <= 24.0;
    final turns = sweepAnimation?.value ?? sweepTurns;
    canvas.save();
    canvas.scale(scale, scale);

    // 1. Royal Cobalt gradient squircle + specular inner rim
    _fillPaint.shader = _bgShader;
    canvas.drawRRect(_bgRRect, _fillPaint);
    _fillPaint.shader = null;

    _strokePaint
      ..strokeCap = StrokeCap.butt
      ..strokeWidth = isSmall ? 6 : 3.5
      ..color = Colors.white.withValues(alpha: 0.22);
    canvas.drawRRect(_rimRRect, _strokePaint);

    // 2. Top calendar binder tabs
    _fillPaint.color = Colors.white.withValues(alpha: 0.92);
    for (final x in const [78.0, 162.0]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, 28, isSmall ? 20 : 16, isSmall ? 30 : 26),
          const Radius.circular(9),
        ),
        _fillPaint,
      );
    }

    const center = Offset(128, 136);

    // 3. Concentric radar scope rings (simplify dashes at <= 24px)
    _strokePaint
      ..strokeWidth = isSmall ? 8 : 5
      ..color = Colors.white.withValues(alpha: isSmall ? 0.34 : 0.24);
    canvas.drawCircle(center, 76, _strokePaint);
    if (isSmall) {
      _strokePaint
        ..strokeWidth = 6
        ..color = Colors.white.withValues(alpha: 0.32);
      canvas.drawCircle(center, 46, _strokePaint);
    } else {
      _drawDashedCircle(canvas, center, 50, 4.2, Colors.white.withValues(alpha: 0.34));
      _strokePaint
        ..strokeCap = StrokeCap.butt
        ..strokeWidth = 4
        ..color = Colors.white.withValues(alpha: 0.46);
      canvas.drawCircle(center, 24, _strokePaint);
    }

    // 4. Sweeping cyan wedge + Solar Gold needle
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(turns * math.pi * 2);
    canvas.translate(-center.dx, -center.dy);

    _fillPaint.shader = _sweepShader;
    canvas.drawPath(_sweepPath, _fillPaint);
    _fillPaint.shader = null;

    _strokePaint
      ..color = const Color(0xFFFACC15)
      ..strokeWidth = isSmall ? 12 : 6.5
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(center, const Offset(184, 84), _strokePaint);
    canvas.restore();

    // 5. Hub & detected exam blips
    _fillPaint.color = Colors.white;
    canvas.drawCircle(center, isSmall ? 14 : 10, _fillPaint);
    if (!isSmall) {
      _fillPaint.color = const Color(0xFF1D4ED8);
      canvas.drawCircle(center, 5, _fillPaint);
    }

    _fillPaint.color = const Color(0xFFFACC15);
    canvas.drawCircle(const Offset(174, 93), isSmall ? 13 : 9.5, _fillPaint);
    if (!isSmall) {
      _strokePaint
        ..strokeCap = StrokeCap.butt
        ..strokeWidth = 3
        ..color = const Color(0x73FACC15);
      canvas.drawCircle(const Offset(174, 93), 15.5, _strokePaint);
      _fillPaint.color = const Color(0xFF34D399);
      canvas.drawCircle(const Offset(92, 112), 6.5, _fillPaint);
      _fillPaint.color = const Color(0xFFF87171);
      canvas.drawCircle(const Offset(156, 166), 6.5, _fillPaint);
    }

    canvas.restore();
  }

  void _drawDashedCircle(
    Canvas canvas,
    Offset center,
    double radius,
    double strokeWidth,
    Color color,
  ) {
    _strokePaint
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..color = color;
    const segments = 16;
    const step = (math.pi * 2) / segments;
    final rect = Rect.fromCircle(center: center, radius: radius);
    for (var i = 0; i < segments; i++) {
      canvas.drawArc(rect, i * step, step * 0.52, false, _strokePaint);
    }
  }

  @override
  bool shouldRepaint(covariant RadarEmblemPainter old) =>
      old.sweepTurns != sweepTurns || old.sweepAnimation != sweepAnimation;
}
