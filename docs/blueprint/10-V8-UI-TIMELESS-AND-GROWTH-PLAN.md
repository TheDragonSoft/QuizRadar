# 10 — QuizRadar v8.0 UI/Timeless-Events Overhaul & Monetization Roadmap

> **Status:** Track 1 (`v8.0` UI, Layout, Grouping & Timeless-Events Overhaul) **Implemented & Verified (3/3 Fresh Specialist Approve)**; Track 2 (Monetization & Scale) deferred by user request.
> **Baseline:** `v7.4.2+10` on branch `t3/ui-layouts-and-timeless-events`
> **Codebase Snapshot:** 233 modular Dart files (`100% <= 300 LOC`), 54 test suites, 78/78 v7.0 Use Cases verified, 65/65 Gold Corpus fixtures passing.

---

## 1. Honest Status Audit (`v7.4.2`)

QuizRadar's **engineering core is ahead of almost every indie student app**, while **consumer UI craft and monetization infrastructure are the bottlenecks holding back revenue**:

| Layer | Current State | Honest Assessment |
|---|---|---|
| **Core Engine & Local DB** | Production-grade (`v7.4.2`) | SQLite v2, lossless migrations, multi-semester Week A/B parity, cross-source reconciliation, conflict/crunch detection, encrypted `.qradar` backups, Drive sync. |
| **Connectors & OCR/AI** | Production-grade (`v7.4.2`) | Hardened Moodle 5.0 live sync + circuit breakers, Gmail/ICS parsers, offline OCR + LiteRT-LM / BYOK AI timetable extraction. |
| **UI Layout, Grouping & Timeless Events** | **Needs Full Overhaul** | Feels developer-assembled rather than flagship consumer quality. 4-column desktop squeezing, awkward untimed/23:59 event handling, raw ISO dates, dangling `· —` metadata, inconsistent grouping across Desktop & Mobile. |
| **Platform & LMS Reach** | Early | Windows ZIP + Android APK via GitHub Releases; Moodle-only LMS. No iOS/macOS store builds or Canvas/Blackboard/Google Classroom yet. |
| **Monetization** | Not built (`$0`) | `01-CHARTER.md` currently locks zero backend/billing. No freemium paywall, Pro billing, or viral growth loop yet. |

---

## 2. Code-Backed Audit: Exact UI & Untimed-Event Defects

### A. Untimed, Deadline & Undated Events (8 Concrete Bugs)
1. **"All day" + "Timed Exam" contradiction on Mobile Schedule:** `lib/ui/schedule/mobile_schedule_cards.dart` prints `All day` when `startTime == null` right next to a bright gold `Timed Exam` pill.
2. **Broken `"— – —"` range on untimed Personal Events:** `lib/ui/schedule/mobile_schedule_cards.dart` renders `${event.startTime ?? '—'} – ${event.endTime ?? '—'}` on all-day personal events.
3. **`23:59` Moodle deadlines stretch the weekly grid to midnight:** `lib/ui/schedule/schedule_week_grid.dart` treats `23:59` as a timed grid block, creating 5 hours of dead empty rows (`19:00–24:00`) instead of grouping submission deadlines in a clean top Deadlines band.
4. **Dead empty `Due` strip + broken click targets on Desktop Schedule:** `lib/ui/schedule/schedule_week_grid.dart` always renders an empty `Due` band when nothing is due, caps pills at 2 with title-only red text, and clicking an all-day custom event opens `DayEventsSheet` (`lib/ui/schedule/day_events_sheet.dart`) — which **completely drops `CustomCalendarEvent`s**.
5. **Schedule hides all exams when weekly class slots are empty:** `lib/ui/schedule/schedule_screen.dart` sets `isEmptyTimetable = slots.isEmpty && customEvents.isEmpty && scheduleExceptions.isEmpty`, hiding synced exams/deadlines entirely until the user adds a weekly class.
6. **Dangling `· —` and `— · —` on Radar cards:** `lib/ui/radar/radar_assessment_card.dart` and `lib/ui/radar/radar_mobile_card.dart` concatenate `'$dateText · $roomText'`, producing `Wed, Dec 30 · 23:59 · —` or `— · —`.
7. **Undated assessments (`dateIso == null`) vanish from Schedule and clutter Radar:** No dedicated collapsible `Unscheduled / Date TBA` shelf with quick `"Set date"` action.
8. **Mobile Schedule is not chronologically sorted:** `lib/ui/schedule/mobile_schedule_view.dart` dumps all classes, then all exams, then all personal events regardless of time (a `09:00` exam renders *below* a `16:00` class), and `onSwitchToGrid` is never wired to any button.

### B. Layout, Hierarchy & Grouping Weaknesses Across Every Screen
- **Radar (Desktop):** 4 vertical columns simultaneously (`Sidebar 72px` + `Pulse 268px` + squeezed middle stream + `Inspector 390px`). The top exam (`Midterm Exam`) appears **3 times at once** (Pulse Next-Up, Card #1, and Inspector). Filter pills clip `Dismissed` off the right edge. `Next class · No more classes tod...` truncates mid-word in `lib/ui/radar/radar_pulse_cards.dart`. No Group-By option (Date / Course / Type).
- **Schedule (Desktop):** Left `ScheduleSidePanel` (`lib/ui/schedule/schedule_side_panel.dart`) prints raw ISO dates (`2026-12-26`), permanently consumes `256px` so day columns truncate every course name (`Electronic Desi...`, `Embedded Sys...`), and the Courses legend is non-interactive.
- **Courses & Course Detail:** `CourseHubCard` (`lib/ui/courses/course_hub_card.dart`) floats a lonely `—` when attendance is absent; `CourseOverviewTab` (`lib/ui/courses/course_overview_tab.dart`) dumps 7 flat `—` rows instead of a structured visual summary; `_CourseAssessmentsTab` (`lib/ui/courses/course_detail_screen.dart`) displays raw `2026-12-26` ISO dates with no Upcoming/Date TBA/Completed grouping; `Grades` floats `Syllabus weights` on its own line below the `Coursework` heading.
- **Settings:** Desktop (`lib/ui/settings/settings_screen.dart`) scatters Connected Sources across 3 separate tabs (`Moodle`, `Google & Backup`, `Timetable AI & Feeds`), inconsistent with Mobile (`lib/ui/settings/mobile_settings_view.dart`) which groups them under `Connected Sources`.

---

## 3. Track 1 — `v8.0` UI Architecture, Grouping & Timeless-Events Overhaul

*(Target: execute immediately on `t3/ui-layouts-and-timeless-events` following `AGENTS.md`: Spec → 3-Specialist Design Council → TDD Slices → Real-Font Screenshots → Fresh Specialist Review.)*

### Pillar 1: First-Class Temporal Classification (`EventTimeKind`)

Every assessment and calendar event is classified deterministically by a pure domain helper (`lib/core/plan/event_time_classifier.dart`) so every surface renders honest, zero-weirdness UI:

```mermaid
flowchart TD
    Item["Assessment or Custom Event"] --> HasDate{"Has dateIso?"}
    HasDate -- "No" --> Undated["undated (Date TBA)<br/>Collapsible shelf on Radar & Schedule"]
    HasDate -- "Yes" --> HasTime{"Has valid startTime?"}
    HasTime -- "No" --> Untimed{"Assessment vs Personal?"}
    Untimed -- "Personal Event" --> AllDay["allDay ('All day')<br/>Schedule All-Day band + Mobile All-Day group"]
    Untimed -- "Assessment" --> TimeTba["timeTba ('Time TBA' / date-only)<br/>Schedule Deadlines band + quick 'Set time'"]
    HasTime -- "Yes" --> IsCutoff{"Submission cutoff?<br/>(23:55-23:59 / 00:00 + no endTime<br/>on Assignment/OnlineQuiz)"}
    IsCutoff -- "Yes" --> Deadline["dayDeadline ('Due 23:59')<br/>Schedule Deadlines band (never stretches grid to 24:00)"]
    IsCutoff -- "No" --> Timed["timedBlock ('10:00' or '10:00-11:30')<br/>Hourly grid lane + chronological Mobile timeline"]
```

- **Honesty Doctrine (`INV-01`) Refined for Cards vs Fact Tables:**
  - Labeled key-value tables (Inspector, Course Details) keep strict `—` for unknown fields (`Room: —`).
  - Inline card summary strings NEVER concatenate dangling `· —` or `— – —`; they display only present fields plus explicit honest temporal badges (`Due 23:59`, `Time TBA`, `All day`, `Date TBA`).

### Pillar 2: Slice-by-Slice `v8.0` Execution Plan

| Slice | Deliverables | Primary Files |
|---|---|---|
| **S1 — Temporal Domain & Formatting** | `EventTimeKind` classifier, chronological day-agenda builder, clean inline metadata formatter (zero `· —` / `— – —`), and comprehensive TDD unit tests covering `23:59`, `00:00`, `null` time, `null` date, timed exams, and all-day custom events. | `lib/core/plan/event_time_classifier.dart`, `lib/core/util/date_formatters.dart`, `test/suites/core/event_time_classifier_suite.dart` |
| **S2 — Schedule Overhaul (Desktop + Mobile)** | Fix empty-state bug so exams always render even with 0 weekly slots; dynamic `All-Day & Deadlines` header band (collapses to 0px when empty, course-tinted chips with direct tap for assessments & personal events); keep `23:59` cutoffs out of hourly grid; collapsible Desktop side panel (+250px grid room), human dates, interactive course filter legend, `Unscheduled (N)` shelf; upgrade `DayEventsSheet` to include personal events; rewrite Mobile Schedule into **All-Day & Deadlines** + **Chronological Timeline** + working Grid view toggle; eliminate `"All day · Timed Exam"` & `"— – —"`. | `lib/ui/schedule/*` |
| **S3 — Radar & App Shell Overhaul** | Eliminate 4-column desktop cramping and triple-duplicated Next-Up card: streamline into a calm **Briefing + Triage header** above a spacious primary stream + slide-in right Inspector (`>= 1100px`); add **Group By** (`Date` / `Course` / `Type`) with crisp day-by-day headers + item counts; isolate `Date TBA` into a collapsible shelf with quick `"Set date"` affordance; non-clipping filter bar; unified card anatomy across Desktop & Mobile. | `lib/ui/shell/*`, `lib/ui/radar/*`, `lib/ui/detail/*` |
| **S4 — Courses, Course Detail & Settings Grouping** | Courses master list (remove floating `—`, crisp structured badges); Course Detail Overview redesigned into 2-column summary (Quick Glance + Weekly Schedule + compact Course Details); Course Assessments grouped by `Upcoming` / `Date TBA` / `Completed` with human dates; Grades tab inline `Syllabus weights` + unified coursework ledger card; unify Desktop & Mobile Settings into identical **5 logical groups** (`Appearance & Semesters`, `Connected Sources`, `Notifications & Sync`, `Privacy, Backups & Diagnostics`, `Timetable AI & Updates`). | `lib/ui/courses/*`, `lib/ui/settings/*` |
| **S5 — Golden Visual QA & Release (`v8.0.0`)** | Real-font PNG screenshots across Desktop + Mobile (`Solar Dawn` + `Obsidian Night`) including untimed, `23:59`, and `Date TBA` states; unanimous Fresh 3-Specialist Review (`Approve`); update `05-DESIGN-AND-BRAND.md` & `07-TRACEABILITY-MATRIX.md`; build & stage Windows x64 for direct hands-on QA. | `test/suites/ui/*`, `site/assets/screenshots/*`, `docs/blueprint/*` |

---

## 4. Track 2 — Turning QuizRadar Into a Real Revenue Business (`v8.5 → v9.0`)

> **Charter Evolution Note:** `docs/blueprint/01-CHARTER.md` currently locks *"No cloud backend, no accounts, Moodle-only"*. Monetizing sustainably requires evolving to **"Local-First Core + Optional Pro Cloud/AI & Multi-LMS"** — keeping local privacy as a selling point while enabling real recurring revenue.

### Positioning: "Fantastical + Linear for University Students"

| Tier | Price | Features | Purpose |
|---|---|---|---|
| **Free** | `$0` forever | Full local Radar, Schedule, Courses, Grades, manual entry, 1 ICS feed, offline SQLite, basic reminders, **1-tap Shareable Timetable Card** (subtle watermark). | **Viral campus growth wedge** (shared in class WhatsApp/Discord/Telegram chats). |
| **QuizRadar Pro** | **`$4.99/mo`**<br>**`$14.99/semester`**<br>**`$29.99/yr`** | • **Multi-LMS Auto-Sync** (Moodle, Canvas, Blackboard, Google Classroom) + Gmail reschedule/announcement parsing<br>• **AI Syllabus PDF & Timetable Magic** (drop a syllabus PDF or timetable photo → entire semester auto-built with weights, exam dates & prep topics; zero BYOK setup)<br>• **Encrypted Cross-Device Sync** (Phone ↔ Laptop)<br>• **Smart Crunch Planner** (auto-schedules study blocks into free timetable gaps) + Lock Screen Live Activities | **Primary recurring revenue** (Semester Pass converts 2–3× better with students than monthly billing; managed AI proxy yields >80% gross margin to fund AI costs). |
| **Campus / Club Pack** | Bulk / Custom | Shared cohort/section course calendars & syllabus packs for student unions and study clubs. | **B2B / cohort expansion** once consumer retention is proven. |

### Commercial Sequencing (`v8.5 → v9.0`)

```mermaid
flowchart LR
    V80["v8.0 (Now)<br/>Flagship UI, Grouping<br/>& Timeless Events"] --> V85["v8.5<br/>Canvas + Google Classroom<br/>+ AI Syllabus PDF Magic"]
    V85 --> V86["v8.6<br/>iOS + macOS + Play Store<br/>+ Live Activities +<br/>Viral Timetable Sharing"]
    V86 --> V90["v9.0<br/>QuizRadar Pro Billing<br/>(RevenueCat + Stripe +<br/>Managed AI Proxy)"]
```

### Concrete Revenue Milestones (Self-Funding AI Flywheel)
1. **Milestone 1 — Self-Funding Your AI Stack (`$1,000 MRR`):** ~200 Pro users (or ~400 Semester Passes/yr) via App Store / Play Store + TikTok/Reels/Reddit demos ("I dropped my syllabus PDF & ugly timetable and my whole semester built itself") + Product Hunt.
2. **Milestone 2 — Breakout Indie Product (`$10,000 MRR` / `$120k ARR`):** ~2,000 Pro users across iOS, Android, Windows, macOS powered by September & January viral semester-timetable sharing.
3. **Milestone 3 — Venture-Scale EdTech (`$1M+ ARR`):** Top-5 LMS coverage, shared section/course packs, campus ambassador program, and university/club licensing.
