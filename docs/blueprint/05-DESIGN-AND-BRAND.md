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
| `hairline` | `#E4DFD2` | `#1C2942` | `#182030` | 1px structural dividers |
| `ink` | `#141923` | `#F1F5FB` | `#F4F7FC` | Primary text (≥ 12:1 contrast) |
| `inkMuted` | `#5A6475` | `#8A9CB8` | `#8E9BB0` | Secondary metadata (≥ 4.5:1 AA) |
| `accent` | `#1D4ED8` | `#60A5FA` | `#60A5FA` | Primary interactive action |
| `solarGold` | `#B45309` | `#FBBF24` | `#FBBF24` | Celestial highlight, pinned items, live/important accent |
| `critical` | `#B91C1C` | `#F87171` | `#F87171` | ≤ 48h urgent / conflict / auth error |
| `calm` | `#047857` | `#34D399` | `#34D399` | Submitted, corroborated, synced |
| `liveCoral` | `#E11D48` | `#FB7185` | `#FB7185` | Schedule live-time line & current-time pill |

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

In `v6.0.0`, `assets/` contains only fonts. In `v7.0.0`, we create a cohesive, custom vector **Brand & Icon Kit** derived from a single geometric master mark (**The Observatory Astrolabe**: a crisp orbital ring + subtle radar sweep arc + 4-point north star centered on Obsidian Night `#0A101E` with Solar Gold `#FBBF24` & Celestial Blue `#60A5FA` accents — legible down to 16×16px!):

```text
assets/brand/
├── mark_master.svg              # Master 1024x1024 vector source (color)
├── mark_monochrome.svg          # Single-color vector for Android monochrome/notification & tray
├── mark_wordmark_dark.svg       # Horizontal logo for dark surfaces & website
├── mark_wordmark_light.svg      # Horizontal logo for light surfaces & website
├── tray/
│   ├── tray_idle.ico            # Crisp 16/24/32/48px Windows tray icon (calm neutral)
│   ├── tray_syncing.ico         # Subtle orbital accent state
│   └── tray_attention.ico       # Solar-gold / coral dot for unseen urgent update or conflict
└── generated/                   # Built deterministically by `tool/build_icons.py`
    ├── windows/app_icon.ico     # 16, 24, 32, 48, 64, 128, 256px multi-res ICO
    ├── android/                 # mipmap-mdpi..xxxhdpi + adaptive foreground/background/monochrome + ic_stat_quizradar
    ├── linux/quizradar.png      # 512px PNG
    └── web/                     # favicon.svg, favicon.ico, apple-touch-icon.png, og-card.png (1200x630)
```

- **Build Pipeline:** A small deterministic generator script (`tool/build_icons.py` or Dart script) renders all platform sizes from `mark_master.svg` and `mark_monochrome.svg` so Windows, Android, Linux, and the Website stay 100% visually synchronized.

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
