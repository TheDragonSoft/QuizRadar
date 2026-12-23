# 01 — QuizRadar v7.0 Charter & Scope Lock

> **Lifecycle Phase:** Phase 1 — Inception
> **Baseline:** `v6.0.0` (commit `aee5ae8`)
> **Target Finish Line:** **`v7.0.0`** Flagship Release (Windows Desktop + Android + Static Showcase/Docs Website)

---

## 1. Vision Statement

**QuizRadar** is a calm, honest, local-first academic radar for university students. It unifies fragmented university signals—Moodle assignments, gradebooks, forums, professor emails, ICS calendars, and messy timetable screenshots—into one clear, conflict-aware timeline that works natively on **Windows Desktop** and **Android**, with zero cloud servers and zero fabricated data.

---

## 2. Honest Diagnosis of `v6.0.0` (Why `v7.0.0` Exists)

`v6.0.0` proved the core architecture works, but an honest codebase audit reveals **system-wide shallowness and fragility**:

| Area | `v6.0.0` Reality | `v7.0.0` Deepening Target |
|---|---|---|
| **Module Structure** | 14 files exceed 300 LOC (up to 1,388 LOC in `radar_screen.dart`, 1,255 LOC in `schedule_screen.dart`, 932 LOC in `app_controller.dart`). | Every production Dart file `<= 300 LOC` with clean domain/state/UI separation. |
| **Data Model & DB** | Schema v1 has empty `onUpgrade`, no indexes, no semesters, no student section/group, no overrides/dismissals, no sync run logs, no schedule exceptions. | Schema v2 with lossless v1→v2 migration, indexes, multi-semester support, user overrides, exception dates, and sync audit trail. |
| **Multi-Source Intelligence** | `Assessment.mergeKey` includes `source.name`, so Moodle + Gmail + ICS talking about the *same* quiz create duplicates instead of reconciling evidence. | Cross-source Evidence & Reconciliation Engine with confidence tiers and side-by-side conflict resolution UI. |
| **Parsing & OCR Verification** | Small ad-hoc fixture set; fragile against bilingual/abbreviated emails, reschedules, cancellations, and multi-section timetables. | Quantitative **Gold Fixture Corpus** (50+ anonymized real-world samples) with automated precision/recall regression gates. |
| **Schedule & Study Reality** | `weekParityForDate` hardcodes odd/even ISO weeks; `detectConflicts` only checks adjacent sorted pairs; no class-vs-quiz overlap detection or cancelled-class exceptions. | Anchor-date Week A/B parity, full N-way crunch + class-collision detection, per-date schedule exceptions, and realistic prep checklists. |
| **Platform & Background Craft** | Basic Win32 tray and Android widget; limited offline degradation UX, no quiet hours, no sync diagnostics/retry inspector. | Rock-solid offline-first UX, smart quiet hours & grouped alerts, actionable sync health diagnostics, polished tray states & Android widget. |
| **Brand, Icons & Website** | Only fonts in `assets/`; default/basic icons; no formal `DESIGN.md` contract; no product showcase/docs website. | Complete **Celestial Observatory** design specification, custom vector brand & icon suite (Windows + Android + tray), and static showcase/docs/download website. |

---

## 3. Measurable v7.0 Goals

Every Use Case and Milestone in this blueprint must trace directly to at least one of these 6 goals:

- **G1 — Zero-Friction Daily Clarity:** A student opening QuizRadar on Windows or Android understands *what needs attention today, what changed since yesterday, and what conflicts exist* in under 5 seconds—even completely offline.
- **G2 — Cross-Source Truth & Honesty:** Moodle, Gmail, ICS, OCR, and manual entries reconcile into unified records with explicit provenance, confidence levels, and zero silent overwrites of user edits.
- **G3 — Measurable Parsing & OCR Reliability:** ≥ 95% field-level accuracy across the 50+ sample **Gold Fixture Corpus** (announcements, emails, ICS, timetable OCR) with zero silent fabrication when fields are ambiguous or missing.
- **G4 — Platform-Grade Native Polish (Windows + Android):** Seamless background sync, quiet-hours-aware notifications, native tray states, Android Share Sheet + Home Widget, full keyboard navigation on desktop, and WCAG AA accessibility across all 3 themes.
- **G5 — Cohesive Celestial Observatory Brand & Static Web Presence:** Unified brand identity across app icons, tray icons, in-app visuals, and a fast static showcase + downloads + docs website (`site/`).
- **G6 — AI-Maintainable Engineering Discipline:** 100% of production files `<= 300 LOC`, `flutter analyze --fatal-infos` clean, 100% V-Model traceability coverage across all P0/P1 Use Cases, and golden visual verification for desktop + mobile in `Solar Dawn` and `Obsidian Night`.

---

## 4. Explicit Non-Goals (Anti-Scope Lock)

To guarantee QuizRadar grows **deeper, not bigger**, the following are **explicitly out of scope for `v7.0.0`** and must be rejected if proposed:

1. **No Web App / PWA:** The Flutter app remains strictly native (Windows Desktop + Android; iOS/Linux/macOS build-ready). The website (`site/`) is strictly static showcase, documentation, and release downloads.
2. **No Proprietary Cloud Backend / Accounts:** Zero QuizRadar servers, zero telemetry, zero login walls. Optional sync uses only the user's own Google Drive `appDataFolder` or encrypted local export.
3. **No Feature-Creep Study Suites:** No flashcard decks, no Pomodoro timers, no social chat/forums, no AI homework solver/tutor, no note-taking wiki.
4. **No Unverified AI Magic:** AI (on-device LiteRT-LM, BYOK Gemini, local Ollama) is strictly an *assistive extractor* behind explicit preview & user confirmation—never an autonomous mutator of grades or deadlines.
5. **No Speculative LMS Sprawl:** Focus on deep mastery of **Moodle + Gmail + ICS + Timetable Image/PDF** rather than half-baked Canvas/Blackboard/Teams connectors in v7.0. (Keep the `Connector` abstraction clean so future LMS adapters plug in cleanly post-v7.0.)

---

## 5. Start & End Boundaries (Definition of Done for `v7.0.0`)

### Explicit Start Gate (`M0` Entry)
- Blueprint approved in `docs/blueprint/` and wired into [AGENTS.md](../../AGENTS.md).
- Baseline `v6.0.0` tests passing (`flutter analyze --fatal-infos && flutter test`).

### Explicit End Gate (`v7.0.0` Release Sign-Off)
`v7.0.0` is **complete** if and only if **all** of the following are verified true:
1. **Use Cases:** 100% of all **78 atomic Use Cases** (`UC-01.1`–`UC-11.6`) in [UC-00-CATALOG.md](use-cases/UC-00-CATALOG.md) are `Verified` in [07-TRACEABILITY-MATRIX.md](07-TRACEABILITY-MATRIX.md).
2. **Corpus Quality:** Gold Fixture Corpus regression suite passes with ≥ 95% accuracy and 0 Honesty Doctrine violations.
3. **Code Hygiene:** `flutter analyze --fatal-infos` passes with 0 issues; all production files in `lib/` are `<= 300 LOC`; v1→v2 SQLite migration test passes on real `v6.0.0` fixture DB.
4. **Visual & UX Sign-Off:** Real-font golden screenshots rendered for all primary screens across Desktop + Mobile and `Solar Dawn` + `Obsidian Night`, with unanimous `Approve` from 3 fresh specialist reviewers.
5. **Native Builds & Packaging:** Green CI release artifacts for Windows x64 (staged and verified on test PC) and Android APK, branded with the v7.0 icon suite.
6. **Website Live:** Static showcase + downloads + docs site built, checked for responsive visual craft, and ready for GitHub Pages deployment pointing to `v7.0.0` release assets.
7. **Tag & Release Notes:** Git tag `v7.0.0` pushed to `origin` (Forgejo, auto-mirrored to GitHub) with complete changelog and migration notes.
