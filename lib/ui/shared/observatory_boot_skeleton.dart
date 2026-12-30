import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../theme/tokens.dart';
import '../shell/mobile_sky_painter.dart';
import 'observatory_skeleton.dart';

/// Adaptive launch skeleton safe to render before theme state finishes loading.
class ObservatoryBootSkeleton extends StatelessWidget {
  const ObservatoryBootSkeleton({super.key, required this.mode});
  final AppThemeMode mode;

  @override
  Widget build(BuildContext context) {
    final c = ObservatoryColors.forMode(mode);
    return Theme(
      data: Theme.of(context).copyWith(extensions: [c]),
      child: Material(
        color: c.canvas,
        child: ObservatoryShimmer(
          child: LayoutBuilder(
            builder: (_, constraints) => constraints.maxWidth >= 960
                ? _DesktopBootLayout(colors: c)
                : _MobileBootLayout(colors: c, isDawn: mode == AppThemeMode.solarDawn),
          ),
        ),
      ),
    );
  }
}

class _DesktopBootLayout extends StatelessWidget {
  const _DesktopBootLayout({required this.colors});
  final ObservatoryColors colors;

  @override
  Widget build(BuildContext context) => Row(children: [
    Container(
      width: 72,
      color: colors.rail,
      padding: const EdgeInsets.symmetric(vertical: ObservatorySpace.lg),
      child: const Column(children: [
        ObservatorySkeletonBox(height: 36, isCircle: true),
        SizedBox(height: ObservatorySpace.xl),
        ObservatorySkeletonBox(width: 40, height: 40),
        SizedBox(height: ObservatorySpace.md),
        ObservatorySkeletonBox(width: 40, height: 40),
        SizedBox(height: ObservatorySpace.md),
        ObservatorySkeletonBox(width: 40, height: 40),
        Spacer(),
        ObservatorySkeletonBox(width: 36, height: 36),
      ]),
    ),
    Container(width: 1, color: colors.hairline),
    Expanded(
      child: Column(children: [
        Container(
          height: 60,
          padding: const EdgeInsets.symmetric(horizontal: ObservatorySpace.xl),
          decoration: BoxDecoration(color: colors.commandBar, border: Border(bottom: BorderSide(color: colors.hairline))),
          child: const Row(children: [
            ObservatorySkeletonBox(width: 180, height: 18),
            Spacer(),
            ObservatorySkeletonBox(width: 120, height: 32, borderRadius: 999),
            SizedBox(width: ObservatorySpace.sm),
            ObservatorySkeletonBox(height: 32, isCircle: true),
          ]),
        ),
        const Expanded(
          child: Padding(
            padding: EdgeInsets.all(ObservatorySpace.xl),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(flex: 5, child: RadarListSkeleton(count: 3, showHero: true)),
              SizedBox(width: ObservatorySpace.xl),
              Expanded(flex: 4, child: ScheduleTimelineSkeleton(count: 4)),
            ]),
          ),
        ),
      ]),
    ),
  ]);
}

class _MobileBootLayout extends StatelessWidget {
  const _MobileBootLayout({required this.colors, required this.isDawn});
  final ObservatoryColors colors;
  final bool isDawn;

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.paddingOf(context).top;
    final bottomPad = math.max(12.0, MediaQuery.paddingOf(context).bottom + 8.0);
    return Stack(
      children: [
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: topPad + 210,
          child: RepaintBoundary(
            child: CustomPaint(
              painter: MobileConstellationSkyPainter(isDawn: isDawn),
            ),
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(16, topPad + 12, 16, 12),
              child: const Row(children: [
                ObservatorySkeletonBox(height: 28, isCircle: true),
                SizedBox(width: ObservatorySpace.sm),
                ObservatorySkeletonBox(width: 112, height: 28, borderRadius: 999),
                Spacer(),
                ObservatorySkeletonBox(height: 36, isCircle: true),
                SizedBox(width: ObservatorySpace.sm),
                ObservatorySkeletonBox(height: 36, isCircle: true),
              ]),
            ),
            const Expanded(
              child: SingleChildScrollView(
                physics: NeverScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(16, 4, 16, 96),
                child: RadarListSkeleton(count: 3, showHero: true),
              ),
            ),
          ],
        ),
        Positioned(
          left: 14,
          right: 14,
          bottom: bottomPad,
          child: Row(
            children: [
              Expanded(
                child: Container(
                  height: 58,
                  padding: const EdgeInsets.symmetric(horizontal: ObservatorySpace.lg),
                  decoration: BoxDecoration(
                    color: colors.dockSurface,
                    borderRadius: ObservatoryRadius.pill,
                    border: Border.all(color: colors.dockBorder),
                  ),
                  child: const Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      ObservatorySkeletonBox(height: 28, isCircle: true),
                      ObservatorySkeletonBox(height: 28, isCircle: true),
                      ObservatorySkeletonBox(height: 28, isCircle: true),
                      ObservatorySkeletonBox(height: 28, isCircle: true),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              const ObservatorySkeletonBox(height: 56, isCircle: true),
            ],
          ),
        ),
      ],
    );
  }
}
