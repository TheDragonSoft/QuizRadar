import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../theme/tokens.dart';

/// Responsive Celestial Observatory theme preview thumbnail built purely from
/// [ObservatorySkyTokens] and [ObservatoryColors] (zero hardcoded hex literals).
class ObservatoryThemePreviewThumbnail extends StatelessWidget {
  const ObservatoryThemePreviewThumbnail({
    super.key,
    required this.mode,
    this.height = 72,
    this.forceMobile = false,
  });

  final AppThemeMode mode;
  final double height;
  final bool forceMobile;

  @override
  Widget build(BuildContext context) {
    final useMobile = forceMobile || MediaQuery.sizeOf(context).width < 600;
    final p = ObservatoryColors.forMode(mode);
    final isDawn = mode == AppThemeMode.solarDawn;

    return ExcludeSemantics(
      child: RepaintBoundary(
        child: useMobile
            ? _MobilePhonePreview(p: p, isDawn: isDawn, height: height)
            : _DesktopHorizonPreview(p: p, isDawn: isDawn, height: height),
      ),
    );
  }
}

class _MobilePhonePreview extends StatelessWidget {
  const _MobilePhonePreview({required this.p, required this.isDawn, required this.height});

  final ObservatoryColors p;
  final bool isDawn;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: p.canvas,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: p.hairlineStrong),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(child: CustomPaint(painter: _MiniSkyPainter(isDawn: isDawn))),
          Padding(
            padding: const EdgeInsets.fromLTRB(7, 6, 7, 5),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    width: 24,
                    height: 5,
                    decoration: BoxDecoration(
                      color: isDawn ? ObservatorySkyTokens.dawnPillFill : ObservatorySkyTokens.glassPillDark,
                      borderRadius: ObservatoryRadius.pill,
                      border: Border.all(
                        color: isDawn ? ObservatorySkyTokens.dawnPillBorder : p.hairlineStrong,
                        width: 0.6,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Expanded(child: _MiniCard(p: p, accentWidth: 28)),
                const SizedBox(height: 5),
                Center(
                  child: Container(
                    width: 56,
                    height: 9,
                    padding: const EdgeInsets.symmetric(horizontal: 7),
                    decoration: BoxDecoration(
                      color: p.dockSurface,
                      borderRadius: ObservatoryRadius.pill,
                      border: Border.all(color: p.dockBorder, width: 0.8),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Container(
                          width: 10,
                          height: 3.5,
                          decoration: BoxDecoration(color: p.accent, borderRadius: ObservatoryRadius.pill),
                        ),
                        for (var i = 0; i < 3; i++) _DockDot(color: p.inkMuted.withValues(alpha: 0.45)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DesktopHorizonPreview extends StatelessWidget {
  const _DesktopHorizonPreview({required this.p, required this.isDawn, required this.height});

  final ObservatoryColors p;
  final bool isDawn;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: p.canvas,
        borderRadius: ObservatoryRadius.chip,
        border: Border.all(color: p.hairlineStrong),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: height * 0.46,
            child: CustomPaint(painter: _MiniSkyPainter(isDawn: isDawn)),
          ),
          Padding(
            padding: const EdgeInsets.all(6),
            child: Row(
              children: [
                Container(
                  width: 13,
                  decoration: BoxDecoration(
                    color: p.rail,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: p.hairline, width: 0.7),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(width: 6, height: 6, decoration: BoxDecoration(color: p.accent, shape: BoxShape.circle)),
                      const SizedBox(height: 4),
                      _DockDot(color: p.inkMuted.withValues(alpha: 0.45)),
                      const SizedBox(height: 3),
                      _DockDot(color: p.inkMuted.withValues(alpha: 0.45)),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(child: _MiniCard(p: p, accentWidth: 26)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniCard extends StatelessWidget {
  const _MiniCard({required this.p, required this.accentWidth});
  final ObservatoryColors p;
  final double accentWidth;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
    decoration: BoxDecoration(
      color: p.surface,
      borderRadius: BorderRadius.circular(6),
      border: Border.all(color: p.hairline, width: 0.8),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Container(
          width: accentWidth,
          height: 3.5,
          decoration: BoxDecoration(color: p.accent, borderRadius: ObservatoryRadius.pill),
        ),
        const SizedBox(height: 4),
        Container(
          width: double.infinity,
          height: 3,
          decoration: BoxDecoration(
            color: p.inkMuted.withValues(alpha: 0.35),
            borderRadius: ObservatoryRadius.pill,
          ),
        ),
      ],
    ),
  );
}

class _DockDot extends StatelessWidget {
  const _DockDot({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 3.5,
    height: 3.5,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}

class _MiniSkyPainter extends CustomPainter {
  const _MiniSkyPainter({required this.isDawn});

  final bool isDawn;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    if (isDawn) {
      const sky = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: [0.0, 0.55, 1.0],
        colors: [
          ObservatorySkyTokens.dawnZenith,
          ObservatorySkyTokens.dawnHorizon,
          ObservatorySkyTokens.dawnCanvasFade,
        ],
      );
      canvas.drawRect(rect, Paint()..shader = sky.createShader(rect));
      final sun = Offset(size.width * 0.78, size.height * 0.24);
      final halo = Paint()
        ..shader = RadialGradient(
          colors: [ObservatorySkyTokens.dawnSunGlow.withValues(alpha: 0.50), ObservatorySkyTokens.dawnCanvasFade],
        ).createShader(Rect.fromCircle(center: sun, radius: 14));
      canvas.drawCircle(sun, 14, halo);
      canvas.drawCircle(sun, 4.2, Paint()..color = ObservatorySkyTokens.dawnSunInner);
      canvas.drawCircle(sun, 2.6, Paint()..color = ObservatorySkyTokens.dawnSunCore);
    } else {
      const sky = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: [0.0, 0.55, 1.0],
        colors: [
          ObservatorySkyTokens.nightZenith,
          ObservatorySkyTokens.nightCosmos,
          ObservatorySkyTokens.nightCanvasFade,
        ],
      );
      canvas.drawRect(rect, Paint()..shader = sky.createShader(rect));
      final stars = [
        (Offset(size.width * 0.64, size.height * 0.20), true),
        (Offset(size.width * 0.77, size.height * 0.14), false),
        (Offset(size.width * 0.87, size.height * 0.26), true),
        (Offset(size.width * 0.71, size.height * 0.32), false),
      ];
      for (final (pt, isGold) in stars) {
        canvas.drawCircle(
          pt,
          isGold ? 1.4 : 1.0,
          Paint()
            ..color = (isGold ? ObservatorySkyTokens.nightGoldStar : ObservatorySkyTokens.nightCoolStar)
                .withValues(alpha: isGold ? 0.90 : 0.65),
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _MiniSkyPainter old) => old.isDawn != isDawn;
}
