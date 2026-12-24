# 06 — Static Showcase Website, Packaging & Release Pipeline

> **Lifecycle Phase:** Phase 2 — Elaboration
> **Goals Served:** `G4` (Native Builds), `G5` (Static Web Presence), `G6` (Repeatable Releases)
> **Strict Rule:** Zero Web App / PWA. The website in `site/` is a **100% static showcase, documentation, and download hub** pointing to native Windows & Android releases.

---

## 1. Static Website Architecture (`site/`)

### Stack & Hosting
- **Location:** `site/` inside the QuizRadar repository (strictly isolated from `lib/` and `pubspec.yaml`).
- **Technology:** Zero-bloat static site (clean hand-crafted semantic HTML + modular CSS sharing the exact **Celestial Observatory** tokens + tiny progressive-enhancement JS for theme toggle, platform detection, and GitHub Releases API latest-version badge — or Astro static export if markdown docs rendering is preferred; zero heavy SPA runtime).
- **Hosting:** Deployed automatically via `.github/workflows/pages.yml` to **GitHub Pages** on push to `main` (touching `site/**`) or on release tags `v*`.
- **Fonts & Assets:** Self-hosted `PlusJakartaSans` & `JetBrainsMono` (reusing the exact app typography), custom `assets/brand/` SVGs, OpenGraph card (`1200×630`), and real high-DPI v7.0 Windows + Android screenshots.

---

## 2. Website Information Architecture & Pages

```text
site/
├── index.html                   # Hero showcase, honest product story, theme toggle (Solar Dawn / Obsidian Night)
├── download/
│   └── index.html               # Windows x64 + Android APK direct download cards, SHA-256 checksums, install guide
├── docs/
│   ├── index.html               # Documentation hub
│   ├── moodle-setup.html        # How to get a Moodle mobile security token safely
│   ├── gmail-and-ics.html       # Read-only Gmail OAuth & ICS calendar subscriptions
│   ├── timetable-ocr.html       # Offline OCR, confidence review & optional local/BYOK AI
│   ├── privacy-honesty.html     # Zero-server architecture, OS secure storage, Honesty Doctrine
│   └── troubleshooting.html     # Common university VPN/TLS, Windows SmartScreen, Android battery tips
├── changelog/
│   └── index.html               # Clean version history highlighting v6 -> v7.0 deepening
├── assets/                      # Brand SVGs, real v7.0 app screenshots (Dawn + Night), favicons
└── styles/                      # Shared Celestial Observatory CSS tokens + responsive layout
```

### Design & Copy Guardrails for `site/` (Concept 2 — "Celestial Command Deck")
1. **2-Theme Observatory Parity:** Supports `Obsidian Night` (pure `#000000` OLED black with subtle starry viewport gutters) and `Solar Dawn` via external CSS + external JS (`classList`/`dataset`/`textContent` only, 100% strict CSP `default-src 'self'`), bundled offline `PlusJakartaSans` + `JetBrainsMono`, and the restored animated **v5 Calendar-Radar** SVG emblem.
2. **Constellation Hero & Overlapping Stage:** Framed glowing Constellation Sky Canopy (plotted SVG constellations + twinkling gold & white stars + Solar Dawn incandescent sun) with a plain sentence-case headline and the real Desktop Radar screenshot pulling up across the starry horizon edge above the fold.
3. **Interactive Proof & Asymmetric Bento (Zero Repetitive 5/7 Splits):**
   - Interactive 3-step ARIA tablist (`01 Capture → 02 Reconcile → 03 Focus`) with keyboard navigation showing one concrete real-world reconciliation example.
   - Asymmetric 4-card architectural bento: wide Courses & What-If card, tall Brushed-Titanium Android hardware phone bezel, Schedule Week B + per-date exception card, and tightly framed `Ctrl+K` Command Palette + 3-state Windows Tray showcase.
   - Mission Control Download Hub (`download/index.html`) with OS-smart spotlight card, tabbed SHA-256 verification terminal (PowerShell & Linux/macOS/Termux with honest offline fallback), and automatic `v6 → v7` backup note.
4. **Zero Marketing Slop & Strict Verification:** No fake testimonials, no invented user counters, no ALL-CAPS eyebrows. Must pass `python3 tool/verify_site.py` with zero warnings across all 9 pages.

---

## 3. Native Packaging & CI/CD Split (Forgejo-First + GitHub Multi-OS)

Following the Homelab Git & CI workflow:

| Pipeline | Host & File | Trigger | Responsibilities |
|---|---|---|---|
| **Fast Dev CI** | Forgejo `devbox-runner` (`.forgejo/workflows/devbox-ci.yml`) | Every push & PR | `flutter pub get`, `flutter analyze --fatal-infos`, **LOC Guard (`<=300 LOC/file`)**, full `flutter test` (including Gold Fixture Corpus benchmarks & v1→v2 migration test). |
| **Multi-OS Build & Release** | GitHub Actions (`.github/workflows/ci-release.yml`) | Push to `main`, PRs, tags `v*` | Ubuntu test gate → **Windows x64 release build** (`QuizRadar-vX.Y.Z-windows-x64.zip` + optional Inno Setup `.exe` installer) + **Android release APK** (`QuizRadar-vX.Y.Z-android-arm64.apk` + universal APK) + `SHA256SUMS.txt` + GitHub Release publication on `v*` tag. |
| **Static Website Deploy** | GitHub Actions (`.github/workflows/pages.yml`) | Push touching `site/**` or tag `v*` | Validates links/HTML/CSS, uploads `site/` artifact, deploys to GitHub Pages. |

---

## 4. Windows User-Test Staging Contract (Inherited from `AGENTS.md`)

Whenever a Windows CI build completes for real-device verification:
1. Download the `quizradar-windows-x64` artifact.
2. Stop any running `quizradar.exe` cleanly on `DESKTOP-4OSJ6UT`.
3. Atomically swap the bundle into `C:\Users\ANXOMXR\Downloads\quizradar-windows-x64`.
4. **Do not auto-launch** — notify the user so they can launch and test directly.

---

## 5. `v7.0.0` Release Checklist (Phase 4 — Transition)

- [ ] `pubspec.yaml` bumped to `7.0.0+1` and icon kit regenerated across Windows, Android, Linux, and `site/`.
- [ ] `flutter analyze --fatal-infos`, LOC Guard (`<=300 LOC/file`), Gold Corpus benchmark (≥ 95%), and full `flutter test` green on Forgejo CI.
- [ ] Real `v6.0.0` → `v7.0.0` SQLite upgrade tested on Windows test PC and Android device with zero data loss.
- [ ] All **78 atomic Use Cases** (`UC-01.1`–`UC-11.6`) verified in `07-TRACEABILITY-MATRIX.md`.
- [ ] Unanimous 3-Specialist Sign-Off on final app golden screenshots **and** `site/` responsive screenshots (desktop + mobile, `Solar Dawn` + `Obsidian Night`).
- [ ] Tag `v7.0.0` pushed to `origin` (Forgejo → auto-mirrors to GitHub → triggers Release + GitHub Pages deploy).
