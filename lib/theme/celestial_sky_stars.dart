/// Deterministic star catalogs for QuizRadar v7.1 Celestial Observatory skies.
///
/// Keeps the left ~48% of the hero sky calm (`alpha <= 0.35`, zero bright
/// constellations behind white text) while anchoring constellations and warm
/// Solar Gold (`#FEF08A`) blooms cleanly in the upper-right sky.
class SkyStar {
  const SkyStar(
    this.x,
    this.y,
    this.radius,
    this.baseAlpha,
    this.layerB, {
    this.sparkle = false,
    this.warmGold = false,
  });

  final double x;
  final double y;
  final double radius;
  final double baseAlpha;
  final bool layerB;
  final bool sparkle;
  final bool warmGold;
}

/// 44 night hero stars: 8 plotted constellation landmarks (indices 0..7) +
/// 36 field stars including ~20% warm Solar Gold stars.
const List<SkyStar> kNightHeroStars = [
  // Plotted upper-right constellation landmarks (0..7)
  SkyStar(0.51, 0.24, 1.50, 0.94, false, sparkle: true),
  SkyStar(0.57, 0.38, 1.25, 0.86, true),
  SkyStar(0.64, 0.19, 1.70, 0.98, false, sparkle: true, warmGold: true),
  SkyStar(0.71, 0.34, 1.30, 0.88, true),
  SkyStar(0.78, 0.21, 1.55, 0.94, false, sparkle: true),
  SkyStar(0.86, 0.15, 1.75, 0.98, false, sparkle: true, warmGold: true),
  SkyStar(0.92, 0.31, 1.30, 0.86, true),
  SkyStar(0.87, 0.56, 1.40, 0.90, false, sparkle: true),

  // Upper-right & right-side rich field stars (8..29)
  SkyStar(0.49, 0.11, 1.15, 0.78, true),
  SkyStar(0.53, 0.55, 1.10, 0.72, false),
  SkyStar(0.56, 0.76, 1.25, 0.78, true, warmGold: true),
  SkyStar(0.60, 0.62, 1.45, 0.88, true, sparkle: true),
  SkyStar(0.62, 0.08, 1.10, 0.76, false),
  SkyStar(0.66, 0.48, 1.20, 0.82, false),
  SkyStar(0.68, 0.74, 1.15, 0.74, true),
  SkyStar(0.72, 0.12, 1.30, 0.86, false, warmGold: true),
  SkyStar(0.74, 0.52, 1.45, 0.90, true, sparkle: true),
  SkyStar(0.76, 0.82, 1.20, 0.78, false),
  SkyStar(0.79, 0.40, 1.15, 0.82, true),
  SkyStar(0.81, 0.68, 1.35, 0.86, false, warmGold: true),
  SkyStar(0.83, 0.07, 1.20, 0.80, true),
  SkyStar(0.85, 0.42, 1.15, 0.78, false),
  SkyStar(0.88, 0.78, 1.30, 0.84, true),
  SkyStar(0.90, 0.10, 1.10, 0.78, false),
  SkyStar(0.93, 0.71, 1.40, 0.88, true, warmGold: true),
  SkyStar(0.95, 0.47, 1.50, 0.90, true, sparkle: true),
  SkyStar(0.96, 0.20, 1.25, 0.84, false),
  SkyStar(0.97, 0.86, 1.15, 0.76, true),
  SkyStar(0.59, 0.88, 1.05, 0.70, false),
  SkyStar(0.67, 0.90, 1.25, 0.76, true, warmGold: true),

  // Calm left-side text quiet-zone micro-stars (30..43, capped <= 0.35 in painter)
  SkyStar(0.04, 0.16, 1.10, 0.72, false),
  SkyStar(0.09, 0.64, 0.95, 0.64, true),
  SkyStar(0.13, 0.34, 1.05, 0.68, true),
  SkyStar(0.17, 0.82, 1.00, 0.62, false, warmGold: true),
  SkyStar(0.21, 0.12, 1.15, 0.72, false),
  SkyStar(0.25, 0.50, 0.95, 0.60, true),
  SkyStar(0.29, 0.24, 1.15, 0.74, false),
  SkyStar(0.32, 0.74, 1.00, 0.66, true),
  SkyStar(0.36, 0.10, 1.25, 0.78, true, warmGold: true),
  SkyStar(0.39, 0.44, 0.95, 0.62, false),
  SkyStar(0.42, 0.68, 1.10, 0.70, true),
  SkyStar(0.45, 0.18, 1.15, 0.74, false),
  SkyStar(0.46, 0.86, 1.00, 0.64, true),
  SkyStar(0.06, 0.88, 0.95, 0.60, false),
];

const List<(int, int)> kConstellationEdges = [
  (0, 1),
  (1, 2),
  (2, 3),
  (3, 4),
  (5, 6),
  (6, 7),
];

/// 18 crisp high-altitude Solar Dawn stars.
const List<SkyStar> kDayHeroStars = [
  SkyStar(0.06, 0.22, 0.95, 0.26, false),
  SkyStar(0.15, 0.42, 0.90, 0.22, true),
  SkyStar(0.24, 0.28, 1.00, 0.28, false),
  SkyStar(0.33, 0.15, 1.05, 0.30, true),
  SkyStar(0.41, 0.36, 0.95, 0.26, false),
  SkyStar(0.48, 0.18, 1.15, 0.36, false),
  SkyStar(0.53, 0.46, 1.00, 0.30, true),
  SkyStar(0.58, 0.24, 1.25, 0.42, false, warmGold: true),
  SkyStar(0.63, 0.60, 1.05, 0.32, true),
  SkyStar(0.67, 0.14, 1.20, 0.38, false),
  SkyStar(0.71, 0.38, 1.10, 0.34, true),
  SkyStar(0.75, 0.20, 1.30, 0.44, false, warmGold: true),
  SkyStar(0.78, 0.68, 1.05, 0.30, true),
  SkyStar(0.81, 0.48, 1.15, 0.36, false),
  SkyStar(0.84, 0.28, 1.25, 0.42, true),
  SkyStar(0.88, 0.62, 1.10, 0.34, false, warmGold: true),
  SkyStar(0.91, 0.44, 1.20, 0.38, true),
  SkyStar(0.95, 0.74, 1.05, 0.32, false),
];

/// 60 deterministic static micro-stars for `AmbientObservatoryBackdrop` behind
/// Obsidian Night pure-black shell (`05-DESIGN-AND-BRAND.md`).
final List<SkyStar> kAmbientStars = List<SkyStar>.unmodifiable(
  List<SkyStar>.generate(60, (i) {
    // 2D R2 plastic-constant low-discrepancy sequence (uniform organic scatter, zero diagonal banding)
    final x = ((0.5 + (i + 1) * 0.7548776662466927) % 1.0);
    final y = ((0.5 + (i + 1) * 0.5698402909980532) % 1.0);
    final radius = 0.75 + (i % 4) * 0.28;
    final alpha = 0.55 + (i % 5) * 0.10;
    return SkyStar(
      x,
      y,
      radius,
      alpha,
      i.isOdd,
      sparkle: i % 11 == 0,
      warmGold: i % 5 == 0,
    );
  }),
);
