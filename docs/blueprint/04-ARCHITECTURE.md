# 04 — Software Architecture, Modularization & Platform Parity

> **Lifecycle Phase:** Phase 2 — Elaboration
> **Goals Served:** `G4` (Platform-Grade Native Polish), `G6` (AI-Maintainable Engineering Discipline)

---

## 1. C4 System Context & Container Architecture

```mermaid
flowchart TB
    Student["University Student (Windows Desktop / Android)"]

    subgraph NativeApp["QuizRadar v7.0 Native App (Single Flutter Codebase)"]
        UI["UI Layer (lib/ui/*) — Celestial Observatory Screens & Adaptive Shell"]
        State["State Layer (lib/state/*) — Focused Riverpod Notifiers"]
        Domain["Core Domain (lib/core/*) — Models, Parsers, Reconciler, DiffEngine, Planner, OCR/AI"]
        Connectors["Connectors (lib/connectors/*) — Moodle, Gmail, ICS, Drive Backup"]
        Platform["Platform Bridges (lib/platform/*) — Win32 Tray, WinRT OCR, Android ML Kit, Share, Widget, Notifications, OAuth, Updater"]
        DB[("Local SQLite v2 (sqflite / FFI)")]
        Sec[("OS Secure Storage (Keystore / Credential Manager)")]
    end

    subgraph External["External Services (Direct Device-to-Service, Zero QuizRadar Server)"]
        Moodle["University Moodle Web Services"]
        Gmail["Google Gmail API (Read-Only OAuth)"]
        Drive["Google Drive appDataFolder (Optional)"]
        ICS["ICS Calendar Feeds"]
        AI["Optional AI: On-Device LiteRT-LM / Local Ollama / BYOK Gemini"]
    end

    subgraph StaticWeb["Separate Static Website (site/ → GitHub Pages)"]
        Site["Showcase, Docs & GitHub Releases Download Hub (Zero Web App)"]
    end

    Student --> UI
    Student -.-> Site
    UI --> State
    State --> Domain
    State --> Connectors
    State --> Platform
    Domain --> DB
    Connectors --> Sec
    Connectors --> Moodle
    Connectors --> Gmail
    Connectors --> Drive
    Connectors --> ICS
    Domain --> AI
```

### Architectural Rules
1. **Strict Layering:** `lib/core/` has **zero** Flutter widget imports (`package:flutter/material.dart` forbidden in `lib/core/`). Pure Dart makes every domain rule trivially fast to unit test.
2. **Zero God-Files:** Every production Dart file in `lib/` **must stay `<= 300 LOC`**.
3. **One-Way Data Flow:** UI dispatches intents to focused Riverpod notifiers → Notifiers invoke pure domain services & repositories → SQLite persists → immutable state snapshots flow back to UI.
4. **Resilient Connectors:** Every connector returns a typed `ConnectorResult<T>` (success, partial with warnings, offline, authExpired, transientError) — never raw uncaught `DioException` crashes.

---

## 2. State Architecture (Replacing the 932-LOC `AppController`)

`v6.0.0` concentrates all state and orchestration in a single 932-line `lib/state/app_controller.dart`. In `v7.0.0`, state is split into **6 focused, composable Riverpod providers** (each `<= 250 LOC`):

| Provider / File | Responsibility |
|---|---|
| `lib/state/semester_notifier.dart` | Active semester, semester switcher, archive/create term, Week A anchor date. |
| `lib/state/courses_notifier.dart` | Courses CRUD, aliases, student section/group, schedule slots & per-date exceptions. |
| `lib/state/radar_notifier.dart` | Assessments, evidence/conflict resolution, user overrides, checklist progress, dismissals, derived radar sort & conflicts. |
| `lib/state/sync_notifier.dart` | Orchestrating Moodle/Gmail/ICS sync runs, `DiffEngine`, `ReconciliationEngine`, `SyncRun` diagnostics, backoff & tray/widget refresh. |
| `lib/state/settings_notifier.dart` | Theme mode, calendar view, quiet hours, notification preferences, AI backend config, Drive backup & encrypted local export. |
| `lib/state/auth_notifier.dart` | Moodle token connection & Google OAuth lifecycle (reads/writes strictly via `SecureStore`). |

---

## 3. v6.0.0 God-File Decomposition Map (`<= 300 LOC` Target)

All 14 files currently exceeding 300 LOC in `v6.0.0` are scheduled for clean extraction during Milestones `M1`–`M5`:

| Current v6 File | v6 LOC | Target v7 Decomposition (all `<= 300 LOC`) |
|---|---|---|
| `lib/ui/radar/radar_screen.dart` | 1,388 | `radar_screen.dart` (shell/layout), `radar_briefing_header.dart`, `radar_assessment_card.dart`, `radar_changes_strip.dart`, `radar_conflict_banner.dart`, `radar_filters_bar.dart` |
| `lib/ui/schedule/schedule_screen.dart` | 1,255 | `schedule_screen.dart`, `schedule_week_grid.dart`, `schedule_day_column.dart`, `schedule_slot_tile.dart`, `schedule_now_indicator.dart`, `schedule_exception_sheet.dart` |
| `lib/ui/shell/app_shell.dart` | 942 | `app_shell.dart`, `desktop_navigation_rail.dart`, `mobile_navigation_bar.dart`, `keyboard_shortcuts.dart`, `sync_status_banner.dart` |
| `lib/state/app_controller.dart` | 932 | Split into the 6 focused Riverpod notifiers in Section 2 above |
| `lib/ui/settings/settings_screen.dart` | 870 | `settings_screen.dart`, `settings_appearance_card.dart`, `settings_semester_card.dart`, `settings_privacy_card.dart`, `settings_diagnostics_card.dart` (+ existing sub-cards trimmed <=300) |
| `lib/ui/courses/course_detail_screen.dart` | 771 | `course_detail_screen.dart`, `course_overview_tab.dart`, `course_grades_tab.dart`, `course_whatif_card.dart`, `course_announcements_tab.dart` |
| `lib/core/parse/announcement_parser.dart` | 616 | `announcement_parser.dart` (coordinator), `date_time_extractor.dart`, `course_matcher.dart`, `assessment_classifier.dart`, `section_filter.dart` |
| `lib/core/ai/timetable_ocr_parser.dart` | 598 | `timetable_ocr_parser.dart`, `ocr_grid_detector.dart`, `ocr_cell_parser.dart`, `ocr_confidence_scorer.dart` |
| `lib/connectors/moodle/moodle_client.dart` | 559 | `moodle_client.dart`, `moodle_api_transport.dart`, `moodle_mappers.dart`, `moodle_grade_mapper.dart` |
| `lib/theme/celestial_sky.dart` | 535 | `celestial_sky.dart`, `celestial_painter.dart`, `celestial_palettes.dart` |
| `lib/core/db/local_store.dart` | 522 | `local_store.dart` (open/tx), `schema_v2.dart` (DDL + v1→v2 migration), `course_dao.dart`, `assessment_dao.dart`, `sync_dao.dart` |
| `lib/ui/courses/courses_screen.dart` | 507 | `courses_screen.dart`, `course_card.dart`, `course_editor_sheet.dart` |
| `lib/ui/shell/command_palette.dart` | 504 | `command_palette.dart`, `command_registry.dart`, `command_palette_results.dart` |
| `lib/theme/tokens.dart` | 458 | `tokens.dart` (theme assembly), `color_tokens.dart`, `typography_tokens.dart`, `spacing_tokens.dart` |

*Also trim border-line files (`settings_sync_cards.dart` 427, `google_oauth.dart` 425, `sidebar_widgets.dart` 421, `edge_ai_service.dart` 410, `settings_edge_ai_card.dart` 403, `timetable_import_dialog.dart` 350, `notifications.dart` 343, `detail_inspector.dart` 334, `vision_extractor.dart` 306, `settings_updates_card.dart` 306, `slot_editor_fields.dart` 305) cleanly under 300 LOC when touched.*

---

## 4. Core New Subsystems in `lib/core/`

1. **`lib/core/reconcile/reconciliation_engine.dart`:**
   - Matches incoming evidence across Moodle, Gmail, ICS, and Manual entries using normalized `(semesterId, courseId, type, titleSimilarity, dateProximity)`.
   - Merges agreeing sources (`confidence = corroborated`), flags disagreements (`lifecycleState = conflicted`), and strictly preserves `AssessmentOverride`.
2. **`lib/core/plan/conflict_detector.dart`:**
   - Full N-way **48-hour Assessment Crunch** detection (not just adjacent pairs).
   - **Class-vs-Assessment Collision** detection (flags when an online quiz/exam window overlaps another course's scheduled lecture/lab).
   - **Schedule Slot Overlap** detection when editing or importing timetables.
3. **`lib/core/backup/encrypted_archive.dart`:**
   - Password-derived AES-GCM / authenticated JSON export & restore for offline device migration (strictly excluding credentials/tokens).

---

## 5. Windows Desktop & Android Parity Matrix

| Capability | Windows Desktop (`x64`) | Android (`API 26+`) | Shared Contract |
|---|---|---|---|
| **SQLite v2 DB** | `sqflite_common_ffi` | `sqflite` / FFI | Identical `AppStore` DAO interface |
| **Secure Token Storage** | Windows Credential Manager | Android EncryptedSharedPreferences / Keystore | `SecureStore` abstraction |
| **Google OAuth** | Loopback PKCE (`127.0.0.1`) | Native Android Google Sign-In / AppAuth | `GoogleOAuthService` |
| **Offline Timetable OCR** | WinRT `Windows.Media.Ocr` (2-pass) | Google ML Kit On-Device Text Recognition | `OfflineOcrService` → `OcrDocument` |
| **Optional On-Device VLM** | LiteRT-LM / Local Ollama | LiteRT-LM (device capability gated) | `EdgeAiService` |
| **Background Sync** | Periodic timer + Win32 tray background host | WorkManager periodic task (battery-respecting) | `BackgroundSyncController` |
| **Quick Glance Surface** | Win32 System Tray (idle/syncing/alert icons + context menu + minimize-to-tray) | Android Home-Screen Glance Widget (next 3 items + today's classes) | Shared `GlanceSnapshot` serializer |
| **Incoming Content** | Drag-and-drop image/ICS/text + Paste (`Ctrl+V`) | Android Share Sheet (image / PDF / text / `.ics`) | Shared `ImportIntake` pipeline |
| **Notifications** | Windows Toast notifications + quiet hours | Android Notification Channels (Exam Reminders, Grade/Change Alerts, Sync Health) + quiet hours | `NotificationService` |
| **Navigation & Input** | Left collapsible sidebar, 2-pane inspector, `Ctrl+K` Command Palette, full keyboard shortcuts | Bottom navigation bar, bottom sheets, swipe triage, 48dp+ touch targets | Adaptive `AppShell` (`<600`, `600–1024`, `>1024`) |
| **Updates** | GitHub Releases version check + installer/ZIP download prompt | GitHub Releases version check + APK download link | `UpdaterService` |
