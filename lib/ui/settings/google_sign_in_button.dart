import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../shared/busy_label.dart';

/// Official Google Identity styled "Sign in with Google" button featuring
/// the 4-color Google "G" mark and authentic light/dark neutral surfaces.
class GoogleSignInButton extends StatelessWidget {
  const GoogleSignInButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.busy = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF131314) : Colors.white;
    final fg = isDark ? const Color(0xFFE3E3E3) : const Color(0xFF1F1F1F);
    final border = isDark ? const Color(0xFF8E918F) : const Color(0xFF747775);

    return Material(
      color: bg,
      shape: StadiumBorder(side: BorderSide(color: border, width: 1)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: busy ? null : onPressed,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (busy)
                ObservatorySpinner(size: 18, color: fg)
              else
                const GoogleGMark(size: 18),
              const SizedBox(width: 12),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.1,
                    color: fg,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Standalone 4-color Google "G" mark reusable in source cards and buttons.
class GoogleGMark extends StatelessWidget {
  const GoogleGMark({super.key, this.size = 18});

  final double size;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: const CustomPaint(painter: _GoogleGPainter()),
      );
}

class _GoogleGPainter extends CustomPainter {
  const _GoogleGPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final stroke = size.width * 0.21;
    final radius = (size.width - stroke) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    Paint arc(Color color) => Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.butt;

    // Official 4-color Google G arcs
    // Red (top)
    canvas.drawArc(rect, -math.pi * 0.80, math.pi * 0.56, false, arc(const Color(0xFFEA4335)));
    // Yellow (left)
    canvas.drawArc(rect, math.pi * 0.78, math.pi * 0.44, false, arc(const Color(0xFFFBBC05)));
    // Green (bottom)
    canvas.drawArc(rect, math.pi * 0.16, math.pi * 0.64, false, arc(const Color(0xFF34A853)));
    // Blue (right + horizontal crossbar)
    canvas.drawArc(rect, -math.pi * 0.04, math.pi * 0.24, false, arc(const Color(0xFF4285F4)));

    final barPaint = Paint()
      ..color = const Color(0xFF4285F4)
      ..style = PaintingStyle.fill;
    canvas.drawRect(
      Rect.fromLTWH(
        center.dx,
        center.dy - stroke * 0.46,
        radius + stroke * 0.48,
        stroke * 0.92,
      ),
      barPaint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
