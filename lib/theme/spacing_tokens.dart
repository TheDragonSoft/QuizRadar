import 'package:flutter/material.dart';

/// Spatial scale (`4 / 8 / 12 / 16 / 24 / 32`) & standardized radii (`8 / 12 / 16`).
class ObservatorySpace {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
}

class ObservatoryRadius {
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;

  static const BorderRadius chip = BorderRadius.all(Radius.circular(sm));
  static const BorderRadius card = BorderRadius.all(Radius.circular(md));
  static const BorderRadius sheet = BorderRadius.all(Radius.circular(lg));
  static const BorderRadius pill = BorderRadius.all(Radius.circular(999));
}

/// Touch and pointer hit-target minimums for mobile and desktop surfaces.
class ObservatoryTouch {
  static const double mobileMin = 48.0;
  static const double desktopMin = 36.0;
  static const double gap = 8.0;
}
