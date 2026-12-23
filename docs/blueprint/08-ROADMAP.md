# 08 — QuizRadar v7.0 Bounded Roadmap (Start to End)

> **Lifecycle Structure:** Bounded 4-Phase RUP-V + XP Schedule (`M0` → `M8`) covering all **78 atomic Use Cases** (`UC-01.1`–`UC-11.6`).
> **Ordering Principle (Spiral Risk-First):** Eliminate data, schema, corpus, and reconciliation risks **first** (`M1`–`M3`), rebuild UI cleanly on solid modules (`M4`), harden OS surfaces & encrypted backup (`M5`), craft Brand/Icons (`M6`) & Static Website (`M7`), and close cleanly at `M8` (`v7.0.0` Tag).

---

## Roadmap Overview

```mermaid
flowchart LR
    M0["M0: Blueprint & LOC Guard"] --> M1["M1: Schema v2, Semesters, Courses & State Split"]
    M1 --> M2["M2: Gold Corpus, Parser, Reconciler & Conflicts"]
    M2 --> M3["M3: Resilient Connectors & Timetable OCR"]
    M3 --> M4["M4: Celestial UI Decomposition & Full CRUD Depth"]
    M4 --> M5["M5: Native Surfaces, Alerts, Intake & Encrypted Backup"]
    M5 --> M6["M6: Custom Brand & Icon Asset Kit"]
    M6 --> M7["M7: Static Showcase, Downloads & Docs Site"]
    M7 --> M8["M8: Release Hardening & v7.0.0 Tag"]
```

---

## Milestone Definitions (Start & Exit Criteria)

### `M0` — Inception & Blueprint Lock *(Phase 1–2 — Current)*
- **Deliverables:** Complete `docs/blueprint/` (`00`–`08` + 11 subsystem files covering **78 atomic Use Cases**), linked from `AGENTS.md`, plus `tool/check_loc.sh` tracking files >300 LOC.
- **Exit Gate:** You approve this blueprint; baseline `v6.0.0` `flutter analyze --fatal-infos && flutter test` is green.

### `M1` — Domain Foundation, SQLite v2 Migration, Course CRUD Core & State Split *(Phase 3)*
- **Use Cases:** `UC-01.2`–`01.7`, `UC-02.1`–`02.4`, `UC-02.9`
- **Deliverables:**
  - New v7 models (`Semester`, `ScheduleException`, `AssessmentEvidence`, `AssessmentOverride`, `ChecklistItem`, `SyncRun`, updated `Course` & `Assessment`).
  - Split `lib/core/db/local_store.dart` (522 LOC) into `local_store.dart`, `schema_v2.dart`, `course_dao.dart`, `assessment_dao.dart`, `sync_dao.dart` (all `<= 300 LOC`).
  - Lossless `v1 → v2` migration verified against frozen `test/fixtures/db/v6_baseline.db`.
  - Split `lib/state/app_controller.dart` (932 LOC) into the 6 focused Riverpod notifiers (`04-ARCHITECTURE.md`).
  - Atomic course add/edit/delete-cascade/merge and semester CRUD/parity logic.
- **Exit Gate:** 100% existing + new migration/CRUD/parity tests green; zero regressions on `v6.0.0` data.

### `M2` — Gold Fixture Corpus, Parser Split, Reconciliation & Conflict Engine *(Phase 3)*
- **Use Cases:** `UC-04.3`–`04.9` (core logic), `UC-08.1`–`08.6`
- **Deliverables:**
  - Curate **Gold Fixture Corpus** (`announcements/`, `emails/`, `ics/`, `reconciliation/`).
  - Decompose `announcement_parser.dart` (616 LOC) into 5 clean modules (`<= 300 LOC`) with section filter, bilingual EN/AR support, reschedules, and cancellation proposals.
  - Build `ReconciliationEngine` (`AssessmentEvidence` merging, conflict flagging, split exclusions, strict `AssessmentOverride` & dismiss non-resurrection).
  - Build `ConflictDetector` (N-way 48h crunches + cross-course class-vs-exam overlap respecting `ScheduleException`s).
- **Exit Gate:** Corpus benchmark ≥ 95% accuracy with 0 fabricated fields; 100% pass on reconciliation & conflict suites.

### `M3` — Resilient Connectors & Timetable OCR Precision *(Phase 3)*
- **Use Cases:** `UC-05.1`–`05.6`, `UC-06.1`–`06.6`, `UC-07.1`–`07.4`
- **Deliverables:**
  - Decompose `moodle_client.dart` (559 LOC) with typed `ConnectorResult`, partial-module resilience, disconnect retention choices, and `SyncRun` audit logging.
  - Harden Gmail sync (reply-chain isolation, spam filter, token refresh recovery) and ICS parser (DST/TZID, `RRULE`, `STATUS:CANCELLED`, all-day honesty, feed management).
  - Decompose `timetable_ocr_parser.dart` (598 LOC) + add 10-fixture timetable corpus + `OcrConfidenceScorer` + interactive preview & Merge/Replace commit.
- **Exit Gate:** All 55+ Gold Corpus fixtures green (≥ 95%); connector error-recovery tests green; Preview goldens 3/3 approved.

### `M4` — Celestial UI Decomposition & Complete Interactive Workflows *(Phase 3)*
- **Use Cases:** `UC-01.1`, `UC-02.5`–`02.8`, `UC-02.10`, `UC-03.1`–`03.9`, `UC-04.1`–`04.10` (UI), `UC-08.4`, `UC-09.1`–`09.2`, `UC-10.6`
- **Deliverables:**
  - Split `tokens.dart` & `celestial_sky.dart` (`<= 300 LOC`); enforce zero hardcoded hex colors + WCAG AA subject accents.
  - Decompose `app_shell.dart` (942), `radar_screen.dart` (1,388), `schedule_screen.dart` (1,255), `courses_screen.dart` (507), `course_detail_screen.dart` (771), `settings_screen.dart` (870) into crisp `<= 300 LOC` feature widgets.
  - Ship guided Onboarding, 2-pane Desktop Radar with side-by-side Conflict Resolution UI, What-Changed triage strip, Schedule slot CRUD + per-date exceptions + custom events, and Course Hub + Honest Gradebook + What-If Calculator.
- **Exit Gate:** Real-font PNG goldens rendered across all primary screens (Desktop + Mobile, `Solar Dawn` + `Obsidian Night`) with unanimous 3/3 Specialist `Approve`.

### `M5` — Native Surfaces, Smart Alerts, Intake, Diagnostics & Encrypted Backup *(Phase 3)*
- **Use Cases:** `UC-07.5`–`07.6`, `UC-09.3`–`09.6`, `UC-10.1`–`10.5`, `UC-11.1`–`11.6`
- **Deliverables:**
  - Single-flight Background Sync + Settings Sync Diagnostics Inspector.
  - Deterministic Reminders + Quiet Hours + Morning Digest + Grouped Alerts + Android Channels + Denied Permission UX.
  - Command Palette (`Ctrl+K`) split `<= 300 LOC` + Win32 tray states + Android Glance Widget + Android Share Sheet / Desktop drop-paste intake.
  - Drive `appDataFolder` sync + conflict merge + AES-GCM `.qradar` encrypted export/restore + security scrub tests + semver Updater.
- **Exit Gate:** **100% of `lib/**/*.dart` files pass `<= 300 LOC` CI guard (`QG-LOC`)**; all **78/78** atomic Use Cases `Implemented`/`Verified`.

### `M6` — Brand Identity & Complete Platform Icon Suite *(Phase 3)*
- **Deliverables:** Master vector Observatory Astrolabe mark (`assets/brand/mark_master.svg`, `mark_monochrome.svg`, light/dark wordmarks) + deterministic `tool/build_icons.py` generating Windows `.ico`, 3 Win32 tray `.ico`s, Android adaptive/monochrome/notification icons, Linux PNG, and Web favicons/OG card.
- **Exit Gate:** Icons verified at 16px, 32px, 48px, 192px, and 512px in light & dark OS chrome; 3/3 Specialist `Approve`.

### `M7` — Static Showcase, Downloads & Documentation Website (`site/`) *(Phase 3)*
- **Deliverables:** Build static `site/` (Home showcase with real v7.0 Dawn/Night screenshots, Downloads hub with SHA-256 checksums, 5 Docs guides, Changelog) + `.github/workflows/pages.yml`.
- **Exit Gate:** Desktop + mobile screenshots of `site/` (both themes) pass 3/3 Specialist `Approve`; zero broken links; strictly static (zero Web/PWA app).

### `M8` — Transition, Real-Device QA & `v7.0.0` Release Sign-Off *(Phase 4 — End)*
- **Deliverables:** Bump `pubspec.yaml` to `7.0.0+1`, update `README.md`, audit 78/78 `Verified` in `07-TRACEABILITY-MATRIX.md`, stage Windows x64 build onto `DESKTOP-4OSJ6UT` for your direct testing, verify Android APK + real `v6.0.0 → v7.0.0` DB upgrade, push tag `v7.0.0` to `origin`.
- **Exit Gate:** Every checkbox in `01-CHARTER.md` Section 5 (Release Sign-Off) checked green. **QuizRadar `v7.0.0` Complete.**
