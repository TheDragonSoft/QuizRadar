# UC-04 — Assessments, Radar Briefing & Detail Inspector (10 Atomic Use Cases)

> **Subsystem:** Academic Radar & Assessment Management
> **Goals Served:** `G1`, `G2`, `G5`
> **Owned Modules:** `lib/ui/radar/`, `lib/ui/detail/`, `lib/state/radar_notifier.dart`, `lib/core/db/assessment_dao.dart`, `lib/core/plan/planner.dart`

---

## UC-04.1 — View Daily Radar Briefing & Empty States (`P0`)
- **Actors:** Student (Primary)
- **Trigger / Entry Points:** App launch (post-onboarding), Radar tab, or `Ctrl+1`.
- **Main Success Scenario:**
  1. **Briefing Header:** Computes calm daily summary scoped to active `Semester`:
     - Remaining classes today (accounting for `WeekParity` + `ScheduleException`s) and exact **Next Class** (`Full Subject Name · 14:00 · Room B204` or `—`).
     - Count of non-dismissed, non-submitted assessments due within 48h (or `"Clear sky for the next 48 hours"`).
     - Active conflict banner **only** when `conflictedCount > 0` or `collisionCount > 0`.
     - Honest sync status chip (`"Synced 6m ago"`, `"Syncing..."`, `"Offline — local data"`, or clickable `"Moodle session expired"`).
  2. **Master-Detail Adaptive Layout:**
     - Desktop `> 1024px`: 2-pane workspace (Radar list left, live Detail Inspector right); `↑`/`↓` keyboard arrows move selection smoothly.
     - Mobile `< 600px`: single-column list; tapping opens Detail screen; swipe gestures offer **Mark Done** / **Dismiss** with Undo snackbar.
  3. **Subject-First Card Grammar:** Leads with Full Subject Name (`INV-05`) + subject color bar, Assessment title, Type chip, countdown (`2d`, `Today`, `—`), time/room (`—` when unknown), confidence badge (shown for `inferred` / `conflicted` / `corroborated`), and submission status.
- **Alternative Flows:**
  - **A1 (Zero assessments & zero sources connected):** Renders calm empty state with direct actions: **Connect Moodle**, **Import Timetable**, **+ Add Assessment**.
  - **A2 (All upcoming items completed/submitted):** Renders `"All caught up"` state with quick toggle to inspect Past/Completed items.
- **Verification:** `test/ui/radar_screen_test.dart` + Desktop/Mobile goldens (`Solar Dawn`, `Obsidian Night`).

---

## UC-04.2 — Filter, Search & Sort Radar Assessments (`P0`)
- **Actors:** Student (Primary)
- **Trigger / Entry Points:** Radar filter bar chips, Course dropdown, inline search input, or `Ctrl+F`.
- **Main Success Scenario:**
  1. Student combines any of:
     - **Time bucket:** `All Upcoming` (default), `Next 48h`, `This Week`, `Date TBA`, `Past & Graded`, `Dismissed`.
     - **Course filter:** `All Courses` or specific Course (full subject name).
     - **Type filter:** `Quizzes`, `Exams`, `Labs`, `Assignments`, `Conflicts Only`.
     - **Keyword search:** instant local match across course name, course code/aliases, title, room, topics, and personal notes.
  2. Default ordering (`sortForRadar`): Conflicted & Pinned surfaced first → upcoming by soonest date then composite `priorityScore` → undated (`dateIso == null`) grouped under **Date TBA** → past items most-recent first.
  3. When filters return 0 matches, shows `"No assessments match these filters"` + 1-tap **Reset filters** button (distinct from truly empty semester).
- **Verification:** `test/ui/radar_filters_and_sort_test.dart`, `test/core/planner_sort_test.dart`.

---

## UC-04.3 — Add Manual Assessment (`P0`)
- **Actors:** Student (Primary)
- **Trigger / Entry Points:** Radar **+ Add Assessment**, Course Detail **+ Add Assessment**, `Ctrl+N`, or Command Palette.
- **Inputs & Validation:**
  - `courseId`: optional (recommended; picker of active-semester courses + inline **+ New Course** `UC-02.1`).
  - `title`: **required**, 2–120 chars, trimmed.
  - `type`: required (`Class Quiz`, `Online Quiz`, `Midterm Exam`, `Final Exam`, `Lab Assessment`, `Assignment`).
  - `dateIso`: optional ISO date (`null` permitted → lifecycle `Undated`, renders `—`).
  - `startTime`, `endTime`: optional `"HH:MM"`; if both set, `endTime > startTime`; if `startTime` set without `dateIso`, prompts to pick a date first.
  - `room`, `group`, `instructor`: optional strings (`""` → `null`).
  - `weightPercent`: optional `0`–`100`.
  - `topics`: optional list of prep checklist strings.
  - `notes`: optional personal notes.
- **Main Success Scenario:**
  1. Student fills form and taps **Save**.
  2. System creates `Assessment(source: manual, confidence: manual, lifecycleState: dateIso != null ? scheduled : undated)` + initial `AssessmentEvidence(source: manual)` + optional `checklist_items`.
  3. Re-runs `ConflictDetector` (`UC-08.6`), schedules reminders (`UC-09.3`), refreshes Schedule overlay, Tray tooltip, and Android Widget.
- **Verification:** `test/core/manual_assessment_crud_test.dart`, `test/ui/assessment_form_test.dart`.

---

## UC-04.4 — Edit Any Assessment (Field-Level User Override) (`P0`)
- **Actors:** Student (Primary)
- **Trigger / Entry Points:** Detail Inspector → **Edit**, or Radar card context menu → **Edit**.
- **Preconditions:** Target assessment exists (manual OR synced from Moodle/Gmail/ICS).
- **Main Success Scenario:**
  1. Opens Assessment Editor pre-filled with current effective values.
  2. For a **manual** assessment: updates `assessments` row directly.
  3. For a **synced** assessment (Moodle/Gmail/ICS): computes exact changed fields (e.g., `room`, `dateIso`, `startTime`, `title`, `type`, `weightPercent`) and writes them into `assessment_overrides(overridden_fields_json, updated_at_iso)` while leaving original `assessment_evidence` untouched (`INV-04`).
  4. Detail Inspector displays a subtle honest badge: `"Edited by you"` next to overridden fields.
  5. Reschedules OS reminders and recalculates conflicts immediately.
- **Postconditions & Invariants:** Future syncs **never** overwrite overridden fields; if a newer remote change conflicts with an overridden date/time, it creates a visible conflict (`UC-08.4`) instead of silently overwriting.
- **Verification:** `test/core/assessment_override_and_dismiss_test.dart`.

---

## UC-04.5 — Reset User Overrides Back to Source Truth (`P1`)
- **Actors:** Student (Primary)
- **Trigger / Entry Points:** Detail Inspector → `"Edited by you"` chip → **Reset to source**.
- **Preconditions:** `assessment_overrides` row exists with ≥ 1 overridden field.
- **Main Success Scenario:**
  1. Student taps **Reset to source** (preview shows which fields revert, e.g., `Room: Hall C → B204`).
  2. System clears overridden field keys (preserving personal `user_notes` unless Student chooses to clear notes too) and recomputes the assessment from its winning `AssessmentEvidence`.
  3. Re-runs reminders and conflict checks.
- **Verification:** `test/core/assessment_override_and_dismiss_test.dart`.

---

## UC-04.6 — Mark Assessment Submitted / Completed (with Undo) (`P0`)
- **Actors:** Student (Primary)
- **Trigger / Entry Points:** Detail Inspector → **Mark Done**, Radar mobile swipe-right, or desktop card quick-check action.
- **Main Success Scenario:**
  1. Student triggers **Mark Done**.
  2. System transitions `lifecycleState = submitted` (and records local completion override so Moodle `notSubmitted` lag doesn't uncheck it immediately).
  3. Cancels any pending OS exam/deadline reminders for this assessment (`UC-09.3`) and recalculates 48h conflicts.
  4. Displays 5-second **Undo** snackbar (restores prior state & reminders if tapped).
- **Alternative Flows:**
  - **A1 (Mark Not Done again):** Student toggles back to active → transitions to `Scheduled` (or `Undated`) and reschedules reminders if still in the future.
- **Verification:** `test/core/assessment_completion_and_reminder_cancel_test.dart`.

---

## UC-04.7 — Pin or Unpin Assessment to Radar Focus (`P1`)
- **Actors:** Student (Primary)
- **Trigger / Entry Points:** Detail Inspector → **Pin**, or card context menu → **Pin**.
- **Main Success Scenario:**
  1. Toggles `is_pinned` in SQLite.
  2. Pinned items appear in a calm **Pinned** cluster at the top of Radar with a Solar Gold pin marker until unpinned, submitted, or dismissed.
- **Verification:** `test/core/planner_sort_test.dart`.

---

## UC-04.8 — Dismiss False Positive & Restore from Dismissed (`P0`)
- **Actors:** Student (Primary)
- **Trigger / Entry Points:** Detail Inspector → **Dismiss** (or Delete for manual items), or Radar swipe-left.
- **Main Success Scenario:**
  1. **For synced items (Moodle/Gmail/ICS):** Transitions `lifecycleState = dismissed` and persists dismissal override — **never deletes the external ID mapping**, so future syncs **cannot resurrect** the dismissed false positive! Cancels pending reminders and removes from conflicts/widget.
  2. **For manual items:** Offers **Delete permanently** (with confirmation) OR **Dismiss**.
  3. Shows 5-second **Undo** snackbar.
  4. **Restore:** Student switches Radar filter to **Dismissed**, taps **Restore** → returns item to `Scheduled` / `Undated` and reschedules reminders if upcoming.
- **Postconditions & Invariants:** Syncing 10 times after dismissing a Moodle practice quiz or false-positive email produces 0 resurrections.
- **Verification:** `test/core/assessment_override_and_dismiss_test.dart`.

---

## UC-04.9 — Manage Assessment Prep Checklist & Personal Study Notes (`P0`)
- **Actors:** Student (Primary)
- **Trigger / Entry Points:** Detail Inspector → **Prep Checklist** & **Notes** sections.
- **Main Success Scenario:**
  1. Displays synced syllabus/announcement topics alongside student-added checklist items using content-addressed keys (`topicKeyFor`) so re-syncing/reordering topics **never corrupts checkmarks**.
  2. Student can:
     - Check / uncheck any topic (persists immediately to `checklist_items`).
     - Add custom prep item (`+ Add item`, 1–140 chars).
     - Edit or delete a custom prep item.
     - Write/edit personal study notes (debounced auto-save to `assessment_overrides.user_notes`).
  3. Readiness bar displays honest fraction (`"3 / 5 checked"`).
- **Exception / Failure Paths:**
  - **E1 (0 checklist items exist):** Displays `"No prep items yet"` + `+ Add item` input — **never** displays a misleading `"100% ready"` badge (`INV-01`).
- **Verification:** `test/ui/detail_inspector_test.dart`, `test/core/checklist_persistence_test.dart`.

---

## UC-04.10 — Open Original Source Link (Moodle / Gmail / ICS) (`P1`)
- **Actors:** Student (Primary)
- **Trigger / Entry Points:** Detail Inspector → **Open in Moodle** / **Open Email** button, or Provenance Evidence card link.
- **Preconditions:** Evidence record contains a valid `http://` or `https://` `sourceUrl`.
- **Main Success Scenario:**
  1. Validates URL scheme strictly (`https://` or `http://` only — blocks `javascript:`, `file:`, arbitrary intents).
  2. Launches external browser via `url_launcher` (`LaunchMode.externalApplication`).
- **Exception / Failure Paths:**
  - **E1 (No browser available or launch fails):** Copies URL to clipboard and shows toast `"Couldn't open browser — link copied to clipboard."`
- **Verification:** `test/platform/url_launch_security_test.dart`.
