# 10 — Mobile/Android UI & UX Overhaul (v8.1 Celestial Foundation)

> **Lifecycle Phase:** Phase 3 — Construction (`v8.1`)
> **Goals Served:** `G1` (Daily Clarity), `G4` (Accessibility & Polish), `G5` (Cohesive Brand & Icons)
> **Scope:** Mobile (`< 600px`) & Android native ergonomics while preserving 100% Desktop (`>= 960px`) and Tablet (`600–959px`) parity.

---

## 1. Design Vision: Sunlit Dawn & Pure-OLED Night

QuizRadar v8.1 elevates the mobile experience (`< 600px`) into a true native Android Celestial Observatory instrument:
- **Solar Dawn (Light):** Replaces heavy dark-blue top canopies with a calm sunlit atmospheric horizon (`#DCE8F8` zenith → `#FBF2DA` warm golden horizon → seamless fade to `#F8F6F0` `canvas`) and a 3-layer incandescent white-gold Sun (`#FFFFFF` core, `#FEF9C3` inner, `#FACC15` glow, `#F59E0B` corona) with delicate orbital hairline rings anchored in open sky (`x ≈ 0.58, y ≈ 0.24`). All top-bar text, icons, and pills render in crisp `c.ink` (`#141923`, `>= 12:1` contrast) on light frosted pills with `c.hairlineStrong` borders.
- **Obsidian Night (Pure OLED):** True `#000000` zenith → `#070C1A` deep cosmos → `#000000` fade, with upper-right plotted constellations (`x >= 0.56`), Solar Gold and cool-white stars with soft radial blooms, concentric radar azimuth arcs, and a strict **left 50% text quiet zone** (`alpha <= 0.25`, zero constellation lines crossing controls or titles).
- **Reduced-Motion & Repaint Safety:** Optional gentle twinkle (`phase`) freezes statically when `ObservatoryMotion.isReduced(context)` is true; sky painters are always isolated inside `RepaintBoundary`.

---

## 2. Mobile Sky & Chrome Tokens (`lib/theme/color_tokens.dart`)

All mobile sky colors live in `ObservatorySkyTokens` (zero hardcoded hex literals in painters or chrome):

| Token | Value | Role |
|---|---|---|
| `dawnZenith` | `#DCE8F8` | Solar Dawn upper sky zenith |
| `dawnHorizon` | `#FBF2DA` | Solar Dawn warm golden mid-horizon |
| `dawnCanvasFade` | `#00F8F6F0` | Transparent blend into Solar Dawn `canvas` |
| `dawnSunCore` | `#FFFFFF` | Sun incandescent core |
| `dawnSunInner` | `#FEF9C3` | Sun inner halo |
| `dawnSunGlow` | `#FACC15` | Sun outer glow |
| `dawnSunCorona` | `#F59E0B` | Sun subtle orbital ring & corona accent |
| `dawnPillFill` | `#CCFFFFFF` | Light frosted pill surface on Solar Dawn sky |
| `dawnPillBorder` | `#FFCEC7B6` | Crisp hairline pill border on Solar Dawn sky |
| `nightZenith` | `#000000` | Obsidian Night pure-OLED zenith |
| `nightCosmos` | `#070C1A` | Obsidian Night deep cosmos mid-band |
| `nightCanvasFade` | `#00000000` | Transparent blend into Obsidian Night `canvas` |
| `nightConstellationLine` | `#FFC7D2FE` | Plotted constellation connector stroke |
| `nightRadarArc` | `#FF93C5FD` | Subtle azimuth radar arc stroke |
| `nightGoldStar` | `#FFFEF08A` | Warm Solar Gold star & bloom |

---

## 3. Android Native Edge-to-Edge & Predictive Back

- **`AndroidManifest.xml`:** Enables `android:enableOnBackInvokedCallback="true"` on `<application>` without altering `launchMode="singleTask"`, OAuth/Share `<intent-filter>` blocks, or `MainActivity.kt`.
- **Edge-to-Edge (`lib/main.dart`):** Calls `SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge)` guarded by `!kIsWeb && Platform.isAndroid` immediately after `WidgetsFlutterBinding.ensureInitialized()`.
- **System Bar Overlay Sync (`lib/app.dart`):** Wraps the app shell with `AnnotatedRegion<SystemUiOverlayStyle>` synced to `AppThemeMode` (`statusBarColor: Colors.transparent`, `systemNavigationBarColor: Colors.transparent`, `systemNavigationBarContrastEnforced: false`; dark icons on Solar Dawn, light icons on Obsidian Night).
- **Predictive Back Transitions (`lib/theme/theme_builder.dart`):** Uses `PredictiveBackPageTransitionsBuilder()` on `TargetPlatform.android` while preserving `ObservatoryPageTransitionsBuilder()` on desktop (`windows`, `linux`, `macOS`) and `iOS`.

---

## 4. State-Preserving Shell, Collapsing Sky Header & Floating Dock

- **`ShellTabHost` (`lib/ui/shell/shell_tab_host.dart`):** Replaces destructive `AnimatedSwitcher` tab swapping with `IndexedStack` where every tab is wrapped in `TickerMode(enabled: activeTab == tab)` so offscreen tabs preserve scroll/filter state and never tick animations or hang `pumpAndSettle()`.
- **Android Back-to-Radar (`PopScope`):** In `AppShell`, `PopScope(canPop: _tab == AppTab.radar)` routes Back from Schedule, Courses, or Settings cleanly to Radar, and yields to Android predictive back on Radar.
- **Active-Tab Scroll-to-Top Contract:** `RadarScreen`, `ScheduleScreen`, `CoursesScreen`, and `SettingsScreen` expose an optional `final int scrollToTopNonce = 0` parameter incremented when the user re-taps the already-active tab in `MobileFloatingDock`.
- **`MobileStarryTopBar` & `MobileCelestialSliverHeader` (`lib/ui/shell/mobile_chrome.dart`):**
  - Every top-bar circular icon control uses a `>= 48×48dp` interactive hit target (`38–40dp` visual circle centered inside `48×48dp`) with explicit `Semantics(button: true, label: tooltip)`.
  - Semester pill (`Spring 2027`) supports `VoidCallback? onTapSemester` with a subtle chevron-down cue, `>= 48dp` touch height, and a clean semester quick-switcher sheet.
  - `MobileCelestialSliverHeader` provides a reusable `SliverPersistentHeader` collapsing parallax sky header for Wave-2 `CustomScrollView` adoption.
- **`MobileFloatingDock` (`lib/ui/shell/mobile_floating_dock.dart`):**
  - Wrapped in an `IgnorePointer` bottom gradient scrim (`c.canvas` alpha `0.0 → 0.92 → 1.0`) so scrolled cards melt smoothly beneath the dock.
  - Clamped to `MediaQuery.withClampedTextScaling(maxScaleFactor: 1.3)` with `ConstrainedBox(minHeight: 56)` and `FittedBox(fit: BoxFit.scaleDown)` labels so `360dp` + `1.3x` text scaling never overflows.
  - Unread badge anchors cleanly beside/top-right of the icon box with full `Semantics(selected, button, label)` announcements.
  - Context-aware `+` FAB collapses smoothly (`AnimatedScale` + `AnimatedOpacity` + `IgnorePointer`) on `AppTab.settings` or read-only archived semesters, with tab-specific tooltips (`"Add assessment"`, `"Add event"`, `"Add course"`).

---

## 5. Semantic Haptics, Motion, Adaptive Skeletons & Celestial Empty States

- **Spring Motion (`lib/theme/motion_tokens.dart`):** Adds `springCurve` and `springFast` alongside existing motion tokens, strictly honoring `ObservatoryMotion.isReduced(context)`.
- **Semantic Haptics (`lib/ui/shared/observatory_haptics.dart`):** Provides `ObservatoryHaptics` (`selection`, `confirm`, `success`, `warning`, `destructive`, `detent`) guarded to touch platforms (`android` / `iOS`), keeping `observatoryHaptic(...)` backward-compatible.
- **Staggered Reveal (`lib/ui/shared/observatory_staggered_reveal.dart`):** `ObservatoryStaggeredReveal` caps stagger at 6 items (`fade + 10px slide`) and becomes a zero-cost passthrough under reduced motion.
- **Geometry-Matched Mobile Skeletons (`observatory_skeleton.dart`, `observatory_boot_skeleton.dart`):** Adaptive `< 600px` mobile geometry for `RadarListSkeleton`, `ScheduleTimelineSkeleton`, `CoursesListSkeleton`, plus `MobileNextUpHeroSkeleton`, `MobileScheduleStripSkeleton`, and updated `_MobileBootLayout` mirroring the sunlit/starry sky header, hero card, list cards, and floating dock.
- **Astronomical Empty States (`lib/ui/shared/observatory_empty_state.dart`):** Four bespoke hairline `CustomPainter` emblems (`radarClearSky`, `scheduleClearDay`, `coursesUncharted`, `syncSignal`, `~76px`, `1.25px` stroke) wrapped in `RepaintBoundary` + `ExcludeSemantics`, presented via `ObservatoryEmptyState`.

---

## 6. 5-PR Wave Ownership Contract

| PR | Branch | Scope & Owned Files |
|---|---|---|
| **PR 1 (Foundation — Frozen Contract)** | `feat/mobile-ux-foundation` | `docs/blueprint/`, `AndroidManifest.xml`, `lib/main.dart`, `lib/app.dart`, `lib/theme/*`, `lib/ui/shared/*`, `lib/ui/shell/*` (excl. `shell_inspector_sheets.dart`), `scrollToTopNonce` param on 4 top-level screens, `test/suites/ui/mobile_foundation_ux_suite.dart` |
| **PR 2 (Wave 2 — Radar)** | `feat/mobile-ux-radar` | `lib/ui/radar/*`, `lib/ui/shell/shell_inspector_sheets.dart` |
| **PR 3 (Wave 2 — Schedule)** | `feat/mobile-ux-schedule` | `lib/ui/schedule/*` |
| **PR 4 (Wave 2 — Courses)** | `feat/mobile-ux-courses` | `lib/ui/courses/*` |
| **PR 5 (Wave 2 — Onboarding, Settings & Import)** | `feat/mobile-ux-onboarding-settings` | `lib/ui/onboarding/*`, `lib/ui/settings/*`, `lib/ui/import/*` |
