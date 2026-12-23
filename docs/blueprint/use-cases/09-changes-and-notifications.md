# UC-09 — Change Feed Triage & Smart Quiet-Hours Notifications (6 Atomic Use Cases)

> **Subsystem:** Diff Feed & Notification Engine
> **Goals Served:** `G1`, `G2`, `G4`
> **Owned Modules:** `lib/ui/radar/radar_changes_strip.dart`, `lib/platform/notifications.dart`, `lib/ui/settings/settings_notifications_card.dart`

---

## UC-09.1 — Inspect What-Changed Diff Strip & Full Change Log (`P0`)
- **Actors:** Student (Primary)
- **Trigger / Entry Points:** Opening Radar when `unseenChangeCount > 0`, or clicking **Activity / Changes** button in shell header.
- **Main Success Scenario:**
  1. When unseen changes exist, Radar displays a calm collapsible **What Changed** strip at the top showing the unread count and latest 3 changes (collapses completely when count == 0 — zero empty boxes).
  2. Opening the full Change Log displays chronological diffs grouped by `Today`, `Yesterday`, and `Earlier`, filterable by `All`, `Grades & Attendance`, `Deadlines & Submissions`, `Announcements & Emails`.
  3. Each row displays: ChangeKind icon, **Full Subject Name**, crisp diff (`7.5 / 10 → 8.5 / 10`, `Due Tue → Thu`, `Attendance 86%`), relative time (`2h ago`), and expandable TA feedback / email snippet.
- **Verification:** `test/ui/change_feed_triage_test.dart` + Desktop/Mobile goldens.

---

## UC-09.2 — Deep-Link from Change Event & Mark Seen / Mark All Seen (with Undo) (`P0`)
- **Actors:** Student (Primary)
- **Trigger / Entry Points:** Tapping a `ChangeEvent` row, tapping check icon on one row, or tapping **Mark all seen**.
- **Main Success Scenario:**
  1. Tapping a change marks `seen = true` in SQLite, updates Tray attention icon (`UC-10.3`), and navigates directly to the target entity (Assessment Detail Inspector, Course Grades tab, or Course Announcements tab).
  2. Tapping **Mark all seen** updates all active-semester unseen rows in one transaction and shows a 5-second **Undo** snackbar (restores prior unseen IDs if tapped).
- **Exception / Failure Paths:**
  - **E1 (Target assessment/course was deleted):** Opens change detail drawer safely with `"Original item was removed"` — never throws null-lookup exception.
- **Verification:** `test/ui/change_feed_triage_test.dart`.

---

## UC-09.3 — Configure & Schedule Deterministic Exam & Deadline Reminders (`P0`)
- **Actors:** Student (Configuration) & System (Scheduling)
- **Trigger / Entry Points:** Settings → Notifications → Reminder offsets; automatic rescheduling whenever an upcoming assessment is added, edited, submitted, dismissed, or archived.
- **Inputs & Validation:**
  - Master toggle `examRemindersEnabled` (default `true`).
  - Offsets toggleable per tier: `48 hours before (Midterms & Finals)`, `24 hours before`, `2 hours before`.
- **Main Success Scenario:**
  1. Uses deterministic notification IDs derived from `(assessmentId, offsetHours)` so rescheduling updates in-place with zero duplicate alerts.
  2. For timed assessments (`startTime != null`): schedules exact offset prior to `(dateIso + startTime)` in local timezone.
  3. For dated-only assessments (`startTime == null`): schedules 24h/48h reminder at user's daytime reminder hour (default `09:00` local, never `00:00` midnight!) and skips phantom "2h before" (`INV-01`).
  4. Immediately cancels all pending reminders for any assessment that transitions to `Submitted`, `Graded`, `Dismissed`, or `Archived`.
- **Exception / Failure Paths:**
  - **E1 (`dateIso == null`):** Schedules 0 reminders (`INV-01`).
  - **E2 (Reminder fire time already in the past):** Silently skipped without firing stale alerts.
- **Verification:** `test/platform/notifications_scheduling_test.dart`.

---

## UC-09.4 — Configure Quiet Hours & Morning Digest Delivery (`P0`)
- **Actors:** Student (Configuration) & System (Delivery)
- **Trigger / Entry Points:** Settings → Notifications → **Quiet Hours**.
- **Inputs & Validation:**
  - `quietHoursEnabled`: boolean (default `true`).
  - `quietStart`: `"HH:MM"` (default `23:00`), `quietEnd`: `"HH:MM"` (default `07:00`) — supports overnight wrap (`23:00 → 07:00`) AND same-day ranges (`14:00 → 16:00`).
  - `allowUrgent2hBypass`: boolean (default `true` — lets critical <2h exam reminders through even during quiet hours).
- **Main Success Scenario:**
  1. When a background sync emits `ChangeEvent`s during Quiet Hours, System persists them in a deferred digest queue instead of waking the user at 2:00 AM.
  2. At `quietEnd` (e.g., `07:00`), delivers **1 calm Morning Digest notification** summarizing held changes (`"3 overnight updates — 2 grades posted, 1 announcement"`).
  3. If Student opens QuizRadar and reads those changes *before* `quietEnd`, the morning digest automatically cancels!
- **Verification:** `test/platform/notifications_quiet_hours_test.dart`.

---

## UC-09.5 — Dispatch Grouped Change Alerts & Android Notification Channels (`P0`)
- **Actors:** System (Primary)
- **Trigger / Entry Points:** Non-baseline sync emits ≥ 1 new `ChangeEvent` and `changeAlertsEnabled == true`.
- **Main Success Scenario:**
  1. Groups multiple simultaneous changes from a single sync run into **1 concise summary notification** (e.g., `"Software Engineering: Quiz 2 graded (9 / 10)"` for 1 item; `"4 new updates across 2 courses — 2 grades, 2 announcements"` for N items).
  2. Routes to 3 distinct Android Notification Channels:
     - `quizradar_reminders` (**Exam & Deadline Reminders** — high priority)
     - `quizradar_changes` (**Grades & Course Updates** — default priority)
     - `quizradar_sync_health` (**Sync Health & Auth Alerts** — low/silent priority)
  3. Tapping any OS notification deep-links directly into the matching Assessment, Course, or Settings screen.
- **Verification:** `test/platform/notifications_grouping_test.dart`.

---

## UC-09.6 — Handle Denied OS Notification Permissions Gracefully (`P1`)
- **Actors:** Student (Primary)
- **Trigger / Entry Points:** Android 13+ (`POST_NOTIFICATIONS`) denied or Windows notifications disabled at OS level.
- **Main Success Scenario:**
  1. App requests `POST_NOTIFICATIONS` contextually (during onboarding completion or when toggling reminders on — never aggressively on cold start before explaining why).
  2. If denied, Settings → Notifications displays a calm inline status banner (`"System notifications are turned off — open OS Settings to allow reminders"`) with a 1-tap **Open System Settings** action.
  3. All sync, diff, and scheduling code degrades cleanly with zero exceptions.
- **Verification:** `test/platform/notifications_permission_test.dart`.
