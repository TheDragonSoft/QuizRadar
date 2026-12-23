# UC-02 — Courses, Aliases, Attendance & Grades (10 Atomic Use Cases)

> **Subsystem:** Course Management & Academic Standing
> **Goals Served:** `G1`, `G2`, `G3`, `G5`
> **Owned Modules:** `lib/ui/courses/`, `lib/state/courses_notifier.dart`, `lib/core/db/course_dao.dart`, `lib/core/plan/planner.dart`

---

## UC-02.1 — Add Course Manually (`P0`)
- **Actors:** Student (Primary)
- **Trigger / Entry Points:** Courses screen → **+ Add Course**, Schedule Slot Editor → **+ New Course**, Manual Assessment form → **+ New Course**, or `Ctrl+K` (`Add course`).
- **Preconditions:** Active `Semester` exists.
- **Inputs & Validation:**
  - `name` (Full Subject Name): **required**, 2–100 chars, trimmed (e.g., `Software Engineering`). Primary display label (`INV-05`).
  - `id` / `courseCode`: optional short code (e.g., `CS312`); if omitted, auto-generates clean slug `course_<uuid8>`. Must not collide (case-insensitive normalized) with another course in the same semester.
  - `aliases`: optional comma/chip list of alternative codes/nicknames (e.g., `SE`, `CS-312`, `SWE`).
  - `studentSection`: optional string (e.g., `Group B`, `Lab 02`, `Sec 3`).
  - `colorHex`: selected from 10 curated WCAG-AA Celestial Observatory accents (auto-picks next unused color in active semester by default).
  - `credits`: optional numeric `0.5`–`12.0`.
  - `instructorName`: optional string, ≤ 80 chars.
  - `instructorEmail`: optional valid email format (used automatically by Gmail academic filter `UC-06.3`).
- **Main Success Scenario:**
  1. Student enters full subject name and any optional metadata, then clicks **Add Course**.
  2. System validates inputs and checks normalized `id`/aliases against existing courses in the active semester.
  3. System inserts row into `courses` linked to `activeSemester.id` and updates `CoursesNotifier`.
  4. Course appears immediately in Courses Hub, Schedule course picker, Radar filters, and Gmail academic filter list.
- **Exception / Failure Paths:**
  - **E1 (Duplicate course code or alias matches existing course):** System warns inline: `"CS312 already belongs to 'Software Engineering'. Edit that course instead or use a distinct code."`
  - **E2 (Invalid instructor email format):** Inline validation blocks save until corrected or cleared.
- **Postconditions & Invariants:** Full subject name stored and displayed first (`INV-05`); unknown optional fields stay `null` and render as `—` (`INV-01`).
- **Verification:** `test/core/course_crud_test.dart`, `test/ui/course_editor_sheet_test.dart`.

---

## UC-02.2 — Edit Course Details, Aliases & Student Section (`P0`)
- **Actors:** Student (Primary)
- **Trigger / Entry Points:** Courses screen card menu → **Edit**, or Course Detail → **Edit Course**.
- **Inputs & Validation:** Same rules as `UC-02.1` (`moodleId` preserved read-only unless unlinked via `UC-02.6`).
- **Main Success Scenario:**
  1. Student modifies full subject name, aliases, `studentSection`, credits, instructor name/email, or color and clicks **Save**.
  2. System updates `courses` row in SQLite.
  3. All Assessments, Schedule Slots, Change Events, and Android Widget entries referencing `courseId` reflect the updated `name` and `colorHex` immediately.
  4. If `aliases` or `studentSection` changed, System offers a non-blocking banner: `"Re-check unlinked announcements against updated aliases?"`
- **Alternative Flows:**
  - **A1 (Student overrides Moodle-imported messy title):** Marks `nameOverridden = true` so subsequent Moodle syncs (`UC-05.4`) **never overwrite** the student's clean subject name (`INV-04`).
- **Postconditions & Invariants:** Editing metadata never breaks foreign keys or loses linked slots/grades/assessments.
- **Verification:** `test/core/course_edit_and_override_test.dart`.

---

## UC-02.3 — Delete Course Safely (with Cascade Preview & Sync Suppression) (`P0`)
- **Actors:** Student (Primary)
- **Trigger / Entry Points:** Courses screen card menu → **Delete Course**, or Course Detail → Danger Zone → **Delete Course**.
- **Preconditions:** Target course exists in active semester.
- **Main Success Scenario:**
  1. System queries exact dependent counts and opens a clear confirmation dialog:
     - `"Delete Software Engineering (CS312)?"`
     - Exact breakdown: `"This will remove 3 weekly slots, 2 schedule exceptions, 5 assessments, 8 grade items, and 4 forum posts."`
     - If `moodleId != null`: shows checkbox **Ignore this Moodle course during future syncs** (checked by default so the next sync doesn't immediately resurrect the deleted course!).
  2. Student confirms **Delete**.
  3. Inside a single atomic SQLite transaction, System deletes dependent `schedule_exceptions`, `slots`, `assessment_evidence`, `assessment_overrides`, `checklist_items`, `assessments`, `grade_items`, `forum_posts`, `change_events`, and the `courses` row; if suppression checked, stores `moodleId` in `ignored_moodle_courses`.
  4. System cancels all scheduled OS notifications for the deleted assessments and refreshes Tray & Android Widget.
  5. System navigates back to Courses list (if triggered from Course Detail) with confirmation toast.
- **Alternative Flows:**
  - **A1 (Student cancels dialog):** Zero database modifications.
  - **A2 (Re-enabling an ignored Moodle course later):** Settings → Moodle → **Ignored Courses** lets Student restore it with 1 tap.
- **Exception / Failure Paths:**
  - **E1 (Background sync currently running):** Waits for sync mutex lock before deleting so sync cannot re-insert partial records mid-delete.
- **Postconditions & Invariants:** Zero orphaned slots, assessments, or notifications remain in SQLite.
- **Verification:** `test/core/course_delete_cascade_test.dart`.

---

## UC-02.4 — Merge Duplicate Courses (`P0`)
- **Actors:** Student (Primary)
- **Trigger / Entry Points:** Courses screen menu → **Merge with another course**, OR automatic duplicate hint when Moodle sync imports a course whose name resembles an OCR-imported local course.
- **Preconditions:** ≥ 2 courses exist in the active semester.
- **Main Success Scenario:**
  1. Student selects **Keep (Primary Course)** and **Merge & Remove (Duplicate Course)**.
  2. System displays a dry-run merge preview: combined aliases, retained `moodleId`, retained `studentSection`, total slots (highlighting any exact duplicate slots to deduplicate), assessments, grades, and forum posts.
  3. Student clicks **Merge Courses**.
  4. Inside one atomic SQLite transaction:
     - Combines `aliases` (plus the absorbed course's `id` and `name` if distinct).
     - Preserves non-null `moodleId`, `instructorName`, `instructorEmail`, `credits` from either record (Primary wins on conflict).
     - Re-points all `slots` (deduplicating identical day/time/room slots), `assessments`, `grade_items`, `forum_posts`, and `change_events` to `primary.id`.
     - Deletes the absorbed course row.
  5. Re-runs `ReconciliationEngine` (`UC-08.3`) across the merged course's assessments so any overlapping Moodle + OCR/Gmail assessments collapse cleanly.
- **Postconditions & Invariants:** Zero lost grades, slots, overrides, or checklist checkmarks.
- **Verification:** `test/core/course_matching_and_merge_test.dart`.

---

## UC-02.5 — Customize Course Color & Subject Display Name (`P1`)
- **Actors:** Student (Primary)
- **Trigger / Entry Points:** Tapping the color swatch on a Course card or inside Course Editor.
- **Main Success Scenario:**
  1. Student sees the 10 curated Celestial Observatory subject accents (each showing live preview on current theme).
  2. Selecting a swatch persists `colorHex` immediately and updates Radar cards, Schedule tiles, Course Hub, and Android Widget accent bars without requiring a separate save modal.
- **Postconditions & Invariants:** Every curated swatch guarantees ≥ 4.5:1 WCAG AA legibility in `Solar Dawn`, `Obsidian Night`, and `Pitch Black`.
- **Verification:** `test/theme/subject_color_contrast_test.dart`.

---

## UC-02.6 — Link or Unlink a Local Course to Moodle (`P1`)
- **Actors:** Student (Primary)
- **Trigger / Entry Points:** Course Detail → **Link to Moodle Course** (or **Unlink Moodle**).
- **Main Success Scenario:**
  1. **Link:** Displays list of enrolled Moodle courses not yet linked; Student selects one → attaches `moodleId`, triggers single-course sync to pull assignments/grades/forums into this course.
  2. **Unlink:** Clears `moodleId` while keeping all existing local slots, manual assessments, and historical grades intact.
- **Postconditions & Invariants:** Linking never overwrites student's customized subject name (`INV-04`).
- **Verification:** `test/connectors/course_moodle_link_test.dart`.

---

## UC-02.7 — View Course Hub, Weekly Slots & Course Announcements (`P0`)
- **Actors:** Student (Primary)
- **Trigger / Entry Points:** Selecting Courses tab → tapping any Course card, or tapping course chip on any Radar card / Schedule tile.
- **Main Success Scenario:**
  1. Courses Hub lists all active-semester courses leading with **Full Subject Name**, color accent, code + section subtitle (`CS312 · Group B`), upcoming assessment count, and honest attendance pill (`86.5%` or `—`).
  2. Course Detail displays 4 clean tabs:
     - **Overview:** Weekly schedule slots for this course (with quick Edit/Add Slot), next upcoming assessment, instructor name + clickable `mailto:` email (or `—`), aliases & section.
     - **Assessments:** Upcoming & past assessments scoped to this course + `+ Add Assessment` pre-filled with this course.
     - **Grades & Attendance:** Full gradebook (`UC-02.8`) + What-If Calculator (`UC-02.10`).
     - **Announcements:** Chronological list of synced Moodle forum posts & matched professor emails for this course with instant keyword search.
- **Exception / Failure Paths:**
  - **E1 (Course has 0 grades / 0 announcements):** Renders calm, honest empty state (`"No grades posted yet"`, `"No announcements synced for this course"`) — zero fake charts or placeholder 0% bars.
- **Verification:** `test/ui/courses_and_detail_test.dart` + Desktop/Mobile goldens.

---

## UC-02.8 — Inspect Gradebook, TA Feedback & Attendance Threshold Alert (`P0`)
- **Actors:** Student (Primary)
- **Trigger / Entry Points:** Course Detail → **Grades** tab.
- **Main Success Scenario:**
  1. Separates **Attendance** items cleanly from **Graded Coursework** so attendance never distorts coursework averages.
  2. For each attendance item: displays percentage (`88.0%`), raw fraction if available (`22 / 25`), and compares against the course's attendance warning target (default `75%`, configurable in `UC-02.9`). If below target, displays a calm amber attention chip (`"72.0% — below 75% target"`).
  3. For each coursework item: displays name, raw/max score (`17 / 20`), percentage (`85.0%`), weight (if known, else `—`), and expandable TA/instructor feedback text (HTML stripped cleanly).
  4. Summary row shows weighted earned total **only** when weights are known; otherwise clearly labels `"Unweighted average (weights not set)"` (`INV-01`).
- **Exception / Failure Paths:**
  - **E1 (Item ungraded / `rawScore == null`):** Renders `—` (never `0 / 20` or `0%`!).
- **Verification:** `test/ui/course_grades_tab_test.dart`.

---

## UC-02.9 — Configure Course Syllabus Grading Weights & Attendance Target (`P1`)
- **Actors:** Student (Primary)
- **Trigger / Entry Points:** Course Detail → Grades tab → **Edit Syllabus Weights & Target**.
- **Inputs & Validation:**
  - `attendanceTargetPercent`: numeric `0`–`100` (default `75`).
  - Weight rows: `(label / linkedGradeItemId, weightPercent)` where each `weightPercent` is `> 0` and `<= 100`.
  - Live sum indicator displays `Total: X%` (warns inline if `Total > 100%` and prevents invalid save).
- **Main Success Scenario:**
  1. Student enters syllabus grading breakdown (e.g., Quizzes `20%`, Labs `15%`, Midterm `25%`, Final `40%`) and links existing Moodle grade items or leaves future categories ungraded.
  2. System persists weights locally in `courses` metadata (survives all Moodle syncs).
  3. Grades summary and What-If Calculator (`UC-02.10`) immediately activate weighted standing.
- **Verification:** `test/core/syllabus_weights_validation_test.dart`.

---

## UC-02.10 — Run Honest What-If Target Grade Calculator (`P1`)
- **Actors:** Student (Primary)
- **Trigger / Entry Points:** Course Detail → Grades tab → **What-If Calculator** card.
- **Preconditions:** At least one syllabus weight configured (either from Moodle or `UC-02.9`) and total weights `<= 100%`.
- **Inputs & Validation:**
  - `targetPercent`: slider or numeric input `50%`–`100%` (with quick presets `A (90%)`, `B+ (85%)`, `B (80%)`, `Pass (60%)`).
  - Optional hypothetical overrides on individual ungraded components (ephemeral — never mutates real synced grades!).
- **Main Success Scenario:**
  1. System computes `earnedPercent`, `remainingWeight`, and `requiredScorePercent` using `calculateWhatIf`.
  2. Displays exact transparent math: `"Earned so far: 48.5 / 60% · Remaining: 40% · You need 78.8% on remaining work to reach 80%."`
- **Alternative Flows:**
  - **A1 (Target mathematically unreachable, `requiredScorePercent > 100%`):** Displays honestly: `"85% isn't reachable with 20% remaining (maximum possible: 81.5%)."`
  - **A2 (Target already secured, `requiredScorePercent <= 0%`):** Displays: `"Target 75% is already secured."`
  - **A3 (No remaining weight, `remainingWeight == 0`):** Displays final earned standing vs target without dividing by zero.
- **Postconditions & Invariants:** Hypothetical inputs never modify SQLite `grade_items` (`INV-01`).
- **Verification:** `test/core/what_if_calculator_test.dart`.
