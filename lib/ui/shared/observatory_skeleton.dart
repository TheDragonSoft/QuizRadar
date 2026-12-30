import 'package:flutter/material.dart';

import '../../theme/tokens.dart';
import 'busy_label.dart';
import 'mobile_skeletons.dart';

export 'mobile_skeletons.dart';

class _ObservatoryShimmerScope extends InheritedWidget {
  const _ObservatoryShimmerScope({required this.progress, required super.child});
  final double? progress;

  static double? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ObservatoryShimmerScope>()?.progress;

  static bool hasScope(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ObservatoryShimmerScope>() != null;

  @override
  bool updateShouldNotify(_ObservatoryShimmerScope old) => old.progress != progress;
}

/// Single-controller shimmer host for Observatory geometry skeletons.
/// Stops under `MediaQuery.disableAnimations` so `pumpAndSettle` never hangs.
class ObservatoryShimmer extends StatefulWidget {
  const ObservatoryShimmer({super.key, required this.child});
  final Widget child;

  @override
  State<ObservatoryShimmer> createState() => _ObservatoryShimmerState();
}

class _ObservatoryShimmerState extends State<ObservatoryShimmer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: ObservatoryMotion.shimmer,
  );
  bool _reduced = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = ObservatoryMotion.isReduced(context);
    if (_reduced) {
      if (_controller.isAnimating) _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final content = _reduced
        ? _ObservatoryShimmerScope(progress: null, child: widget.child)
        : AnimatedBuilder(
            animation: _controller,
            builder: (_, child) => _ObservatoryShimmerScope(progress: _controller.value, child: child!),
            child: widget.child,
          );
    return RepaintBoundary(child: ExcludeSemantics(child: content));
  }
}

class _MaybeShimmer extends StatelessWidget {
  const _MaybeShimmer({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      _ObservatoryShimmerScope.hasScope(context) ? child : ObservatoryShimmer(child: child);
}

/// Pure-geometry placeholder bone driven by an ancestor [ObservatoryShimmer].
class ObservatorySkeletonBox extends StatelessWidget {
  const ObservatorySkeletonBox({
    super.key,
    this.width,
    required this.height,
    this.borderRadius = ObservatoryRadius.sm,
    this.isCircle = false,
  });

  final double? width;
  final double height;
  final double borderRadius;
  final bool isCircle;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final progress = _ObservatoryShimmerScope.maybeOf(context);
    final shape = isCircle ? BoxShape.circle : BoxShape.rectangle;
    final radius = isCircle ? null : BorderRadius.circular(borderRadius);
    final decoration = progress == null
        ? BoxDecoration(color: c.shimmerBase, shape: shape, borderRadius: radius)
        : BoxDecoration(
            shape: shape,
            borderRadius: radius,
            gradient: LinearGradient(
              begin: Alignment(-1.6 + progress * 3.2, 0),
              end: Alignment(-0.4 + progress * 3.2, 0),
              colors: [c.shimmerBase, c.shimmerHighlight, c.shimmerBase],
            ),
          );
    return Container(width: isCircle ? height : width, height: height, decoration: decoration);
  }
}

class _SkeletonCard extends StatelessWidget {
  const _SkeletonCard({required this.child, this.padding = 16, this.radius = ObservatoryRadius.card});
  final Widget child;
  final double padding;
  final BorderRadius radius;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(padding),
      decoration: BoxDecoration(color: c.surface, borderRadius: radius, border: Border.all(color: c.hairline)),
      child: child,
    );
  }
}

Widget _boneList(int count, Widget item) => Column(
  crossAxisAlignment: CrossAxisAlignment.stretch,
  children: [for (var i = 0; i < count; i++) ...[if (i > 0) const SizedBox(height: ObservatorySpace.sm), item]],
);

/// Geometry-matched adaptive skeleton for Radar / deadline list surfaces.
class RadarListSkeleton extends StatelessWidget {
  const RadarListSkeleton({
    super.key,
    this.count = 4,
    this.showHero = false,
    this.statusTitle,
    this.statusSubtitle,
  });
  final int count;
  final bool showHero;
  final String? statusTitle;
  final String? statusSubtitle;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final isMobile = MediaQuery.sizeOf(context).width < 600;
    final rowCard = isMobile
        ? const MobileRadarRowSkeleton()
        : const _SkeletonCard(child: Row(children: [
            ObservatorySkeletonBox(width: 4, height: 42, borderRadius: 4),
            SizedBox(width: ObservatorySpace.md),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              ObservatorySkeletonBox(width: 190, height: 14),
              SizedBox(height: ObservatorySpace.sm),
              ObservatorySkeletonBox(width: 128, height: 11),
            ])),
            SizedBox(width: ObservatorySpace.md),
            ObservatorySkeletonBox(width: 64, height: 24, borderRadius: 999),
          ]));
    final heroCard = isMobile
        ? const MobileNextUpHeroSkeleton()
        : const _SkeletonCard(padding: 20, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ObservatorySkeletonBox(width: 96, height: 12),
            SizedBox(height: ObservatorySpace.md),
            ObservatorySkeletonBox(width: 220, height: 24),
            SizedBox(height: ObservatorySpace.sm),
            ObservatorySkeletonBox(width: 160, height: 14),
          ]));

    final bones = _MaybeShimmer(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (showHero) ...[heroCard, const SizedBox(height: ObservatorySpace.md)],
        _boneList(count, rowCard),
      ]),
    );
    if (statusTitle == null && statusSubtitle == null) return bones;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Semantics(liveRegion: true, child: _SkeletonCard(padding: 14, child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: const EdgeInsets.only(top: 2), child: ObservatorySpinner(size: 16, color: c.accent)),
        const SizedBox(width: ObservatorySpace.md),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (statusTitle != null) Text(statusTitle!, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c.ink)),
          if (statusSubtitle != null) ...[const SizedBox(height: 3), Text(statusSubtitle!, style: TextStyle(fontSize: 12.5, color: c.inkMuted))],
        ])),
      ]))),
      const SizedBox(height: ObservatorySpace.md),
      bones,
    ]);
  }
}

/// Geometry-matched adaptive skeleton for chronological schedule timelines.
class ScheduleTimelineSkeleton extends StatelessWidget {
  const ScheduleTimelineSkeleton({super.key, this.count = 4, this.showStrip = false});
  final int count;
  final bool showStrip;

  @override
  Widget build(BuildContext context) {
    final isMobile = MediaQuery.sizeOf(context).width < 600;
    return _MaybeShimmer(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (isMobile && showStrip) ...[
          const MobileScheduleStripSkeleton(),
          const SizedBox(height: ObservatorySpace.md),
        ],
        _boneList(count, _SkeletonCard(
          padding: 14,
          radius: isMobile ? ObservatoryRadius.sheet : ObservatoryRadius.card,
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              ObservatorySkeletonBox(width: 44, height: 12),
              SizedBox(height: ObservatorySpace.xs),
              ObservatorySkeletonBox(width: 34, height: 10),
            ]),
            const SizedBox(width: ObservatorySpace.md),
            ObservatorySkeletonBox(width: isMobile ? 4 : 10, height: isMobile ? 38 : 10, borderRadius: 4, isCircle: !isMobile),
            const SizedBox(width: ObservatorySpace.md),
            const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              ObservatorySkeletonBox(width: 180, height: 14),
              SizedBox(height: ObservatorySpace.sm),
              ObservatorySkeletonBox(width: 112, height: 11),
            ])),
          ]),
        )),
      ]),
    );
  }
}

/// Geometry-matched adaptive skeleton for course/subject list views.
class CoursesListSkeleton extends StatelessWidget {
  const CoursesListSkeleton({super.key, this.count = 4});
  final int count;

  @override
  Widget build(BuildContext context) {
    final isMobile = MediaQuery.sizeOf(context).width < 600;
    return _MaybeShimmer(
      child: _boneList(count, _SkeletonCard(
        padding: isMobile ? 14 : 16,
        radius: isMobile ? ObservatoryRadius.sheet : ObservatoryRadius.card,
        child: Row(children: [
          ObservatorySkeletonBox(width: isMobile ? 10 : 36, height: isMobile ? 44 : 36, borderRadius: isMobile ? 6 : ObservatoryRadius.sm, isCircle: !isMobile),
          const SizedBox(width: ObservatorySpace.md),
          const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ObservatorySkeletonBox(width: 210, height: 14),
            SizedBox(height: ObservatorySpace.sm),
            ObservatorySkeletonBox(width: 104, height: 11),
          ])),
          const SizedBox(width: ObservatorySpace.sm),
          ObservatorySkeletonBox(width: isMobile ? 46 : 28, height: 22, borderRadius: 999),
        ]),
      )),
    );
  }
}

/// Skeleton shown while extracting timetable slots from an image or PDF.
class OcrPreviewSkeleton extends StatelessWidget {
  const OcrPreviewSkeleton({super.key, required this.stageLabel, this.rows = 4});
  final String stageLabel;
  final int rows;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Semantics(liveRegion: true, child: Row(children: [
        ObservatorySpinner(size: 14, color: c.accent),
        const SizedBox(width: ObservatorySpace.sm),
        Flexible(child: Text(stageLabel, maxLines: 1, overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: c.inkSecondary))),
      ])),
      const SizedBox(height: ObservatorySpace.md),
      _MaybeShimmer(child: _boneList(rows, const _SkeletonCard(padding: 12, child: Row(children: [
        ObservatorySkeletonBox(width: 56, height: 12),
        SizedBox(width: ObservatorySpace.md),
        Expanded(child: ObservatorySkeletonBox(height: 14)),
        SizedBox(width: ObservatorySpace.md),
        ObservatorySkeletonBox(width: 48, height: 12),
      ])))),
    ]);
  }
}
