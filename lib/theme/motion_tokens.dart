import 'package:flutter/material.dart';

/// Shared timing, easing, and reduced-motion helpers for Celestial Observatory.
class ObservatoryMotion {
  const ObservatoryMotion._();

  static const Duration micro = Duration(milliseconds: 110);
  static const Duration fast = Duration(milliseconds: 160);
  static const Duration standard = Duration(milliseconds: 220);
  static const Duration sheetEnter = Duration(milliseconds: 260);
  static const Duration sheetExit = Duration(milliseconds: 180);
  static const Duration shimmer = Duration(milliseconds: 1450);

  static const Curve enterCurve = Curves.easeOutCubic;
  static const Curve exitCurve = Curves.easeInCubic;
  static const Curve morphCurve = Curves.easeInOutCubicEmphasized;
  static const Curve springCurve = Cubic(0.22, 1.0, 0.36, 1.0);
  static const Curve springFast = Cubic(0.20, 0.90, 0.25, 1.0);

  static const double pressScale = 0.985;

  static bool isReduced(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  static Duration resolve(BuildContext context, Duration base) =>
      isReduced(context) ? Duration.zero : base;

  static Curve resolveCurve(BuildContext context, Curve curve) =>
      isReduced(context) ? Curves.linear : curve;

  static Duration staggerDelay(
    BuildContext context,
    int index, {
    int maxItems = 6,
  }) => isReduced(context)
      ? Duration.zero
      : Duration(milliseconds: index.clamp(0, maxItems) * 32);
}

/// Subtle directional horizontal slide + fade route transition.
///
/// Immediately returns [child] when the platform requests reduced motion.
class ObservatoryPageTransitionsBuilder extends PageTransitionsBuilder {
  const ObservatoryPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (ObservatoryMotion.isReduced(context)) return child;

    final curved = CurvedAnimation(
      parent: animation,
      curve: ObservatoryMotion.enterCurve,
      reverseCurve: ObservatoryMotion.exitCurve,
    );
    final slide = Tween<Offset>(
      begin: const Offset(0.06, 0),
      end: Offset.zero,
    ).animate(curved);

    return FadeTransition(
      opacity: curved,
      child: SlideTransition(position: slide, child: child),
    );
  }
}
