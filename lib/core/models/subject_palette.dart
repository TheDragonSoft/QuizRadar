import 'course.dart';

/// Canonical unknown/missing value marker per Honesty Doctrine (INV-01).
const String kUnknownDisplay = '—';

/// Curated WCAG-AA subject color swatch for Celestial Observatory themes.
class SubjectColorSwatch {
  const SubjectColorSwatch({
    required this.name,
    required this.accentHex,
    required this.lightInkHex,
    required this.darkInkHex,
  });

  final String name;

  /// Canonical stored value in `Course.colorHex` (v6-compatible).
  final String accentHex;

  /// Ink hex guaranteed >= 4.5:1 contrast on Solar Dawn (`#FFFFFF` / `#F8F6F0`).
  final String lightInkHex;

  /// Ink hex guaranteed >= 4.5:1 contrast on Obsidian Night (`#090C13`).
  final String darkInkHex;
}

/// 10 curated Celestial Observatory subject accents.
const List<SubjectColorSwatch> kSubjectColorSwatches = [
  SubjectColorSwatch(
    name: 'Sapphire',
    accentHex: '#2563EB',
    lightInkHex: '#1D4ED8',
    darkInkHex: '#93C5FD',
  ),
  SubjectColorSwatch(
    name: 'Violet',
    accentHex: '#7C3AED',
    lightInkHex: '#6D28D9',
    darkInkHex: '#C4B5FD',
  ),
  SubjectColorSwatch(
    name: 'Emerald',
    accentHex: '#059669',
    lightInkHex: '#047857',
    darkInkHex: '#6EE7B7',
  ),
  SubjectColorSwatch(
    name: 'Amber',
    accentHex: '#D97706',
    lightInkHex: '#92400E',
    darkInkHex: '#FCD34D',
  ),
  SubjectColorSwatch(
    name: 'Coral',
    accentHex: '#E11D48',
    lightInkHex: '#BE123C',
    darkInkHex: '#FDA4AF',
  ),
  SubjectColorSwatch(
    name: 'Cyan',
    accentHex: '#0891B2',
    lightInkHex: '#0E7490',
    darkInkHex: '#67E8F9',
  ),
  SubjectColorSwatch(
    name: 'Indigo',
    accentHex: '#4F46E5',
    lightInkHex: '#4338CA',
    darkInkHex: '#A5B4FC',
  ),
  SubjectColorSwatch(
    name: 'Ochre',
    accentHex: '#EA580C',
    lightInkHex: '#B45309',
    darkInkHex: '#FDBA74',
  ),
  SubjectColorSwatch(
    name: 'Teal',
    accentHex: '#0D9488',
    lightInkHex: '#0F766E',
    darkInkHex: '#5EEAD4',
  ),
  SubjectColorSwatch(
    name: 'Rose',
    accentHex: '#C026D3',
    lightInkHex: '#9D174D',
    darkInkHex: '#F9A8D4',
  ),
];

/// Flat accent hex list matching [kSubjectColorSwatches] order.
final List<String> kCourseColorPalette = List<String>.unmodifiable(
  kSubjectColorSwatches.map((s) => s.accentHex),
);

const String kDefaultCourseColorHex = '#2563EB';

final Map<String, SubjectColorSwatch> _swatchByHex = {
  for (final s in kSubjectColorSwatches) s.accentHex.toUpperCase(): s,
};

/// Finds the matching [SubjectColorSwatch] for [hex], or null if custom.
SubjectColorSwatch? swatchForHex(String hex) =>
    _swatchByHex[hex.trim().toUpperCase()];

/// Deterministically picks the next unused curated accent hex in a semester.
String pickNextUnusedColorHex(List<Course> existingCourses) {
  final used = {
    for (final c in existingCourses) c.colorHex.trim().toUpperCase(),
  };
  for (final hex in kCourseColorPalette) {
    if (!used.contains(hex.toUpperCase())) return hex;
  }
  return kCourseColorPalette[existingCourses.length % kCourseColorPalette.length];
}

/// Assigns distinct palette colors to courses whenever multiple courses share
/// the default `#2563EB` (e.g., after Moodle sync or OCR import) while
/// preserving any non-default custom color a user explicitly chose.
List<Course> assignDistinctCourseColors(List<Course> courses) {
  if (courses.length <= 1) return courses;

  final defaultCount = courses
      .where((c) => c.colorHex.trim().toUpperCase() == kDefaultCourseColorHex)
      .length;
  if (defaultCount <= 1) return courses;

  final used = <String>{
    for (final c in courses)
      if (c.colorHex.trim().toUpperCase() != kDefaultCourseColorHex)
        c.colorHex.trim().toUpperCase(),
  };

  final sortedIds = courses
      .where((c) => c.colorHex.trim().toUpperCase() == kDefaultCourseColorHex)
      .map((c) => c.id)
      .toList()
    ..sort();

  final assigned = <String, String>{};
  var paletteIdx = 0;
  for (final id in sortedIds) {
    String? pick;
    for (var tries = 0; tries < kCourseColorPalette.length; tries++) {
      final candidate =
          kCourseColorPalette[(paletteIdx + tries) % kCourseColorPalette.length];
      if (!used.contains(candidate.toUpperCase())) {
        pick = candidate;
        paletteIdx = (paletteIdx + tries + 1) % kCourseColorPalette.length;
        break;
      }
    }
    pick ??= kCourseColorPalette[paletteIdx++ % kCourseColorPalette.length];
    used.add(pick.toUpperCase());
    assigned[id] = pick;
  }

  return [
    for (final c in courses)
      if (assigned.containsKey(c.id))
        c.copyWith(colorHex: assigned[c.id])
      else
        c,
  ];
}
