# UC-01 — Onboarding & Semester Lifecycle (7 Atomic Use Cases)

> **Subsystem:** Onboarding & Term Management
> **Goals Served:** `G1`, `G2`, `G5`
> **Owned Modules:** `lib/ui/onboarding/`, `lib/state/semester_notifier.dart`, `lib/core/db/schema_v2.dart`

---

## UC-01.1 — Complete First-Run Guided Setup (`P0`)
- **Actors:** Student (Primary)
- **Trigger / Entry Points:** Fresh app launch where `kv['onboardingDone'] != 'true'` and no legacy v6 database data exists.
- **Preconditions:** SQLite v2 initialized cleanly; theme defaults to `Obsidian Night`.
- **Inputs & Validation:**
  - `semesterName`: required, 1–60 chars, trimmed (default suggestion: current season + year, e.g., `Spring 2027`).
  - `startDateIso`, `endDateIso`: optional ISO dates; if both set, `endDateIso > startDateIso`.
  - `weekAAnchorIso`: optional ISO date; defaults to `startDateIso` if provided.
  - `themeMode`: one of `Solar Dawn`, `Obsidian Night`, `Pitch Black`.
- **Main Success Scenario:**
  1. System displays Step 1 (**Welcome & Active Term**): Student sets term name, optional dates, and previews/selects theme live.
  2. Student clicks **Continue** → System creates active `Semester` row (`is_active = 1`) and persists `themeMode`.
  3. System displays Step 2 (**Choose Starting Source**): 4 clear equal options — **Connect Moodle** (`UC-05.1`), **Connect Gmail** (`UC-06.1`), **Import Timetable Image / ICS** (`UC-07.1` / `UC-06.4`), or **Start Manually (Offline)**. The Timetable option reflects imported weekly class slots (`slotCount > 0`) rather than raw Moodle-synced course count.
  4. Authenticating a network source validates credentials and persists tokens, then starts its first baseline sync (`isBaseline = true`, `INV-06`) **non-blockingly in the background** so the student can immediately connect another source, import a timetable, or continue to Step 3 without waiting. Only the actively authenticating control is disabled during sign-in; each source tile renders honest live syncing/queued/synced/warning status. A `partialSuccess` run that already imported courses or assessments displays the synced counts with a calm note pointer (`Minor server note in Settings.`) instead of hiding progress behind a failure warning; only real failures (`failedTransient`, `authExpired`) or empty partial syncs show the retry-in-Settings warning.
  5. System displays Step 3 (**Ready**): honest summary of connected sources & imported item counts (or `"Local manual mode"`), plus a calm inline background-sync progress note if initial sync is still running while keeping **Open Radar** immediately enabled.
  6. Student clicks **Open Radar** → System sets `kv['onboardingDone'] = 'true'` and navigates to Radar (`UC-04.1`). Connecting a source or importing a timetable during onboarding does **not** prematurely finalize `onboardingDone`.
- **Alternative Flows:**
  - **A1 (Skip setup on Step 1):** Student clicks **Skip for now** → System creates default active `Semester` (`Current Term`), sets `onboardingDone = true`, opens Radar empty state.
- **Exception / Failure Paths:**
  - **E1 (Offline during Step 2):** Network source buttons display inline `"Offline — you can connect anytime in Settings"`; manual/local ICS/offline OCR remain fully usable.
  - **E2 (App closed mid-onboarding after Step 1):** Next launch resumes cleanly at Step 2 without duplicating the created `Semester`.
  - **E3 (Invalid credentials or sign-in failure on Step 2):** Moodle validation and sign-in errors render inline at the top of the Moodle sign-in card (and Gmail errors directly beneath the Gmail tile) in plain language with zero technical exception prefixes, highlighting affected inputs and clearing automatically when edited.
- **Postconditions & Invariants:** Exactly 1 active `Semester` exists; `onboardingDone = true`; 0 login walls; 0 fabricated dates (`INV-01`).
- **Verification:** `test/ui/onboarding_flow_test.dart` + Desktop/Mobile golden screenshots.

---

## UC-01.2 — Silent Upgrade from QuizRadar `v6.0.0` Database (`P0`)
- **Actors:** System (Primary), Student (Observer)
- **Trigger / Entry Points:** App opens an existing SQLite database with `user_version == 1`.
- **Preconditions:** Existing `quizradar_v6.db` on disk with v1 tables (`courses`, `slots`, `assessments`, `grade_items`, `forum_posts`, `change_events`, `completed_topics`, `custom_events`, `kv`).
- **Main Success Scenario:**
  1. Before running DDL, System copies database file to `quizradar_v6.bak.db` as a safety snapshot.
  2. Inside a single SQLite transaction, `schema_v2.dart` creates v2 tables (`semesters`, `schedule_exceptions`, `assessment_evidence`, `assessment_overrides`, `checklist_items`, `sync_runs`) and all indexes.
  3. System creates `Semester(id: 'sem_default', name: kv['semester'] ?? 'Current Semester', isActive: true)` and attaches all existing v1 courses and assessments to `sem_default`.
  4. System backfills 1 `AssessmentEvidence` row per v1 assessment preserving `source`, `sourceUrl`, and `sourceSnippet`.
  5. System migrates every `completed_topics` key into `checklist_items` so zero user checkmarks are lost.
  6. System commits transaction (`user_version = 2`), preserves `onboardingDone = true`, lands directly on Radar, and shows a single dismissible banner: `"Upgraded to QuizRadar 7 — your local courses and schedule are intact."`
- **Exception / Failure Paths:**
  - **E1 (Migration SQL error / disk full):** SQLite rolls back transaction cleanly; original DB untouched; error dialog offers path to backup file and retry without wiping data.
- **Postconditions & Invariants:** 100% row preservation across all v6 tables; zero token loss in `SecureStore`.
- **Verification:** `test/core/migration_v1_to_v2_test.dart` against frozen `test/fixtures/db/v6_baseline.db`.

---

## UC-01.3 — Create New Semester (`P0`)
- **Actors:** Student (Primary)
- **Trigger / Entry Points:** Settings → Semesters → **+ New Semester**, or Desktop sidebar Semester dropdown → **New Semester**.
- **Inputs & Validation:**
  - `name`: required, 1–60 chars, must not duplicate an existing non-archived semester name (case-insensitive).
  - `startDateIso`, `endDateIso`: optional; if both provided, `endDateIso > startDateIso`.
  - `weekAAnchorIso`: optional ISO date.
  - `setActiveNow`: boolean (default `true`).
  - `copyCoursesFromPrevious`: boolean (default `false`; if `true`, copies course shells only — never grades/assessments/slots unless explicitly checked).
- **Main Success Scenario:**
  1. Student fills form and taps **Create Semester**.
  2. System generates UUID `sem_<id>`, inserts row into `semesters`.
  3. If `setActiveNow == true`, System atomically flips previous active semester `is_active = 0` and new semester `is_active = 1`.
  4. Radar, Schedule, Courses, Tray, and Android Widget immediately scope to the new active semester.
- **Exception / Failure Paths:**
  - **E1 (Duplicate name or `endDateIso <= startDateIso`):** Inline field validation error prevents save.
- **Postconditions & Invariants:** Exactly 1 semester has `is_active = 1`.
- **Verification:** `test/core/semester_crud_test.dart`.

---

## UC-01.4 — Edit Semester Metadata & Week-A Parity Anchor (`P0`)
- **Actors:** Student (Primary)
- **Trigger / Entry Points:** Settings → Semesters → tap Edit on any non-archived semester, or Schedule header Week-Parity chip → **Set Week A Start**.
- **Inputs & Validation:** Same validation rules as `UC-01.3`.
- **Main Success Scenario:**
  1. Student edits `name`, `startDateIso`, `endDateIso`, or picks any calendar date falling in **Week A** (`weekAAnchorIso`).
  2. Preview line immediately shows: `"This week is Week A"` (or `Week B`) computed via `floor((mondayOf(today) - mondayOf(anchor)) / 7) % 2`.
  3. Student taps **Save** → System updates `semesters` row and recalculates active Schedule Week A/B filtering and relative-date announcement resolution immediately.
- **Alternative Flows:**
  - **A1 (Clear `weekAAnchorIso`):** System clears anchor and falls back to ISO week parity with an explicit subtle indicator (`"ISO week parity"`).
- **Postconditions & Invariants:** Week parity calculation is deterministic across year rollovers and DST transitions.
- **Verification:** `test/core/semester_parity_test.dart`.

---

## UC-01.5 — Switch Active Semester (`P0`)
- **Actors:** Student (Primary)
- **Trigger / Entry Points:** Desktop sidebar Semester selector, Mobile Settings → Semesters, or `Ctrl+K` Command Palette (`Switch semester`).
- **Preconditions:** ≥ 2 non-archived semesters exist (or Student opens an archived semester in read-only inspect mode).
- **Main Success Scenario:**
  1. Student selects target semester.
  2. System updates `is_active` atomically in SQLite and reloads `CoursesNotifier`, `RadarNotifier`, `ScheduleNotifier`, Tray tooltip, and Android Widget snapshot.
  3. Sync connectors now attach newly synced active items to the newly active semester.
- **Alternative Flows:**
  - **A1 (Viewing an Archived Semester):** Opens with a persistent top bar `"Viewing archived term: Fall 2026 (Read-Only) — Return to active term"`; editing/syncing disabled until unarchived.
- **Postconditions & Invariants:** Data from different semesters never leaks or cross-contaminates Radar or Schedule.
- **Verification:** `test/state/semester_switch_isolation_test.dart`.

---

## UC-01.6 — Archive or Unarchive a Completed Semester (`P1`)
- **Actors:** Student (Primary)
- **Trigger / Entry Points:** Settings → Semesters → **Archive** (or **Unarchive** on an archived term).
- **Main Success Scenario:**
  1. Student clicks **Archive** on a semester.
  2. System shows exact impact summary (`"Archive Fall 2026? 6 courses and 24 assessments will become read-only and all pending reminders for this term will be cancelled."`).
  3. On confirmation, System sets `is_archived = 1`, transitions its non-dismissed assessments to `Archived`, cancels all scheduled OS notifications for its assessments, and (if it was active) prompts Student to select or create the next active semester.
  4. **Unarchive** restores `is_archived = 0` and restores assessments to their pre-archive state (`Scheduled` / `Graded`).
- **Postconditions & Invariants:** Zero phantom notifications fire for archived semesters.
- **Verification:** `test/core/semester_archive_test.dart`.

---

## UC-01.7 — Delete Semester Permanently (`P1`)
- **Actors:** Student (Primary)
- **Trigger / Entry Points:** Settings → Semesters → **Delete** (destructive action).
- **Main Success Scenario:**
  1. System calculates and displays exact cascade counts: `"Delete Spring 2026? This permanently removes 5 courses, 14 schedule slots, 22 assessments, 31 grades, and 18 forum posts from this device."`
  2. Student confirms explicitly (requiring checkbox/typed confirmation if assessment count > 0).
  3. Inside one SQLite transaction, System deletes all child rows (`schedule_exceptions`, `slots`, `assessment_evidence`, `assessment_overrides`, `checklist_items`, `assessments`, `grade_items`, `forum_posts`, `change_events`, `courses`, `semesters`) and cancels related OS reminders.
  4. If the deleted semester was the last remaining semester, System automatically creates a fresh empty active `Semester` so the app never enters an invalid 0-semester state.
- **Exception / Failure Paths:**
  - **E1 (Sync running during delete):** System awaits or cancels active sync cleanly before starting delete transaction so sync cannot write orphan rows.
- **Postconditions & Invariants:** Zero orphan rows left in SQLite; at least 1 active semester always exists.
- **Verification:** `test/core/semester_delete_cascade_test.dart`.
