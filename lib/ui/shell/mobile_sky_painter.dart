import 'package:flutter/material.dart';

/// Full-bleed celestial constellation sky painter for mobile headers (`< 600px`).
/// Paints deep starlight gradient, subtle radar arcs, plotted constellations,
/// gold star blooms, and a safely-placed Dawn solar glow (upper-left).
class MobileConstellationSkyPainter extends CustomPainter {
  const MobileConstellationSkyPainter({required this.isDawn});
  final bool isDawn;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final grad = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      stops: isDawn ? const [0.0, 0.56, 0.82, 1.0] : const [0.0, 0.52, 0.80, 1.0],
      colors: isDawn
          ? const [Color(0xFF0E2158), Color(0xFF1D4ED8), Color(0x551D4ED8), Color(0x00F8F6F0)]
          : const [Color(0xFF03081C), Color(0xFF0A183D), Color(0x440A183D), Color(0x00000000)],
    );
    canvas.drawRect(rect, Paint()..shader = grad.createShader(rect));

    if (isDawn) {
      final sunCenter = Offset(size.width * 0.30, size.height * 0.24);
      final sunPaint = Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFFFEF08A).withValues(alpha: 0.58),
            const Color(0xFFFDE047).withValues(alpha: 0.16),
            Colors.transparent,
          ],
          stops: const [0.0, 0.42, 1.0],
        ).createShader(Rect.fromCircle(center: sunCenter, radius: 105));
      canvas.drawCircle(sunCenter, 105, sunPaint);
    }

    final arcPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = const Color(0xFF93C5FD).withValues(alpha: isDawn ? 0.18 : 0.14);
    final arcCenter = Offset(size.width * 0.90, size.height * 0.85);
    canvas.drawCircle(arcCenter, 115, arcPaint);
    canvas.drawCircle(
      arcCenter,
      175,
      arcPaint..color = const Color(0xFF93C5FD).withValues(alpha: 0.09),
    );

    final linePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = const Color(0xFFC7D2FE).withValues(alpha: isDawn ? 0.28 : 0.32);

    const c1 = [
      Offset(0.31, 0.18), Offset(0.42, 0.29), Offset(0.54, 0.16),
      Offset(0.65, 0.26), Offset(0.75, 0.12),
    ];
    const c2 = [
      Offset(0.69, 0.43), Offset(0.80, 0.35), Offset(0.89, 0.46), Offset(0.96, 0.34),
    ];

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

    drawChain(c1);
    drawChain(c2);

    final starPaint = Paint()..color = Colors.white.withValues(alpha: isDawn ? 0.72 : 0.85);
    const extraStars = [Offset(0.09, 0.23), Offset(0.24, 0.11), Offset(0.47, 0.42)];
    for (final p in [...c1, ...c2, ...extraStars]) {
      canvas.drawCircle(Offset(p.dx * size.width, p.dy * size.height), 1.35, starPaint);
    }

    for (final g in const [Offset(0.54, 0.16), Offset(0.80, 0.35)]) {
      final pt = Offset(g.dx * size.width, g.dy * size.height);
      final bloom = Paint()
        ..shader = RadialGradient(
          colors: [const Color(0xFFFEF08A).withValues(alpha: 0.72), Colors.transparent],
        ).createShader(Rect.fromCircle(center: pt, radius: 7));
      canvas.drawCircle(pt, 7, bloom);
      canvas.drawCircle(pt, 1.6, Paint()..color = const Color(0xFFFEF08A));
    }
  }

  @override
  bool shouldRepaint(covariant MobileConstellationSkyPainter oldDelegate) =>
      oldDelegate.isDawn != isDawn;
}
