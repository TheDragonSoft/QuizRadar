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

| Token | Solar Dawn (Light) | Obsidian Night (Dark) | Pitch Black (OLED) | Role |
|---|---|---|---|---|
| `canvas` | `#F8F6F0` | `#060A13` | `#000000` | Primary window/page backdrop |
| `rail` | `#F2EFE7` | `#0A101E` | `#05070C` | Desktop navigation sidebar |
| `surface` | `#FFFFFF` | `#0D1424` | `#090C13` | Cards, inspector, sheets |
| `surfaceElevated` | `#F6F3EB` | `#131D33` | `#101623` | Active selection, nested strips |
| `hairline` | `#E4DFD2` | `#1C2942` | `#1A2233` | 1px structural dividers |
| `ink` | `#141923` | `#F1F5FB` | `#F8FAFC` | Primary text (≥ 12:1 contrast) |
| `inkMuted` | `#5A6475` | `#8A9CB8` | `#8898B3` | Secondary metadata (≥ 4.5:1 AA) |
| `accent` | `#1D4ED8` | `#60A5FA` | `#60A5FA` | Primary interactive action |
| `solarGold` | `#B45309` | `#FBBF24` | `#FBBF24` | Celestial highlight, pinned items, live/important accent |
| `critical` | `#B91C1C` | `#F87171` | `#F87171` | ≤ 48h urgent / conflict / auth error |
| `calm` | `#047857` | `#34D399` | `#34D399` | Submitted, corroborated, synced |
| `liveCoral` | `#E11D48` | `#FB7185` | `#FB7185` | Schedule live-time line & current-time pill |
| `eventAccent` | `#BE185D` | `#F472B6` | `#F472B6` | Personal / custom calendar events on Schedule |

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
- **Border Radii:** `8px` (chips/inputs), `12px` (cards/tiles), `16px` (sheets/dialogs).
- **Touch & Pointer Ergonomics:** Minimum `48×48dp` hit targets on mobile; crisp hover/focus rings (`2px accent`) and full Tab/Arrow/Shortcut support on desktop.

---

## 4. Adaptive Breakpoints & Layout Grammar

| Breakpoint | Width | Shell Pattern | Radar Pattern | Schedule Pattern |
|---|---|---|---|---|
| **Mobile** | `< 600px` | Bottom Navigation Bar (4 tabs: Radar, Schedule, Courses, Settings) | Single-column + push Detail | 3-Day / Day default + `DayEventsSheet` |
| **Tablet** | `600–1024px` | Compact Navigation Rail | Single-column or split inspector | Week view |
| **Desktop** | `> 1024px` | Collapsible Sidebar (`228px`) with Sync status + Semester pill + `Ctrl+K` trigger | **2-Pane Master-Detail** (List + live Detail Inspector) | Full 7-Day / 5-Day Week Grid + right inspector |

---

## 5. Complete Brand & Icon Asset Kit (`assets/brand/`)

QuizRadar v7.1 restores and unifies the iconic **Calendar-Radar Squircle** brand mark across every native platform, in-app canvas (`lib/theme/radar_emblem_painter.dart`), and static website:
- **Master Mark (`mark_master.svg`):** Royal Cobalt diagonal gradient squircle (`#1E3A8A → #1D4ED8 → #2563EB`) framed by a subtle `#FFFFFF @ 18%` specular border, two white top calendar binder tabs, 3 concentric radar rings (dashed middle ring), luminous cyan sweep cone, `#FACC15` Solar Gold sweep needle, white/cobalt hub, and gold/emerald/coral exam blips.
- **Small-Size Optical Tuning (`<= 24px` & Win32 Tray):** Simplifies fine dashes and tiny secondary blips at 16–24px so Windows light/dark taskbar states (`tray_idle`, `tray_syncing` with emerald dual-arc sweep, `tray_attention` with coral corner badge) stay unmistakable.
- **Android Adaptive & Monochrome:** Foreground & monochrome geometry sits strictly inside Android's 66dp safe circle (`r <= 31dp` in 108dp viewport); `ic_stat_quizradar.xml` is a pure white `#FFFFFFFF` 24dp vector.

### Celestial Atmosphere & Tactile Depth (v7.1 Revival)
- **Hero Sky (`CelestialSkyPainter`):** 44 night stars (including ~20% warm Solar Gold `#FEF08A` stars with soft radial-gradient blooms, plotted constellations anchored upper-right, calm left ~48% text quiet zone `alpha <= 0.35`, dual-frequency twinkle, subtle concentric radar arcs, whisper-subtle diagonal sheen `<= 5%`), 18 day stars, and a 3-layer incandescent white-gold Sun in Solar Dawn.
- **Full-Viewport Static Ambient Starfield (`AmbientObservatoryBackdrop`):** 100% static `RepaintBoundary`-isolated 60-star backdrop behind `AppShell` in Pitch Black (`alpha 0.08–0.20`) and ultra-subtle in Obsidian Night (`alpha 0.05–0.12`), omitted in Solar Dawn, with opaque `c.surface` / `c.rail` cards above for strict WCAG AA contrast.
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

### Motion Rules
- **Fast, purposeful transitions:** `160–220ms` `Curves.easeOutCubic` for panel/tab switches; `120ms` for hover/press states.
- **Respect OS Reduced Motion:** When `MediaQuery.disableAnimations` is true, disable sky parallax/twinkle and cross-fade transitions cleanly.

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
