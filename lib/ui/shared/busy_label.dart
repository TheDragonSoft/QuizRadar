import 'package:flutter/material.dart';

import '../../theme/tokens.dart';

/// Compact Celestial Observatory spinner that respects reduced-motion
/// preferences (`MediaQuery.disableAnimations`) so `pumpAndSettle` tests and
/// OS reduced-motion users never hit infinite animation loops.
class ObservatorySpinner extends StatelessWidget {
  const ObservatorySpinner({
    super.key,
    this.size = 14,
    this.strokeWidth = 2,
    this.color,
  });

  final double size;
  final double strokeWidth;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final disableAnim = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final fg = color ??
        IconTheme.of(context).color ??
        DefaultTextStyle.of(context).style.color ??
        context.obs.accent;
    return SizedBox(
      width: size,
      height: size,
      child: CircularProgressIndicator(
        strokeWidth: strokeWidth,
        value: disableAnim ? 0.72 : null,
        valueColor: AlwaysStoppedAnimation<Color>(fg),
      ),
    );
  }
}

/// Consistent inline busy button content (`14px` spinner + `8px` gap +
/// single-line ellipsized present-participle label) inheriting button contrast.
class BusyLabel extends StatelessWidget {
  const BusyLabel(
    this.label, {
    super.key,
    this.spinnerSize = 14,
    this.color,
    this.style,
  });

  final String label;
  final double spinnerSize;
  final Color? color;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        ObservatorySpinner(size: spinnerSize, color: color),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style,
          ),
        ),
      ],
    );
  }
}

/// Subtle `2px` Observatory top-edge hairline indicator for non-blocking
/// background syncs (zero layout shift, reduced-motion safe).
class ObservatorySyncHairline extends StatelessWidget {
  const ObservatorySyncHairline({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final disableAnim = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return ExcludeSemantics(
      child: LinearProgressIndicator(
        minHeight: 2,
        value: disableAnim ? 0.35 : null,
        color: c.accent,
        backgroundColor: Colors.transparent,
      ),
    );
  }
}
