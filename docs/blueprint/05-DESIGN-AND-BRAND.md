# 05 — Design System, Icon Suite & Brand Identity (Celestial Observatory)

> **Lifecycle Phase:** Phase 2 — Elaboration
> **Goals Served:** `G1` (Daily Clarity), `G4` (Accessibility & Polish), `G5` (Cohesive Brand & Icons)
> **Owned Modules:** `lib/theme/`, `assets/brand/`, `assets/fonts/`, `windows/runner/resources/`, `android/app/src/main/res/`

---

## 1. Aesthetic Philosophy: The Calm Celestial Instrument

QuizRadar is designed like a **precision astronomical instrument**, not a noisy productivity SaaS dashboard:
- **Restraint over decoration:** Thin 1px hairlines, quiet tonal surfaces, subtle starfield/horizon atmosphere in headers (`celestial_sky.dart`), and crisp tabular numerals (`JetBrainsMono`).
- **Anti-Slop Rules (Hard Reject in Review):**
  - Zero filler SaaS KPI card grids ("42% Productivity Score!").
  - Zero ALL-CAPS micro-eyebrow spam.
  - Zero stacked modals on top of modals (use 2-pane inspector on desktop, single clean sheet/push on mobile).
  - Zero gradient-button clutter or unprompted glowing neon shadows.
- **Subject Names First (`INV-05`):** Every card, list row, calendar tile, and widget line leads with the full human subject name (`Software Engineering`), using a distinct accessible subject color bar/dot.

---

## 2. Color & Theme System (WCAG AA Compliant)

All colors live strictly in `lib/theme/color_tokens.dart` (`ObservatoryColors` `ThemeExtension`) — **zero hardcoded hex literals in UI widgets**.

| Token | Solar Dawn (Light) | Obsidian Night (Pure Black OLED) | Role |
|---|---|---|---|
| `canvas` | `#F8F6F0` | `#000000` | Primary window/page backdrop |
| `rail` | `#F2EFE7` | `#05070C` | Desktop navigation sidebar |
| `commandBar` | `#F2EFE7` | `#03050A` | Top command / app bar chrome |
| `dockSurface` | `#FFFFFF` | `#0D121D` | Floating dock & anchored control panels |
| `dockBorder` | `#DDD7C9` | `#202B40` | Crisp 1px perimeter border for docks |
| `surface` | `#FFFFFF` | `#090C13` | Cards, inspector, sheets |
| `surfaceElevated` | `#F6F3EB` | `#101623` | Active selection, nested strips |
| `hairline` | `#E4DFD2` | `#1A2233` | 1px structural dividers |
| `ink` | `#141923` | `#F8FAFC` | Primary text (≥ 12:1 contrast) |
| `inkSecondary` | `#334155` | `#CBD5E1` | Secondary body copy, dialog content |
| `inkMuted` | `#5A6475` | `#8898B3` | Secondary metadata (≥ 4.5:1 AA) |
| `accent` | `#1D4ED8` | `#60A5FA` | Primary interactive action |
| `solarGold` | `#B45309` | `#FBBF24` | Celestial highlight, pinned items, live/important accent |
| `critical` | `#B91C1C` | `#F87171` | ≤ 48h urgent / conflict / auth error |
| `badgeCritical` | `#DC2626` | `#DC2626` | Unread alert count & critical status pips |
| `calm` | `#047857` | `#34D399` | Submitted, corroborated, synced |
| `liveCoral` | `#E11D48` | `#FB7185` | Schedule live-time line & current-time pill |
| `eventAccent` | `#BE185D` | `#F472B6` | Personal / custom calendar events on Schedule |
| `shimmerBase` | `#ECE7DA` | `#0F141F` | Skeleton placeholder resting fill |
| `shimmerHighlight` | `#F6F3EB` | `#182030` | Skeleton placeholder sheen peak |

### Curated Subject Accent Palette (10 Distinct Course Colors)
Every course gets a deterministic or user-chosen color from a 10-color accessible set (Sapphire, Amber, Emerald, Coral, Violet, Teal, Ochre, Indigo, Rose, Cyan) with paired light-mode and dark-mode surface tint tokens so text on schedule tiles always passes **WCAG AA ≥ 4.5:1**.

---

## 3. Typography & Spatial Scale

All fonts are bundled offline in `assets/fonts/` (zero runtime CDN font fetches):
- **Display & UI Sans:** `PlusJakartaSans` (`Variable.ttf`)
  - Screen Title: `24px / w700 / -0.45 tracking`
  - Section Title: `16px / w600 / -0.2 tracking`
  - Primary Row / Subject Name: `14.5px / w600`
  - Body / Notes: `13.5px / w400 / 1.45 line-height`
  - Secondary Caption: `12px / w500`
- **Data & Time Monospace:** `JetBrainsMono` (`Variable.ttf`, `FontFeature.tabularFigures()`)
  - Strictly for dates, countdowns (`2d`, `14:00–15:30`), room codes, course codes, scores (`18 / 20`), percentages (`86.5%`), and keyboard shortcuts (`Ctrl+K`).
- **Spacing Scale (`spacing_tokens.dart`):** `4 / 8 / 12 / 16 / 24 / 32` px.
- **Border Radii:** `8px` (chips/inputs), `12px` (cards/tiles), `16px` (sheets/dialogs), `999px` (pills).
- **Touch & Pointer Ergonomics (`ObservatoryTouch`):** `48dp` minimum hit targets on mobile, `36px` minimum on desktop, `8px` minimum gap between interactive targets, crisp hover/focus rings (`2px accent`), and full Tab/Arrow/Shortcut support on desktop.

---

## 4. Adaptive Breakpoints & Layout Grammar

| Breakpoint | Width | Shell Pattern | Radar Pattern | Schedule Pattern |
|---|---|---|---|---|
| **Mobile** | `< 600px` | Bottom Navigation Bar (4 tabs: Radar, Schedule, Courses, Settings) | Single-column + push Detail | 3-Day / Day default + `DayEventsSheet` |
| **Tablet** | `600–959px` | Compact Navigation Rail | Single-column (`< 820px`) or docked inspector (`>= 820px`) | Week view |
| **Desktop** | `>= 960px` | Collapsible Sidebar (`228px`) with Sync status + Semester pill + `Ctrl+K` trigger | **2-Pane Master-Detail** (List + live docked inspector `>= 820px`) | Full 7-Day / 5-Day Week Grid + right inspector |

---

## 4b. Unified Overlay & Submenu Grammar

All transient surfaces inherit cohesive Material 3 component themes from `lib/theme/theme_component_themes.dart` (`Solar Dawn` & `Obsidian Night`):
- **Command / App Bars (`appBarTheme`):** `c.commandBar` surface, zero elevation/surface tint, `1px` `c.hairline` bottom rule, `18px w700` display title.
- **Popovers & Menus (`popupMenuTheme`, `menuTheme`, `dropdownMenuTheme`):** `c.surface` fill, `c.hairlineStrong` `1px` border, `12px` radius, `elevation: 6` with subtle theme-tuned drop shadow, `6px` vertical inner padding.
- **Modal Sheets & Dialogs (`bottomSheetTheme`, `dialogTheme`):** `c.surface` fill, `16px` radius, `c.hairline` / `c.hairlineStrong` border, dark scrim (`0.62` dark / `0.36–0.38` light), `c.inkSecondary` body copy.
- **Toasts & Tooltips (`snackBarTheme`, `tooltipTheme`):** Floating `c.surfaceElevated` (dark) or `c.ink` (light) containers with high-contrast text, crisp borders in dark mode, `450ms` tooltip wait.
- **Controls (`filledButton`, `outlinedButton`, `textButton`, `iconButton`, `switch`, `checkbox`, `tabBar`, `listTile`):** Consistent `c.surfaceHover` hover/focus overlays, `c.accentSoft` press state, `c.accent` selected indicator, `c.hairlineStrong` resting borders.

---

## 5. Complete Brand & Icon Asset Kit (`assets/brand/`)

QuizRadar v7.1 restores and unifies the iconic **Calendar-Radar Squircle** brand mark across every native platform, in-app canvas (`lib/theme/radar_emblem_painter.dart`), and static website:
- **Master Mark (`mark_master.svg`):** Royal Cobalt diagonal gradient squircle (`#1E3A8A → #1D4ED8 → #2563EB`) framed by a subtle `#FFFFFF @ 18%` specular border, two white top calendar binder tabs, 3 concentric radar rings (dashed middle ring), luminous cyan sweep cone, `#FACC15` Solar Gold sweep needle, white/cobalt hub, and gold/emerald/coral exam blips.
- **Small-Size Optical Tuning (`<= 24px` & Win32 Tray):** Simplifies fine dashes and tiny secondary blips at 16–24px so Windows light/dark taskbar states (`tray_idle`, `tray_syncing` with emerald dual-arc sweep, `tray_attention` with coral corner badge) stay unmistakable.
- **Android Adaptive & Monochrome:** Foreground & monochrome geometry sits strictly inside Android's 66dp safe circle (`r <= 31dp` in 108dp viewport); `ic_stat_quizradar.xml` is a pure white `#FFFFFFFF` 24dp vector.

### Celestial Atmosphere & Tactile Depth (v7.1 Revival & v8.1 Mobile Sunlit Dawn)
- **Hero Sky (`CelestialSkyPainter`):** 44 night stars (including ~20% warm Solar Gold `#FEF08A` stars with soft radial-gradient blooms, plotted constellations anchored upper-right, calm left ~48% text quiet zone `alpha <= 0.35`, dual-frequency twinkle, subtle concentric radar arcs, whisper-subtle diagonal sheen `<= 5%`), 18 day stars, and a 3-layer incandescent white-gold Sun in Solar Dawn.
- **Mobile Sky & Chrome (`MobileConstellationSkyPainter`, `MobileStarryTopBar`, `MobileCelestialSliverHeader` — see `10-MOBILE-UX-OVERHAUL.md`):**
  - **Solar Dawn mobile sky:** Warm sunlit horizon (`#DCE8F8 → #FBF2DA → #F8F6F0` via `ObservatorySkyTokens`) with an open-sky incandescent 3-layer white-gold Sun (`x ~ 0.58, y ~ 0.24`) and delicate orbital hairline rings; top chrome renders dark `c.ink` text/icons on light frosted pills with `c.hairlineStrong` borders.
  - **Obsidian Night mobile sky:** Pure-OLED `#000000 → #070C1A → #000000` with upper-right plotted constellations (`x >= 0.56`), radial-bloom Solar Gold stars, subtle radar arcs, and a strict left 50% text quiet zone (`alpha <= 0.25`).
  - **Mobile Chrome Ergonomics:** All top-bar interactive controls enforce `>= 48×48dp` hit targets with `Semantics(button: true)`, interactive semester switcher pill, bottom fade scrim beneath `MobileFloatingDock`, and context-aware FAB visibility (hidden on Settings / archived read-only semesters).
- **Full-Viewport Static Ambient Starfield (`AmbientObservatoryBackdrop`):** 100% static `RepaintBoundary`-isolated 60-star backdrop behind `AppShell` in pure-black Obsidian Night (`alpha 0.08–0.20`), omitted in Solar Dawn, with opaque `c.surface` / `c.rail` cards above for strict WCAG AA contrast.
- **Actionable Next-Up Hero & Optical Depth:** Hero spotlights the next upcoming assessment with a filled `#FACC15`/`#FBBF24` countdown pill using dark `#141923` ink (`>11:1` contrast) and dark-glass hero action buttons. Urgent `<48h` / conflicted cards get a restrained 1px tinted border + tight glow (`blur 10–12`, `alpha 0.10–0.14`); timed assessments render directly on the hourly Schedule grid (lane-split alongside classes, displaying only `startTime` when `endTime == null`).

```text
assets/brand/
├── mark_master.svg              # Master 1024x1024 Calendar-Radar vector source
├── mark_monochrome.svg          # Single-color vector for Android monochrome/notification
├── mark_wordmark_dark.svg       # Horizontal logo for dark surfaces & website
├── mark_wordmark_light.svg      # Horizontal logo for light surfaces & website
├── tray/
│   ├── tray_idle.ico            # Crisp 16/24/32/48px Windows tray icon (cobalt Calendar-Radar)
│   ├── tray_syncing.ico         # Emerald dual-arc active sync state
│   └── tray_attention.ico       # Coral notification pip for unseen urgent update or conflict
└── generated/                   # Built deterministically by `tool/build_icons.py`
    ├── windows/app_icon.ico     # 16, 24, 32, 48, 64, 128, 256px multi-res ICO
    ├── android/                 # mipmap-mdpi..xxxhdpi + adaptive foreground/background/monochrome + ic_stat_quizradar
    ├── linux/quizradar.png      # 512px PNG
    └── web/                     # favicon.svg, favicon.ico, apple-touch-icon.png, og-card.png (1200x630)
```

- **Build Pipeline:** Deterministic zero-dependency Python generator (`tool/build_icons.py` + `tool/icon_rasterizer.py`, verified via `--check`) renders all platform sizes so Windows, Android, Linux, and `site/` stay 100% synchronized.

---

## 6. Motion & Microcopy Voice

### Motion Rules (`ObservatoryMotion`)
All durations, curves, and reduced-motion guards live in `lib/theme/motion_tokens.dart`:
- **Scale:** `micro` `110ms` (press/toggle), `fast` `160ms` (hover/filter/chip), `standard` `220ms` (panel/tab/route), `sheetEnter` `260ms`, `sheetExit` `180ms`, `shimmer` `1450ms`.
- **Curves & Press:** `enterCurve` (`Curves.easeOutCubic`), `exitCurve` (`Curves.easeInCubic`), `morphCurve` (`Curves.easeInOutCubicEmphasized`), `pressScale` (`0.985`).
- **Stagger & Route Transitions:** `ObservatoryMotion.staggerDelay(context, index)` caps at 6 items (`32ms` step); `ObservatoryPageTransitionsBuilder` performs a subtle directional horizontal slide (`0.06` -> `0`) + fade.
- **Respect OS Reduced Motion:** `ObservatoryMotion.isReduced(context)` collapses durations to `Duration.zero`, disables sky parallax/twinkle, and returns route children immediately without motion.

### Skeleton Restraint Rules
- Use `c.shimmerBase` → `c.shimmerHighlight` (`1450ms` cycle) strictly for initial cold loads when no cached local SQLite rows exist — never flash skeletons on warm local reads or background refreshes.
- Match final row/card geometry within `1:1` height so layout never jumps when data lands, and freeze shimmer to static `c.shimmerBase` under reduced motion.

### Plain, Honest Microcopy Voice
- Write like a calm, reliable assistant — **never** cute, corporate, or robotic:
  - Good: `"Moodle session expired — reconnect to resume syncing."`
  - Bad: `"Oops! Something went wrong with your academic journey!"`
  - Good: `"Clear sky — no quizzes or deadlines in the next 48 hours."`
  - Good: `"Date resolved from 'next Tuesday lab' using your Software Engineering Lab slot."`
  - Unknown field: always `—` (never `"N/A"`, `"TBD"`, `"Unknown"`, or `"00:00"`).

---

## 7. Golden Visual Verification Matrix (Required for Every UI Slice)

Every UI milestone must render real-font PNG screenshots (`PlusJakartaSans` + `JetBrainsMono` + `MaterialIcons`) via a deterministic golden test harness and pass the **Fresh 3-Specialist Review**:

| Surface | Viewports | Themes |
|---|---|---|
| Onboarding & Empty Radar | Desktop `1366×840`, Mobile `390×844` | `Solar Dawn`, `Obsidian Night` |
| Radar (Populated + Conflict Banner + Changes Strip) | Desktop `1366×840`, Mobile `390×844` | `Solar Dawn`, `Obsidian Night` |
| Schedule (Week + Live Now Pill + Exception + Overlay) | Desktop `1366×840`, Mobile `390×844` | `Solar Dawn`, `Obsidian Night` |
| Courses & Course Detail (Grades + What-If) | Desktop `1366×840`, Mobile `390×844` | `Solar Dawn`, `Obsidian Night` |
| Timetable Import Preview (Confidence Flags) | Desktop `1280×800`, Mobile `390×844` | `Obsidian Night` |
| Settings & Sync Diagnostics | Desktop `1366×840`, Mobile `390×844` | `Solar Dawn`, `Obsidian Night` |
