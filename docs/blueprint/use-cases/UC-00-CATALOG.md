# UC-00 — Master Use-Case Catalog (78 Atomic Use Cases)

> **Lifecycle Phase:** Phase 2 — Elaboration
> **Granularity Standard:** Full atomic Cockburn-style Use Cases (every distinct CRUD, sync, recovery, reconciliation, native OS, and backup action specified with exact triggers, inputs/validation, main flows, alternative flows, exception paths, invariants, and test oracles).
> **Organization:** Split across **11 modular subsystem files** so AI agents load only the exact subsystem they are building.

---

## 1. Actors & System Boundary

```mermaid
flowchart LR
    Student(("Student"))
    Scheduler(("OS Scheduler"))
    Moodle(("Moodle LMS"))
    Google(("Gmail & Drive"))
    ICS(("ICS Feeds"))
    OCR(("WinRT / ML Kit / AI"))

    subgraph Sys["QuizRadar v7.0 (78 Atomic Use Cases)"]
        S01["01 Onboarding & Semesters (7)"]
        S02["02 Courses & Grades (10)"]
        S03["03 Schedule & Exceptions (9)"]
        S04["04 Assessments & Radar (10)"]
        S05["05 Moodle Sync (6)"]
        S06["06 Gmail & ICS (6)"]
        S07["07 Timetable OCR & Intake (6)"]
        S08["08 Resolution & Conflicts (6)"]
        S09["09 Changes & Notifications (6)"]
        S10["10 Native Desktop & Android (6)"]
        S11["11 Privacy, Backup & Updates (6)"]
    end

    Student --> S01 & S02 & S03 & S04 & S05 & S06 & S07 & S08 & S09 & S10 & S11
    Scheduler --> S05 & S06 & S09 & S10
    S05 --> Moodle
    S06 --> Google & ICS
    S11 --> Google
    S07 --> OCR
```

---

## 2. Subsystem Index (11 Files · 78 Atomic Use Cases)

| Subsystem File | UC Range | Count | P0 / P1 | Primary Milestone(s) |
|---|---|---:|---|---|
| [01-onboarding-and-semesters.md](01-onboarding-and-semesters.md) | `UC-01.1` – `UC-01.7` | 7 | 5 P0 / 2 P1 | M1, M4 |
| [02-courses-and-grades.md](02-courses-and-grades.md) | `UC-02.1` – `UC-02.10` | 10 | 6 P0 / 4 P1 | M1, M4 |
| [03-schedule-and-exceptions.md](03-schedule-and-exceptions.md) | `UC-03.1` – `UC-03.9` | 9 | 7 P0 / 2 P1 | M4 |
| [04-assessments-and-radar.md](04-assessments-and-radar.md) | `UC-04.1` – `UC-04.10` | 10 | 7 P0 / 3 P1 | M2, M4 |
| [05-moodle-sync.md](05-moodle-sync.md) | `UC-05.1` – `UC-05.6` | 6 | 6 P0 / 0 P1 | M3 |
| [06-gmail-and-ics.md](06-gmail-and-ics.md) | `UC-06.1` – `UC-06.6` | 6 | 3 P0 / 3 P1 | M3 |
| [07-timetable-ocr-and-intake.md](07-timetable-ocr-and-intake.md) | `UC-07.1` – `UC-07.6` | 6 | 3 P0 / 3 P1 | M3, M5 |
| [08-resolution-reconciliation-conflicts.md](08-resolution-reconciliation-conflicts.md) | `UC-08.1` – `UC-08.6` | 6 | 4 P0 / 2 P1 | M2 |
| [09-changes-and-notifications.md](09-changes-and-notifications.md) | `UC-09.1` – `UC-09.6` | 6 | 5 P0 / 1 P1 | M4, M5 |
| [10-native-desktop-and-android.md](10-native-desktop-and-android.md) | `UC-10.1` – `UC-10.6` | 6 | 6 P0 / 0 P1 | M4, M5 |
| [11-privacy-backup-and-updates.md](11-privacy-backup-and-updates.md) | `UC-11.1` – `UC-11.6` | 6 | 0 P0 / 6 P1 | M5 |
| **Total** | **`UC-01.1` – `UC-11.6`** | **78** | **52 P0 / 26 P1** | **M1 – M5** |

---

## 3. Complete Atomic Use-Case Directory

- **01 Onboarding & Semesters:** `UC-01.1` First-Run Setup · `UC-01.2` Silent v6→v7 Upgrade · `UC-01.3` Create Semester · `UC-01.4` Edit Semester & Week-A Anchor · `UC-01.5` Switch Active Semester · `UC-01.6` Archive/Unarchive Semester · `UC-01.7` Delete Semester Permanently
- **02 Courses & Grades:** `UC-02.1` Add Course Manually · `UC-02.2` Edit Course, Aliases & Section · `UC-02.3` Delete Course Safely (Cascade + Sync Ignore) · `UC-02.4` Merge Duplicate Courses · `UC-02.5` Customize Course Color & Display Name · `UC-02.6` Link/Unlink Moodle Course · `UC-02.7` View Course Hub & Announcements · `UC-02.8` Inspect Gradebook, TA Feedback & Attendance Alert · `UC-02.9` Configure Syllabus Weights & Attendance Target · `UC-02.10` Run What-If Target Grade Calculator
- **03 Schedule & Exceptions:** `UC-03.1` View Adaptive Schedule & Live Time Line · `UC-03.2` Switch View Mode & Week A/B Navigation · `UC-03.3` Add Recurring Class Slot · `UC-03.4` Edit Recurring Class Slot · `UC-03.5` Delete Recurring Class Slot (with Undo) · `UC-03.6` Cancel Single Class Session · `UC-03.7` Move Time/Room for Single Date · `UC-03.8` Add One-Off Extra/Makeup Session · `UC-03.9` Add/Edit/Delete Custom Personal Calendar Event
- **04 Assessments & Radar:** `UC-04.1` View Daily Radar Briefing & Empty States · `UC-04.2` Filter, Search & Sort Radar · `UC-04.3` Add Manual Assessment · `UC-04.4` Edit Assessment (Field-Level Override) · `UC-04.5` Reset Overrides to Source Truth · `UC-04.6` Mark Submitted/Completed (with Undo) · `UC-04.7` Pin/Unpin Assessment · `UC-04.8` Dismiss False Positive & Restore · `UC-04.9` Manage Prep Checklist & Notes · `UC-04.10` Open Original Source URL
- **05 Moodle Sync:** `UC-05.1` Connect Moodle & Validate Token · `UC-05.2` Disconnect Moodle (Keep vs Clear) · `UC-05.3` Run Zero-Noise Baseline Sync · `UC-05.4` Run Incremental Moodle Sync · `UC-05.5` Recover from Expired Token (`AuthExpired`) · `UC-05.6` Handle Partial Module Failure / Offline / Transient Errors
- **06 Gmail & ICS:** `UC-06.1` Connect Google OAuth (Win PKCE / Android) · `UC-06.2` Disconnect Google & Revoke Tokens · `UC-06.3` Run Incremental Academic Gmail Sync · `UC-06.4` Subscribe Remote ICS URL / Import Local `.ics` · `UC-06.5` Manage / Pause / Remove ICS Feeds · `UC-06.6` Parse & Reconcile ICS (TZID/DST/`RRULE`/`CANCELLED`)
- **07 Timetable OCR & Intake:** `UC-07.1` Offline Timetable OCR (WinRT / ML Kit) · `UC-07.2` Enhance via Optional AI Vision · `UC-07.3` Review & Edit Preview (Confidence + Overlap Guard) · `UC-07.4` Commit Import (Merge vs Replace) · `UC-07.5` Android Share Sheet Intake · `UC-07.6` Desktop Drag-Drop & Clipboard Paste Intake
- **08 Resolution, Reconciliation & Conflicts:** `UC-08.1` Timetable-Aware Announcement/Email Resolution (EN/AR) · `UC-08.2` Propose Class Cancellation/Move Exception · `UC-08.3` Auto-Reconcile Multi-Source Evidence · `UC-08.4` Resolve Conflicting Evidence Side-by-Side · `UC-08.5` Split Falsely Merged Evidence · `UC-08.6` Detect N-Way 48h Crunches & Class-vs-Assessment Collisions
- **09 Changes & Notifications:** `UC-09.1` Inspect What-Changed Strip & Full Log · `UC-09.2` Deep-Link & Mark Seen / Mark All Seen (Undo) · `UC-09.3` Configure & Schedule Deterministic Exam Reminders · `UC-09.4` Configure Quiet Hours & Morning Digest · `UC-09.5` Dispatch Grouped Change Alerts & Android Channels · `UC-09.6` Handle Denied OS Notification Permissions
- **10 Native Desktop & Android:** `UC-10.1` Configure & Run Single-Flight Background Sync · `UC-10.2` Inspect Sync Health Diagnostics & Single-Source Retry · `UC-10.3` Operate Win32 System Tray & Minimize-to-Tray · `UC-10.4` Desktop `Ctrl+K` Command Palette & Shortcuts · `UC-10.5` Android Home-Screen Glance Widget & Deep-Links · `UC-10.6` Switch Theme & Respect Reduced Motion
- **11 Privacy, Backup & Updates:** `UC-11.1` Enable & Sync Drive `appDataFolder` Backup · `UC-11.2` Resolve Cross-Device Drive Conflict · `UC-11.3` Export Encrypted `.qradar` (AES-GCM) / Plain JSON · `UC-11.4` Restore Local or Legacy `v4`/`v6` Backup · `UC-11.5` Check GitHub Releases & Verify Semver/Channel · `UC-11.6` Launch Safe Platform Update Download
