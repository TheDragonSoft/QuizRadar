import 'package:flutter/material.dart';

import '../../theme/tokens.dart';

/// Sleek linear attendance progress bar with a target threshold notch.
///
/// Renders `c.calm` when meeting or exceeding [targetPercent] and `c.critical`
/// when below target. Shared by mobile course cards and `CourseGradesTab`.
class CourseAttendanceProgressBar extends StatelessWidget {
  const CourseAttendanceProgressBar({
    super.key,
    required this.percent,
    required this.targetPercent,
    this.compact = false,
  });

  final double percent;
  final double targetPercent;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final clampedPct = (percent / 100.0).clamp(0.0, 1.0);
    final clampedTarget = (targetPercent / 100.0).clamp(0.05, 0.98);
    final below = percent < targetPercent;
    final fillColor = below ? c.critical : c.calm;
    final barHeight = compact ? 5.0 : 7.0;
    final notchHeight = compact ? 11.0 : 14.0;

    return Semantics(
      label:
          'Attendance ${percent.toStringAsFixed(1)} percent, target ${targetPercent.toStringAsFixed(0)} percent',
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final fillWidth = width * clampedPct;
          final notchX = (width * clampedTarget).clamp(1.0, width - 2.0);

          return SizedBox(
            height: notchHeight,
            child: Stack(
              alignment: Alignment.centerLeft,
              clipBehavior: Clip.none,
              children: [
                Container(
                  width: width,
                  height: barHeight,
                  decoration: BoxDecoration(
                    color: c.surfaceElevated,
                    borderRadius: ObservatoryRadius.pill,
                    border: Border.all(
                      color: c.hairline,
                      width: 0.75,
                    ),
                  ),
                ),
                AnimatedContainer(
                  duration: ObservatoryMotion.resolve(
                    context,
                    ObservatoryMotion.standard,
                  ),
                  curve: ObservatoryMotion.enterCurve,
                  width: fillWidth,
                  height: barHeight,
                  decoration: BoxDecoration(
                    color: fillColor,
                    borderRadius: ObservatoryRadius.pill,
                  ),
                ),
                Positioned(
                  left: notchX - 1.0,
                  top: 0,
                  bottom: 0,
                  child: ExcludeSemantics(
                    child: Container(
                      width: 2.0,
                      decoration: BoxDecoration(
                        color: c.ink.withValues(alpha: 0.72),
                        borderRadius: ObservatoryRadius.pill,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Orbital subject-color dot badge celebrating a course's curated `colorHex`.
class CourseOrbitalBadge extends StatelessWidget {
  const CourseOrbitalBadge({
    super.key,
    required this.color,
    this.size = 22,
  });

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final coreSize = size * 0.42;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.13),
          shape: BoxShape.circle,
          border: Border.all(
            color: color.withValues(alpha: 0.42),
            width: 1.4,
          ),
        ),
        alignment: Alignment.center,
        child: Container(
          width: coreSize,
          height: coreSize,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
          ),
        ),
      ),
    );
  }
}
