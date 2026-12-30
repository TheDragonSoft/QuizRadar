import 'dart:async';

import 'package:flutter/material.dart';

import '../../theme/tokens.dart';

/// Reduced-motion-safe staggered entrance (`fade + subtle 10px slide`).
///
/// Caps stagger delay at [maxItems] (default `6`) and becomes a zero-cost
/// passthrough when [ObservatoryMotion.isReduced] is true.
class ObservatoryStaggeredReveal extends StatefulWidget {
  const ObservatoryStaggeredReveal({
    super.key,
    required this.index,
    required this.child,
    this.maxItems = 6,
    this.offsetY = 10.0,
    this.duration = ObservatoryMotion.standard,
  });

  final int index;
  final Widget child;
  final int maxItems;
  final double offsetY;
  final Duration duration;

  @override
  State<ObservatoryStaggeredReveal> createState() =>
      _ObservatoryStaggeredRevealState();
}

class _ObservatoryStaggeredRevealState extends State<ObservatoryStaggeredReveal>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  CurvedAnimation? _curved;
  Timer? _delayTimer;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (ObservatoryMotion.isReduced(context)) return;

    final controller = AnimationController(
      vsync: this,
      duration: widget.duration,
    );
    _controller = controller;
    _curved = CurvedAnimation(
      parent: controller,
      curve: ObservatoryMotion.springCurve,
    );

    final delay = ObservatoryMotion.staggerDelay(
      context,
      widget.index,
      maxItems: widget.maxItems,
    );
    if (delay == Duration.zero) {
      controller.forward();
    } else {
      _delayTimer = Timer(delay, () {
        if (mounted) controller.forward();
      });
    }
  }

  @override
  void dispose() {
    _delayTimer?.cancel();
    _curved?.dispose();
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final curved = _curved;
    if (ObservatoryMotion.isReduced(context) || curved == null) {
      return widget.child;
    }

    return AnimatedBuilder(
      animation: curved,
      builder: (_, child) {
        final t = curved.value;
        return Opacity(
          opacity: t.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, widget.offsetY * (1.0 - t)),
            child: child,
          ),
        );
      },
      child: widget.child,
    );
  }
}
