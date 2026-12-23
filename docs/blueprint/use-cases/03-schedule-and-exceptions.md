# UC-03 — Weekly Schedule, Slot CRUD & Per-Date Exceptions (9 Atomic Use Cases)

> **Subsystem:** Timetable & Calendar Management
> **Goals Served:** `G1`, `G2`, `G5`
> **Owned Modules:** `lib/ui/schedule/`, `lib/state/courses_notifier.dart`, `lib/core/db/course_dao.dart`

---

## UC-03.1 — View Adaptive Schedule & Live Current-Time Indicator (`P0`)
- **Actors:** Student (Primary)
- **Trigger / Entry Points:** Selecting Schedule tab, or `Ctrl+2` on desktop.
- **Main Success Scenario:**
  1. System renders adaptive timetable (`Week` default on desktop/tablet, `3-Day` or `Day` on mobile `< 600px`).
  2. Vertical time ruler dynamically frames the semester's earliest/latest slots (default `08:00`–`18:00`, expanding automatically if an evening class exists at `20:00`).
  3. Renders active `ScheduleSlot`s filtered by the displayed week's `WeekParity` (`UC-01.4`) and adjusted for any `ScheduleException`s on those exact dates.
  4. Each tile displays course accent bar, **Full Subject Name**, time (`JetBrainsMono`), slot type (`Lecture`/`Lab`/`Tutorial`), and room (`—` if unknown).
  5. Overlays timed `Assessment`s and `CustomCalendarEvent`s on the grid; undated-time (`startTime == null`) assessments for those dates appear in a clean top **All-Day / Unscheduled Time** strip so nothing is invisible.
  6. Draws coral **Live Current-Time Line & Pill** on today's column, refreshing every 60 seconds via lifecycle-safe timer (disposed cleanly on unmount).
- **Alternative Flows:**
  - **A1 (Side-by-side collision layout):** When two slots or a class + quiz overlap in time, System splits the column horizontally into 2 legible side-by-side tiles with a subtle conflict accent rather than stacking unreadably.
  - **A2 (Tap Day Header):** Opens `DayEventsSheet` showing the complete chronological agenda for that date (classes, exceptions, assessments, custom events).
  - **A3 (Empty timetable):** Renders calm empty state with 3 actions: **Import Timetable Image**, **Add Class Slot**, or **Subscribe ICS**.
- **Verification:** `test/ui/schedule_screen_test.dart` + Desktop/Mobile goldens.

---

## UC-03.2 — Switch Schedule View Mode, Navigate Weeks & Inspect Week A/B Parity (`P0`)
- **Actors:** Student (Primary)
- **Trigger / Entry Points:** Schedule toolbar (`Day` / `3-Day` / `Week`, `<` / `Today` / `>`, or swipe left/right on mobile).
- **Main Success Scenario:**
  1. Changing view mode persists preference in `SettingsNotifier` (`calendarViewMode`).
  2. Navigating weeks updates header date range and recomputes `Week A` / `Week B` badge from `Semester.weekAAnchorIso`.
  3. Tapping **Today** snaps immediately to current date/week and smoothly scrolls the vertical viewport to current time.
- **Verification:** `test/ui/schedule_navigation_test.dart`.

---

## UC-03.3 — Add Recurring Class Slot (`P0`)
- **Actors:** Student (Primary)
- **Trigger / Entry Points:** Schedule toolbar **+ Add Slot**, double-clicking / long-pressing an empty time cell on the grid (pre-fills day & start hour), or Course Detail → **+ Add Slot**.
- **Inputs & Validation:**
  - `courseId`: required (select existing course or inline **+ New Course** `UC-02.1`).
  - `dayIndex`: required `0` (Sun) – `6` (Sat).
  - `startTime`, `endTime`: required 24h `"HH:MM"`, validated strictly `endTime > startTime` (minimum 15 minutes duration).
  - `room`: optional string, trimmed (`""` → `null`).
  - `slotType`: optional (`Lecture`, `Lab`, `Tutorial`, `Seminar`, `Office Hours`, or custom).
  - `group`: optional string (e.g., `Group B`).
  - `weekParity`: `Every Week` (default), `Week A`, or `Week B`.
  - `instructorOverride`: optional string (e.g., lab TA name different from course professor).
- **Main Success Scenario:**
  1. Student fills slot details; System runs live overlap detection against existing slots on that day & compatible parity.
  2. If an overlap exists, System displays an inline non-blocking warning (`"Overlaps Algorithms Lecture (10:00–11:30)"`) so Student can adjust or intentionally save (e.g., elective conflict).
  3. Student taps **Save Slot** → persists in SQLite `slots`, refreshes Schedule, Conflict Detector (`UC-08.6`), and Android Widget.
- **Exception / Failure Paths:**
  - **E1 (`endTime <= startTime`):** Save button disabled with clear inline error `"End time must be after start time."`
- **Verification:** `test/ui/slot_editor_sheet_test.dart`, `test/core/slot_validation_test.dart`.

---

## UC-03.4 — Edit Recurring Class Slot (`P0`)
- **Actors:** Student (Primary)
- **Trigger / Entry Points:** Tapping an existing class tile on Schedule → **Edit Recurring Slot**, or Course Detail → Slot row → **Edit**.
- **Main Success Scenario:**
  1. Opens Slot Editor pre-populated with current slot fields.
  2. When opened from a specific calendar date, presents clear choice banner: **"Editing all weekly occurrences"** with a 1-tap switch to **"Change just this date instead"** (`UC-03.7`).
  3. On Save, updates SQLite `slots` row, preserves attached future `schedule_exceptions` unless day changed (if `dayIndex` changed, warns that existing date exceptions on the old weekday will be cleared).
- **Verification:** `test/core/slot_edit_test.dart`.

---

## UC-03.5 — Delete Recurring Class Slot (`P0`)
- **Actors:** Student (Primary)
- **Trigger / Entry Points:** Slot Editor → **Delete Slot**, or Course Detail slot row → **Delete**.
- **Main Success Scenario:**
  1. Student taps **Delete Slot** and confirms (`"Remove Tuesday 10:00 Software Engineering Lab from your weekly schedule?"`).
  2. Inside a single SQLite transaction, System deletes the `slots` row and all `schedule_exceptions` referencing `slot_id`.
  3. Shows 5-second **Undo** snackbar (restores slot + its exceptions if tapped).
- **Postconditions & Invariants:** Zero orphaned rows in `schedule_exceptions`.
- **Verification:** `test/core/slot_delete_undo_test.dart`.

---

## UC-03.6 — Cancel a Single Class Session (Per-Date Exception) (`P0`)
- **Actors:** Student (Primary) or System Proposal (`UC-08.2`)
- **Trigger / Entry Points:** Tapping a class tile on a specific calendar date → **This Date Only** → **Cancel Class**.
- **Inputs & Validation:**
  - `slotId`, `dateIso`: required (auto-filled from clicked tile).
  - `reason`: optional note (e.g., `"National holiday"`, `"Prof travelling"`).
- **Main Success Scenario:**
  1. Student taps **Cancel for Tue, Mar 16** and optionally types a reason.
  2. System writes `ScheduleException(kind: 'cancelled', slotId, dateIso, reason)` into SQLite.
  3. On `2027-03-16` only, the tile renders muted/strikethrough with `"Cancelled"` tag (and is excluded from Radar's `"Next class"` briefing and from Class-vs-Assessment collision alerts `UC-08.6`!).
  4. All other weeks' recurring instances of that slot remain completely untouched.
- **Alternative Flows:**
  - **A1 (Restore cancelled class):** Tapping the cancelled tile → **Restore Class** deletes the `ScheduleException` row.
- **Verification:** `test/core/schedule_exceptions_test.dart`.

---

## UC-03.7 — Move Time or Room for a Single Date (Per-Date Exception) (`P0`)
- **Actors:** Student (Primary)
- **Trigger / Entry Points:** Tapping a class tile on a specific calendar date → **This Date Only** → **Move Time / Room**.
- **Inputs & Validation:** `newStartTime`, `newEndTime` (`newEndTime > newStartTime`), `newRoom`, optional `reason`. At least one field must differ from base slot.
- **Main Success Scenario:**
  1. Student changes room (e.g., `B204 → Hall C`) or time (`10:00–11:30 → 13:00–14:30`) for that single date.
  2. System inserts/updates `ScheduleException(kind: 'rescheduled' | 'roomChanged')`.
  3. Schedule renders the tile at the new time/room on that date with a subtle `"Moved from 10:00 / B204"` provenance badge.
  4. Radar's `"Next class"` header and Conflict Detector (`UC-08.6`) immediately use the moved time/room for that date.
- **Alternative Flows:**
  - **A1 (Revert to normal slot):** Tapping **Reset to weekly schedule** deletes the exception row.
- **Verification:** `test/core/schedule_exceptions_test.dart`.

---

## UC-03.8 — Add One-Off Extra / Makeup Session (`P1`)
- **Actors:** Student (Primary)
- **Trigger / Entry Points:** Schedule date header → **+ Extra Class / Review Session**, or `+ Add` menu.
- **Inputs & Validation:** `courseId`, `dateIso`, `startTime`, `endTime` (`endTime > startTime`), optional `room`, optional `reason` (e.g., `"Midterm review session"`).
- **Main Success Scenario:**
  1. Student saves the one-off session.
  2. System stores `ScheduleException(kind: 'extraSession', slotId: null, courseId, dateIso, ...)` so it renders styled with the course's accent color only on `dateIso` without polluting the recurring weekly template.
- **Verification:** `test/core/schedule_exceptions_test.dart`.

---

## UC-03.9 — Add, Edit & Delete Custom Personal Calendar Events (`P1`)
- **Actors:** Student (Primary)
- **Trigger / Entry Points:** Schedule → **+ Personal Event**, or `DayEventsSheet` → **+ Add Event**.
- **Inputs & Validation:**
  - `title`: required, 1–100 chars (e.g., `"Study group at library"`, `"Advisor meeting"`).
  - `dateIso`: required ISO date.
  - `startTime`, `endTime`: optional (if both set, `endTime > startTime`; if omitted, renders in top All-Day strip).
  - `courseId`: optional course association.
  - `room`, `notes`: optional strings.
  - `reminderMinutesBefore`: optional (`None`, `15m`, `30m`, `60m`, `1 day`).
- **Main Success Scenario:**
  1. Student creates, edits, or deletes a `CustomCalendarEvent`.
  2. System persists to SQLite `custom_events`, schedules/cancels optional OS reminder, and overlays the event distinctly from academic classes/assessments on Schedule.
- **Verification:** `test/core/custom_events_crud_test.dart`.
