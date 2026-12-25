import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../theme/tokens.dart';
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
                : _MobileBootLayout(colors: c),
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
  const _MobileBootLayout({required this.colors});
  final ObservatoryColors colors;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: ObservatorySpace.lg, vertical: ObservatorySpace.md),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Row(children: [
          ObservatorySkeletonBox(height: 34, isCircle: true),
          SizedBox(width: ObservatorySpace.md),
          ObservatorySkeletonBox(width: 140, height: 18),
          Spacer(),
          ObservatorySkeletonBox(height: 34, isCircle: true),
        ]),
        const SizedBox(height: ObservatorySpace.lg),
        const Expanded(
          child: SingleChildScrollView(physics: NeverScrollableScrollPhysics(), child: RadarListSkeleton(count: 4)),
        ),
        const SizedBox(height: ObservatorySpace.md),
        Center(
          child: Container(
            width: 248,
            height: 58,
            padding: const EdgeInsets.symmetric(horizontal: ObservatorySpace.lg),
            decoration: BoxDecoration(color: colors.dockSurface, borderRadius: ObservatoryRadius.pill, border: Border.all(color: colors.dockBorder)),
            child: const Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              ObservatorySkeletonBox(height: 28, isCircle: true),
              ObservatorySkeletonBox(height: 28, isCircle: true),
              ObservatorySkeletonBox(height: 28, isCircle: true),
              ObservatorySkeletonBox(height: 28, isCircle: true),
            ]),
          ),
        ),
      ]),
    ),
  );
}
