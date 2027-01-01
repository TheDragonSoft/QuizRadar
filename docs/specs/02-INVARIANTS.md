# QuizRadar — Cross-Surface Domain & Platform Invariants

> **Single Source of Truth for Feature Contracts (`docs/specs/FEAT-*.md`).**
> Extends and references [`docs/blueprint/03-DOMAIN-AND-DATA.md`](../blueprint/03-DOMAIN-AND-DATA.md). Any Tier 1+ contract touching these surfaces MUST reference the relevant `INV-*` IDs and preserve them across every screen, widget, cache, and database table.

---

## 1. Core Domain & Honesty Invariants (from `03-DOMAIN-AND-DATA.md`)

| ID | Invariant | Authoritative Enforcement |
|---|---|---|
| **INV-01** | **No Fabrication:** Never invent dates, times, rooms, instructors, scores, or weights. Unknown values stay `null` in models/SQLite and render as `—` (or honest TBA labels per `INV-07`). | `lib/core/models/`, `lib/core/parse/`, widget assertions |
| **INV-02** | **Explicit Provenance:** Any inferred `dateIso`, `startTime`, or `room` MUST carry a non-empty `provenanceNote` and `confidence = inferred` (never `verified`). | `lib/core/parse/`, `lib/core/reconcile/` |
| **INV-03** | **Confidence Tiers:** Every `Assessment` carries an explicit confidence tier (`verified`, `corroborated`, `inferred`, `manual`, `conflicted`). | `lib/core/models/assessment.dart` |
| **INV-04** | **User Override Precedence:** Fields stored in `AssessmentOverride` are never overwritten or resurrected by automated sync; disagreements append `AssessmentEvidence` (`is_conflicting = true`). | `lib/core/reconcile/reconciliation_engine.dart` |
| **INV-05** | **Subject Names First:** Full `Course.name` is always the primary UI label; raw course codes appear only as secondary metadata. | All `lib/ui/` surfaces & review checklist |
| **INV-06** | **Zero-Noise Baseline Sync:** First sync of a newly connected source establishes a baseline snapshot and emits `0` `ChangeEvent` alerts. | `lib/core/diff/diff_engine.dart` |

---

## 2. Cross-Surface Runtime, UX & Platform Invariants

| ID | Invariant | Authoritative Source & Surfaces |
|---|---|---|
| **INV-07** | **Untimed, TBA & Day-Deadline Semantics:** All screens (Radar, Schedule, Courses, Inspector, Notifications) classify temporal state through `classifyAssessmentTime` / `classifyCustomEventTime` and format via `formatAssessmentTimeBadge` / `formatCustomEventTimeBadge`. Missing/invalid `dateIso` -> `Date TBA` (`Unscheduled (N)` shelf); dated assessment without valid `startTime` -> `Time TBA`; dated custom event without `startTime` -> `All day`; `23:55–23:59` (and `00:00` on assignment/onlineQuiz/labAssessment without `endTime > startTime`) -> `Due HH:MM` day-deadline band, never stretching hourly grids to midnight. | `lib/core/plan/event_time_classifier.dart`, `lib/core/plan/day_agenda_builder.dart`, `lib/ui/schedule/schedule_all_day_band.dart`, `lib/ui/schedule/schedule_unscheduled_shelf.dart` |
| **INV-08** | **Timetable Presence (`slotCount > 0`):** "Timetable imported" status across Onboarding, Schedule, and Settings MUST derive strictly from persisted weekly schedule slots (`appState.slots.length > 0` / `slotCount > 0`), never from enrolled course counts alone. | `lib/ui/onboarding/onboarding_sources_step.dart`, `lib/ui/onboarding/onboarding_screen.dart` |
| **INV-09** | **Moodle Idempotency & Non-Blocking Coalesced Sync:** Sync runs execute asynchronously via `SyncNotifier` and `SyncWaveExecutor` under a single-flight coalescing queue without blocking navigation, onboarding, or settings. Repeated/overlapping Moodle, Gmail, and ICS syncs are idempotent (no duplicate assessments or phantom conflicts), support per-source cancellation on disconnect, and retain valid data calmly on `partialSuccess`. | `lib/state/sync_notifier.dart`, `lib/state/sync_wave_executor.dart`, `lib/connectors/moodle/` |
| **INV-10** | **URL/IME Input & Visible Inline Errors:** URL inputs (Moodle site URL, ICS feed URL, AI endpoint) declare `TextInputType.url` with clean keyboard submit/traversal actions. Validation, credential, and network errors render visibly inline (above mobile IME occlusion) in plain English with concrete recovery actions — never swallowed or buried behind raw stack traces. | `lib/ui/shared/moodle_credentials_fields.dart`, `lib/ui/settings/settings_ics_card.dart`, `lib/ui/settings/settings_ai_card.dart` |
| **INV-11** | **Android Release (R8) & Native Bridge Safety:** Kotlin `MethodChannel` bridges (`AndroidOcrBridge.kt`, `ShareIntentBridge.kt`, `WidgetBridge.kt`, `QuizRadarWidgetProvider.kt`) and bundled ML Kit Latin OCR (`com.google.mlkit:text-recognition` via `OfflineOcrService`) MUST remain intact in release/minified builds and surface honest, retryable fallback messages when OCR fails or extracts zero slots. | `lib/platform/offline_ocr.dart`, `android/app/src/main/kotlin/com/quizradar/app/`, `android/app/build.gradle.kts` |
| **INV-12** | **Local-First Secret Isolation:** Moodle tokens, Google OAuth credentials, and Gemini API keys live strictly in OS secure storage (`flutter_secure_storage`) — never in SQLite, `.qradar` backups, logs, crash strings, or widgets. Local `gemini.key` is never read, staged, or committed. | `lib/platform/secure_store.dart`, `lib/core/db/backup_restore_ops.dart` |
