<div align="center">

<img src="site/assets/brand/favicon.svg" alt="QuizRadar Emblem" width="76" height="76" />

# QuizRadar

**Every exam, class, and conflict — locked on your radar.**

A calm, local-first academic radar for university students — built with a single Flutter codebase for **Windows Desktop** and **Android** (tablet, iOS, Linux, and macOS ready), with zero cloud accounts and zero telemetry.

[![Latest Release](https://img.shields.io/github/v/release/TheDragonSoft/QuizRadar?style=flat-square&color=2563EB&label=Release)](https://github.com/TheDragonSoft/QuizRadar/releases/latest)
[![Platform](https://img.shields.io/badge/Platforms-Windows%20x64%20%7C%20Android%20arm64-0F172A?style=flat-square)](https://thedragonsoft.github.io/QuizRadar/download/)
[![Local First](https://img.shields.io/badge/Privacy-Local--First%20SQLite-10B981?style=flat-square)](https://thedragonsoft.github.io/QuizRadar/docs/privacy-honesty.html)

[Download Installer & APK](https://thedragonsoft.github.io/QuizRadar/download/) · [Showcase & Docs](https://thedragonsoft.github.io/QuizRadar/) · [Changelog](https://thedragonsoft.github.io/QuizRadar/changelog/) · [Engineering Blueprint](docs/blueprint/00-INDEX.md)

</div>

---

## Celestial Observatory — Desktop, Tablet & Mobile

QuizRadar uses two refined Observatory themes — pure-black **Obsidian Night** and crisp warm-paper **Solar Dawn** — powered by self-hosted `PlusJakartaSans` and `JetBrainsMono`.

<p align="center">
  <img src="site/assets/screenshots/radar-desktop-night.png" alt="QuizRadar Desktop Radar — Obsidian Night" width="100%" />
</p>

<table>
  <tr>
    <td width="50%">
      <img src="site/assets/screenshots/schedule-desktop-night.png" alt="Desktop Weekly Schedule — Obsidian Night" width="100%" />
      <p align="center"><sub><strong>Weekly Schedule</strong> · Lunar Rail, calendar panel, Week A/B parity & timed exam tiles</sub></p>
    </td>
    <td width="50%">
      <img src="site/assets/screenshots/courses-desktop-night.png" alt="Desktop Courses & Grades — Obsidian Night" width="100%" />
      <p align="center"><sub><strong>Courses &amp; Grades</strong> · Attendance alerts, collapsible coursework, Total Coursework &amp; What-If</sub></p>
    </td>
  </tr>
  <tr>
    <td width="50%">
      <img src="site/assets/screenshots/radar-desktop-dawn.png" alt="Desktop Radar — Solar Dawn" width="100%" />
      <p align="center"><sub><strong>Solar Dawn Theme</strong> · Calm warm paper with starry Next-Up focus</sub></p>
    </td>
    <td width="50%">
      <img src="site/assets/screenshots/onboarding-desktop-night.png" alt="Guided Onboarding — Desktop" width="100%" />
      <p align="center"><sub><strong>Guided Onboarding</strong> · Zero login walls, live theme switcher &amp; 4 equal starting paths</sub></p>
    </td>
  </tr>
</table>

<p align="center">
  <img src="site/assets/screenshots/radar-mobile-night.png" alt="Android Mobile Radar — Obsidian Night" width="240" />
  &nbsp;&nbsp;
  <img src="site/assets/screenshots/radar-mobile-dawn.png" alt="Android Mobile Radar — Solar Dawn" width="240" />
  &nbsp;&nbsp;
  <img src="site/assets/screenshots/onboarding-mobile-dawn.png" alt="Android Mobile Onboarding — Solar Dawn" width="240" />
</p>

---

## Key Capabilities

- **Lunar Rail Desktop & Adaptive Tablet/Mobile Shells**
  - **Desktop (`≥ 960px`):** Calm `72px` Lunar Icon Rail, `60px` Top Command Strip (`Jump to… Ctrl+K` + `+ Add`), 1-click Dawn/Night switch, 3-Zone Focus Deck (Pulse Column + Radar Stream + side-by-side Inspector), and Schedule Calendar panel.
  - **Tablet (`600–959px`):** Lunar-styled `NavigationRail`, adaptive command strip, and split Courses/Schedule views.
  - **Mobile (`< 600px`):** Starry Observatory top bar, tactile filter pills, dashed date splitters, and floating dock with quick-add sheet.
- **Cross-Source Reconciliation & Honesty Doctrine**
  - Combines **Moodle LMS** (courses, quizzes, assignments, grades, forums), **Gmail** (read-only OAuth PKCE parsing English & Arabic professor announcements locally), **RFC 5545 `.ics` feeds**, and **offline timetable OCR**.
  - When sources disagree on a date, time, or room, QuizRadar surfaces both side-by-side (`Choose Moodle`, `Choose Gmail`, or `Split into two`) and saves your override permanently.
  - **Honesty Doctrine:** Unknown dates, rooms, or instructors always render as `—` — never fabricated.
- **Grades, Attendance & What-If Calculator**
  - Subject-first course hub with lecture attendance warnings, collapsible **Labs, Quizzes & Portfolio** rollup, honest **Total Coursework** summary, and interactive **What-If** target slider against real syllabus weights.
- **Weekly Schedule & Offline Timetable OCR**
  - Day / 3-Day / Week grid with **Week A/B** parity, single-date class exceptions (moved/cancelled/extra sessions), personal events, desktop clipboard paste (`Ctrl+V`), Android Share Sheet intake, and on-device WinRT OCR / Android ML Kit extraction (plus optional local vision or BYOK Gemini).
- **Local-First Privacy, Native Surfaces & Encrypted Backups**
  - Local SQLite v2 database with automatic pre-migration backup; all tokens stay strictly in **Windows Credential Manager** or **Android Keystore**.
  - Deterministic 48h / 24h / 2h reminders, overnight **Quiet Hours** + Morning Digest, 3-state Win32 system tray, Android home-screen widget, AES-256-GCM `.qradar` backups, private Google Drive `appDataFolder` sync, and SHA-256 verified GitHub Releases updates.

---

## Downloads

Pre-built signed/checksummed releases are published on [GitHub Releases](https://github.com/TheDragonSoft/QuizRadar/releases/latest) and the [Download Page](https://thedragonsoft.github.io/QuizRadar/download/):

| Platform | Package | Notes |
| --- | --- | --- |
| **Windows x64** | `QuizRadar-v*-windows-x64-setup.exe` | Branded Inno Setup installer (Start Menu, optional desktop shortcut, clean upgrades) |
| **Windows x64 (Portable)** | `QuizRadar-v*-windows-x64.zip` | Extract anywhere, no installation required |
| **Android (ARM64)** | `QuizRadar-v*-android-arm64.apk` | Direct install with Quiet Hours channels, Share Sheet OCR & home widget |

---

## Development & Verification

```bash
# Run all quality gates, static analysis, and sharded tests in parallel
./tool/fast_check.sh

# Individual checks
./tool/check_loc.sh --strict          # Enforces <= 300 LOC per file across lib/
python3 tool/check_test_shards.py     # Ensures all test suites are wired into shards
python3 tool/build_icons.py --check   # Deterministic Windows/Android/Linux/Web icons
python3 tool/verify_site.py           # Static site links, CSP & accessibility check
flutter analyze --fatal-infos
flutter test --no-pub --concurrency=4
```

## Documentation & Architecture

- **Static Website & User Guides:** [`site/`](site/) (deployed to [GitHub Pages](https://thedragonsoft.github.io/QuizRadar/))
- **Grand Engineering Blueprint & Traceability Matrix:** [`docs/blueprint/00-INDEX.md`](docs/blueprint/00-INDEX.md)
