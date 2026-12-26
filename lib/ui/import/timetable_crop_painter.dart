import 'package:flutter/material.dart';

import '../../theme/tokens.dart';

/// Dual-contrast Observatory overlay painter for `TimetableCropEditor`.
class TimetableCropOverlayPainter extends CustomPainter {
  const TimetableCropOverlayPainter({
    required this.imgRect,
    required this.cropRect,
    required this.accent,
    required this.isDark,
    required this.showGrid,
  });

  final Rect imgRect, cropRect;
  final Color accent;
  final bool isDark, showGrid;

  @override
  void paint(Canvas canvas, Size size) {
    final scrim = Path()
      ..addRect(imgRect)
      ..addRect(cropRect)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(
      scrim,
      Paint()..color = isDark ? ObservatoryCropTokens.scrimDark : ObservatoryCropTokens.scrimDawn,
    );

    canvas.drawRect(
      cropRect,
      Paint()
        ..color = ObservatoryCropTokens.frameBorder
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );

    if (showGrid) {
      final gp = Paint()
        ..color = ObservatoryCropTokens.gridLine
        ..strokeWidth = 0.5;
      for (var i = 1; i <= 2; i++) {
        final x = cropRect.left + cropRect.width * i / 3;
        final y = cropRect.top + cropRect.height * i / 3;
        canvas.drawLine(Offset(x, cropRect.top), Offset(x, cropRect.bottom), gp);
        canvas.drawLine(Offset(cropRect.left, y), Offset(cropRect.right, y), gp);
      }
    }

    const len = 20.0;
    final haloPaint = Paint()
      ..color = isDark ? ObservatoryCropTokens.bracketHaloDark : ObservatoryCropTokens.bracketHaloDawn
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 5.0;
    final bracketPaint = Paint()
      ..color = accent
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 3.0;

    void drawCorner(Offset origin, double dx, double dy) {
      final p = Path()
        ..moveTo(origin.dx + dx * len, origin.dy)
        ..lineTo(origin.dx, origin.dy)
        ..lineTo(origin.dx, origin.dy + dy * len);
      canvas.drawPath(p, haloPaint);
      canvas.drawPath(p, bracketPaint);
    }

    drawCorner(cropRect.topLeft, 1, 1);
    drawCorner(cropRect.topRight, -1, 1);
    drawCorner(cropRect.bottomLeft, 1, -1);
    drawCorner(cropRect.bottomRight, -1, -1);
  }

  @override
  bool shouldRepaint(covariant TimetableCropOverlayPainter old) =>
      old.imgRect != imgRect || old.cropRect != cropRect ||
      old.accent != accent || old.isDark != isDark || old.showGrid != showGrid;
}
