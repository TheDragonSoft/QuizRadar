import 'package:flutter/material.dart';

import '../../theme/tokens.dart';
import 'observatory_skeleton.dart';

/// Geometry-matched skeleton for the mobile Radar Next-Up hero card (`< 600px`).
class MobileNextUpHeroSkeleton extends StatelessWidget {
  const MobileNextUpHeroSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: c.hairline),
      ),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            ObservatorySkeletonBox(width: 68, height: 22, borderRadius: 999),
            SizedBox(width: ObservatorySpace.sm),
            ObservatorySkeletonBox(width: 112, height: 12),
            Spacer(),
            ObservatorySkeletonBox(width: 48, height: 22, borderRadius: 999),
          ]),
          SizedBox(height: ObservatorySpace.md),
          ObservatorySkeletonBox(width: 210, height: 20),
          SizedBox(height: ObservatorySpace.sm),
          ObservatorySkeletonBox(width: 148, height: 12),
          SizedBox(height: ObservatorySpace.md),
          Row(children: [
            ObservatorySkeletonBox(width: 84, height: 26, borderRadius: 999),
            SizedBox(width: ObservatorySpace.sm),
            ObservatorySkeletonBox(width: 72, height: 26, borderRadius: 999),
          ]),
        ],
      ),
    );
  }
}

/// Geometry-matched skeleton for the mobile 7-day horizontal date strip (`< 600px`).
class MobileScheduleStripSkeleton extends StatelessWidget {
  const MobileScheduleStripSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: ObservatoryRadius.sheet,
        border: Border.all(color: c.hairline),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          for (var i = 0; i < 7; i++)
            const Column(mainAxisSize: MainAxisSize.min, children: [
              ObservatorySkeletonBox(width: 24, height: 10),
              SizedBox(height: 6),
              ObservatorySkeletonBox(width: 30, height: 30, isCircle: true),
              SizedBox(height: 5),
              ObservatorySkeletonBox(width: 6, height: 6, isCircle: true),
            ]),
        ],
      ),
    );
  }
}

/// Mobile-geometry Radar row placeholder card (`< 600px`).
class MobileRadarRowSkeleton extends StatelessWidget {
  const MobileRadarRowSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: ObservatoryRadius.sheet,
        border: Border.all(color: c.hairline),
      ),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            ObservatorySkeletonBox(width: 8, height: 8, isCircle: true),
            SizedBox(width: ObservatorySpace.sm),
            ObservatorySkeletonBox(width: 116, height: 11),
            Spacer(),
            ObservatorySkeletonBox(width: 56, height: 22, borderRadius: 999),
          ]),
          SizedBox(height: ObservatorySpace.sm),
          ObservatorySkeletonBox(width: 196, height: 15),
          SizedBox(height: 6),
          ObservatorySkeletonBox(width: 132, height: 11),
        ],
      ),
    );
  }
}
