# UC-08 — Announcement Resolution, Multi-Source Reconciliation & Conflicts (6 Atomic Use Cases)

> **Subsystem:** Intelligence, Provenance & Conflict Engine
> **Goals Served:** `G1`, `G2`, `G3`
> **Owned Modules:** `lib/core/parse/` (`announcement_parser.dart`, `date_time_extractor.dart`, `course_matcher.dart`, `assessment_classifier.dart`, `section_filter.dart`), `lib/core/reconcile/reconciliation_engine.dart`, `lib/core/plan/conflict_detector.dart`

---

## UC-08.1 — Parse & Resolve Announcements / Emails Against Timetable (`P0`)
- **Actors:** System (Primary — triggered by Moodle Forum Sync, Gmail Sync, or Pasted/Shared Text)
- **Preconditions:** Active `Semester` courses, aliases, `studentSection`, `weekAAnchorIso`, and `ScheduleSlot`s loaded.
- **Main Success Scenario:**
  1. **Course Matching (`course_matcher.dart`):** Resolves course via Moodle `courseId` (when known), instructor email, course code, aliases, or full subject name.
  2. **Section Filtering (`section_filter.dart`):** Detects section/group qualifiers (`Group A`, `Sec 2`, `Lab B`, `مجموعة أ`). If text explicitly targets a different section than `Course.studentSection`, suppresses creation of a false assessment (attaches diagnostic note only).
  3. **Intent & Type Classification (`assessment_classifier.dart`):** Classifies `Class Quiz`, `Online Quiz`, `Midterm Exam`, `Final Exam`, `Lab Assessment`, `Assignment`, `Reschedule/Extension`, `Cancellation`, or `Non-Assessment` (returns 0 items). Recognizes both English and common Arabic university terms (`كويز`, `امتحان`, `ميدتيرم`, `فاينل`, `شيت`, `تسليم`, `تأجيل`, `إلغاء`) and Eastern Arabic numerals (`٠–٩`), while avoiding false `Final Exam` classification on administrative `"Final Reminder"`, `"Final Project"`, or `"Final team list"` posts.
  4. **Date/Time/Room Resolution (`date_time_extractor.dart`):**
     - Explicit dates (including `"20th of Dec"` and date-contextual yearless `"Monday (14/12)"` while rejecting score fractions like `"10/10"`) resolved relative to message timestamp & active semester window (handling Dec→Jan rollover cleanly).
     - Relative dates (`"next Tuesday's lab"`, `"tomorrow's lecture"`, `"next week in our tutorial"`) cross-referenced against the course's matching `ScheduleSlot`s + `studentSection` + `WeekParity` anchor!
     - Populates mandatory `provenanceNote` (`INV-02`), e.g.: `"Resolved 'next Tuesday lab' against your Software Engineering Lab slot (Tue 14:00, Room B204)"`, with `confidence = inferred`.
     - If multiple slots match ambiguously, leaves `startTime` / `room` strictly `null` (`INV-01`) and records a clear warning rather than guessing.
  5. Extracts optional syllabus topics list (e.g., `"Covers Chapters 3–5 and UML diagrams"`) for Prep Checklist seeding.
- **Exception / Failure Paths:**
  - **E1 (Ambiguous numeric date like `04/05/2027`):** Applies configured locale date order (`DD/MM` default for Egypt/EU or `MM/DD`), documents interpretation in `provenanceNote`.
  - **E2 (No date mentioned at all — e.g., `"Quiz 3 will cover Chapter 6, date TBA"`):** Creates candidate with `dateIso = null`, `lifecycleState = undated` (renders `—`, never invents a date).
- **Verification:** `test/corpus/announcement_corpus_benchmark_test.dart` (20+ fixtures, ≥ 95% F1 & exact-field accuracy, 0% fabricated fields).

---

## UC-08.2 — Propose Single-Date Class Cancellation / Room Change from Announcement (`P1`)
- **Actors:** System (Proposal) → Student (Confirmation)
- **Trigger / Entry Points:** `UC-08.1` detects a class cancellation or temporary room move (e.g., `"Tomorrow's Algorithms lecture is cancelled"` or `"Thursday's lab moved to Room C105"`).
- **Main Success Scenario:**
  1. System resolves target `ScheduleSlot` and exact `dateIso` using message timestamp + timetable.
  2. Never mutates schedule silently; instead surfaces a 1-tap actionable suggestion card in Radar / Changes strip: `"Prof. Ahmed announced: Algorithms Lecture on Thu Mar 18 is cancelled — Apply to Schedule?"`
  3. Clicking **Apply** writes `ScheduleException` (`UC-03.6` / `UC-03.7`); clicking **Dismiss** hides the suggestion permanently.
- **Verification:** `test/corpus/announcement_cancellation_proposal_test.dart`.

---

## UC-08.3 — Auto-Reconcile Multi-Source Assessment Evidence (`P0`)
- **Actors:** System (Primary)
- **Trigger / Entry Points:** Any sync or import submitting an `AssessmentEvidence` record (Moodle, Gmail, ICS, Manual).
- **Main Success Scenario:**
  1. Searches active-semester assessments for the same `courseId` matching by:
     - Exact external ID (`moodleAssignId` / `moodleCmid` / `icsUid`), OR
     - Cross-source canonical match (`existing.source != incoming.source`, compatible type, sequence guard, normalized token similarity ≥ 0.70 without single-word generic false merges, and date proximity within ±14 days).
  2. **No match found:** Inserts new `Assessment` + initial `AssessmentEvidence`.
  3. **Match found & same-source authoritative update (no overridden disagreeing field and no other disagreeing source):**
     - Updates fields (`dateIso`, `startTime`, `endTime`, `room`, `cutoffIso`, `submissionStatus`, `gradingStatus`, `sourceUrl`, `sourceSnippet`) in place without creating a phantom conflict, clearing stale conflict flags when no multi-source disagreement remains.
  4. **Match found & sources agree (or one enriches `null` fields like `room`, `topics`, or `submissionStatus`):**
     - Appends/updates `AssessmentEvidence` under the existing `Assessment` using normalized comparison (`HH:mm`, trimmed dates, empty/`Room `-stripped rooms).
     - Fills missing `null` fields from the new evidence (updating `provenanceNote`) and updates synced submission/grading metadata.
     - Upgrades `confidence` to `corroborated` when ≥ 2 distinct sources agree!
  5. **Match found & distinct sources disagree (or incoming update is newer than a user `AssessmentOverride`) on `dateIso`, `startTime`, or `room`:**
     - Preserves **both** `AssessmentEvidence` rows (`is_conflicting = true`).
     - Respects `AssessmentOverride` (`INV-04`): never overwrites a user-edited field; if incoming evidence is *newer* than the user's override, still marks `conflicted` so the student sees the update!
     - Transitions `lifecycleState = conflicted`, `confidence = conflicted`, and emits a high-priority `ChangeEvent`.
  6. **Match found & assessment is `dismissed`:** Updates evidence silently in background without resurrecting the item to active Radar (`UC-04.8`).
  7. **Steady-state dirty-checked persistence (`SyncReconcileHelper` + `ReconciliationIndex`):** Batch sync uses an O(1) lookup & per-course bucket `ReconciliationIndex` and skips SQLite `upsertAssessments` / `upsertEvidence` writes when all semantic fields (excluding timestamps) are unchanged.
- **Verification:** `test/suites/corpus/reconciliation_corpus_suite.dart` (10+ multi-source scenarios, 100% pass gate) + `test/suites/core/reconcile_and_parse_perf_suite.dart` + `test/suites/core/core_perf_optimizations_suite.dart`.

---

## UC-08.4 — Resolve Conflicting Multi-Source Evidence Side-by-Side (`P0`)
- **Actors:** Student (Primary)
- **Trigger / Entry Points:** Radar Conflict Banner → **Resolve**, or Detail Inspector → **Conflict Detected** panel.
- **Preconditions:** Assessment has `lifecycleState == conflicted` and ≥ 2 conflicting `AssessmentEvidence` rows.
- **Main Success Scenario:**
  1. UI renders clean side-by-side (desktop) or stacked (mobile) **Evidence Cards**, each showing: Source icon & name (`Moodle Assignment` vs `Professor Email`), observed timestamp, extracted Date / Time / Room, and verbatim quoted snippet.
  2. Student selects one of 3 clear choices:
     - **Use [Source A]** (e.g., `Use Professor Email: Thu Mar 18 · 12:00`)
     - **Use [Source B]** (e.g., `Use Moodle: Tue Mar 16 · 10:00`)
     - **Enter Custom Value** (opens inline field editor)
  3. System writes winning values into `AssessmentOverride` (`INV-04`), clears `is_conflicting` on current evidence timestamps, restores `lifecycleState = scheduled`, updates `provenanceNote` (`"Resolved by you using Professor Email"`), and refreshes Reminders, Schedule, and Conflicts.
- **Verification:** `test/ui/conflict_resolution_ui_test.dart` + Desktop/Mobile goldens.

---

## UC-08.5 — Split Falsely Merged Assessment Evidence (`P1`)
- **Actors:** Student (Primary)
- **Trigger / Entry Points:** Detail Inspector → Provenance & Evidence section → Evidence row menu → **Split into separate item**.
- **Preconditions:** Assessment has ≥ 2 `AssessmentEvidence` rows.
- **Main Success Scenario:**
  1. Student taps **Split** on an evidence row that was mistakenly grouped (e.g., two different lab quizzes in the same week).
  2. System detaches that `AssessmentEvidence` into a brand-new standalone `Assessment`, records a `split_exclusions` pair so future syncs **never re-merge** those two external IDs, and recomputes both items cleanly.
- **Verification:** `test/core/reconciliation_split_test.dart`.

---

## UC-08.6 — Detect & Inspect N-Way 48h Crunches & Class-vs-Assessment Collisions (`P0`)
- **Actors:** System (Detection) & Student (Inspection)
- **Trigger / Entry Points:** Any assessment, slot, or schedule exception change.
- **Main Success Scenario:**
  1. **N-Way 48h Assessment Crunch:** Builds connected clusters of all upcoming non-dismissed, non-submitted dated assessments within 48 hours of each other (catching 3-exam / 4-exam crunch weeks, not just adjacent pairs).
  2. **Class-vs-Assessment Time Collision:** For every upcoming timed seated assessment (`dateIso != null && startTime != null`, excluding online `AssessmentType.assignment` submission deadlines and flexible multi-hour online quiz open windows), checks active `ScheduleSlot`s on that exact date (applying `WeekParity` + `ScheduleException`s):
     - Ignores overlaps with the assessment's **own** course slot (resolved via `schedule.findCourse(...)` so Moodle IDs and timetable aliases match cleanly).
     - Flags any overlap with a **different** course's non-cancelled class slot (`"Software Engineering Quiz (Tue 10:00) overlaps Databases Lab (Tue 09:30–11:30)"`).
  3. Surfaces concise conflict alerts in Radar (counting only active, upcoming/undated, non-dismissed, non-submitted conflicts consistently across Radar and Shell) and highlights colliding blocks on Schedule with 1-tap navigation to both items.
- **Exception / Failure Paths:**
  - **E1 (Undated or timeless assessment):** Never falsely flagged for class-time collision (`INV-01`).
  - **E2 (Overlapping class cancelled via `UC-03.6`):** Collision clears automatically.
- **Verification:** `test/suites/core/conflict_detector_suite.dart` + `test/suites/core/core_perf_optimizations_suite.dart` (pre-indexed O(N) collision & crunch detection via `iso_date_fast.dart` and `ScheduleData.findCourse` `Expando` lookup).
