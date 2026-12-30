import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/tokens.dart';

/// Bespoke astronomical line-art emblems for empty states (`10-MOBILE-UX-OVERHAUL.md`).
enum ObservatoryEmptyEmblemKind {
  radarClearSky,
  scheduleClearDay,
  coursesUncharted,
  syncSignal,
}

/// Clean, honest Celestial Observatory empty-state card with bespoke hairline
/// astronomical artwork, plain copy, and optional primary/secondary actions.
class ObservatoryEmptyState extends StatelessWidget {
  const ObservatoryEmptyState({
    super.key,
    required this.emblem,
    required this.title,
    required this.body,
    this.primaryAction,
    this.secondaryAction,
    this.compact = false,
  });

  final ObservatoryEmptyEmblemKind emblem;
  final String title;
  final String body;
  final Widget? primaryAction;
  final Widget? secondaryAction;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final tt = Theme.of(context).textTheme;
    final pad = compact ? ObservatorySpace.lg : ObservatorySpace.xl;

    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(pad),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: ObservatoryRadius.sheet,
        border: Border.all(color: c.hairline),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ObservatoryEmptyEmblem(kind: emblem, size: compact ? 64 : 76),
          const SizedBox(height: ObservatorySpace.md),
          Text(
            title,
            textAlign: TextAlign.center,
            style: tt.titleMedium?.copyWith(color: c.ink),
          ),
          const SizedBox(height: ObservatorySpace.xs),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 340),
            child: Text(
              body,
              textAlign: TextAlign.center,
              style: tt.bodyMedium?.copyWith(color: c.inkMuted),
            ),
          ),
          if (primaryAction != null || secondaryAction != null) ...[
            const SizedBox(height: ObservatorySpace.lg),
            Wrap(
              spacing: ObservatorySpace.sm,
              runSpacing: ObservatorySpace.sm,
              alignment: WrapAlignment.center,
              children: [
                if (primaryAction != null) primaryAction!,
                if (secondaryAction != null) secondaryAction!,
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Isolated `RepaintBoundary` + `ExcludeSemantics` hairline astronomical emblem.
class ObservatoryEmptyEmblem extends StatelessWidget {
  const ObservatoryEmptyEmblem({
    super.key,
    required this.kind,
    this.size = 76,
  });

  final ObservatoryEmptyEmblemKind kind;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: SizedBox(
          width: size,
          height: size,
          child: CustomPaint(
            painter: _EmptyEmblemPainter(
              kind: kind,
              accent: c.accent,
              gold: c.solarGold,
              hairline: c.hairlineStrong,
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyEmblemPainter extends CustomPainter {
  const _EmptyEmblemPainter({
    required this.kind,
    required this.accent,
    required this.gold,
    required this.hairline,
  });

  final ObservatoryEmptyEmblemKind kind;
  final Color accent;
  final Color gold;
  final Color hairline;

  Paint _stroke(Color color, [double width = 1.25]) => Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..color = color;

  Paint _fill(Color color) => Paint()
    ..style = PaintingStyle.fill
    ..color = color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final r = size.shortestSide * 0.42;

    switch (kind) {
      case ObservatoryEmptyEmblemKind.radarClearSky:
        _paintRadarClearSky(canvas, center, r);
      case ObservatoryEmptyEmblemKind.scheduleClearDay:
        _paintScheduleClearDay(canvas, center, r);
      case ObservatoryEmptyEmblemKind.coursesUncharted:
        _paintCoursesUncharted(canvas, center, r);
      case ObservatoryEmptyEmblemKind.syncSignal:
        _paintSyncSignal(canvas, center, r);
    }
  }

  void _paintRadarClearSky(Canvas canvas, Offset c, double r) {
    canvas.drawCircle(c, r, _stroke(hairline));
    canvas.drawCircle(c, r * 0.64, _stroke(hairline.withValues(alpha: 0.7)));
    canvas.drawCircle(c, r * 0.30, _stroke(accent.withValues(alpha: 0.45)));
    canvas.drawLine(
      Offset(c.dx - r * 1.08, c.dy),
      Offset(c.dx + r * 1.08, c.dy),
      _stroke(hairline.withValues(alpha: 0.5), 1.0),
    );
    canvas.drawLine(
      Offset(c.dx, c.dy - r * 1.08),
      Offset(c.dx, c.dy + r * 1.08),
      _stroke(hairline.withValues(alpha: 0.5), 1.0),
    );
    final sweepEnd = Offset(
      c.dx + r * 0.88 * math.cos(-math.pi / 4),
      c.dy + r * 0.88 * math.sin(-math.pi / 4),
    );
    canvas.drawLine(c, sweepEnd, _stroke(accent, 1.4));
    canvas.drawCircle(c, 2.8, _fill(accent));
    _drawFourPointStar(canvas, Offset(c.dx + r * 0.46, c.dy - r * 0.50), 5.0, gold);
  }

  void _paintScheduleClearDay(Canvas canvas, Offset c, double r) {
    final horizonY = c.dy + r * 0.35;
    canvas.drawLine(
      Offset(c.dx - r, horizonY),
      Offset(c.dx + r, horizonY),
      _stroke(hairline),
    );
    final arcRect = Rect.fromCircle(
      center: Offset(c.dx, horizonY),
      radius: r * 0.76,
    );
    canvas.drawArc(arcRect, math.pi, math.pi, false, _stroke(accent.withValues(alpha: 0.65)));
    final sunPos = Offset(c.dx, horizonY - r * 0.76);
    canvas.drawCircle(sunPos, 6.0, _stroke(gold, 1.35));
    canvas.drawCircle(sunPos, 2.4, _fill(gold));
    canvas.drawCircle(Offset(c.dx - r * 0.64, c.dy - r * 0.14), 2.0, _fill(hairline));
    canvas.drawCircle(Offset(c.dx + r * 0.64, c.dy - r * 0.14), 2.0, _fill(hairline));
  }

  void _paintCoursesUncharted(Canvas canvas, Offset c, double r) {
    final pts = [
      Offset(c.dx - r * 0.78, c.dy + r * 0.25),
      Offset(c.dx - r * 0.25, c.dy - r * 0.38),
      Offset(c.dx + r * 0.24, c.dy + r * 0.08),
      Offset(c.dx + r * 0.76, c.dy - r * 0.46),
    ];
    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 1; i < pts.length; i++) {
      path.lineTo(pts[i].dx, pts[i].dy);
    }
    canvas.drawPath(path, _stroke(hairline));
    canvas.drawCircle(c, r * 0.92, _stroke(hairline.withValues(alpha: 0.45), 1.0));
    for (var i = 0; i < pts.length; i++) {
      final isKey = i == 1 || i == 3;
      canvas.drawCircle(pts[i], isKey ? 3.2 : 2.4, _fill(isKey ? accent : hairline));
    }
    _drawFourPointStar(canvas, pts.last, 5.5, gold);
  }

  void _paintSyncSignal(Canvas canvas, Offset c, double r) {
    canvas.drawCircle(c, 3.5, _fill(accent));
    for (final factor in const [0.38, 0.68, 0.96]) {
      final rect = Rect.fromCircle(center: c, radius: r * factor);
      final col = factor < 0.7 ? accent.withValues(alpha: 0.75) : hairline;
      canvas.drawArc(rect, -math.pi * 0.75, math.pi * 0.5, false, _stroke(col));
      canvas.drawArc(rect, math.pi * 0.25, math.pi * 0.5, false, _stroke(col));
    }
    _drawFourPointStar(canvas, Offset(c.dx + r * 0.62, c.dy - r * 0.62), 4.5, gold);
  }

  void _drawFourPointStar(Canvas canvas, Offset c, double r, Color color) {
    final p = _stroke(color, 1.25);
    canvas.drawLine(Offset(c.dx - r, c.dy), Offset(c.dx + r, c.dy), p);
    canvas.drawLine(Offset(c.dx, c.dy - r), Offset(c.dx, c.dy + r), p);
  }

  @override
  bool shouldRepaint(covariant _EmptyEmblemPainter old) =>
      old.kind != kind ||
      old.accent != accent ||
      old.gold != gold ||
      old.hairline != hairline;
}
