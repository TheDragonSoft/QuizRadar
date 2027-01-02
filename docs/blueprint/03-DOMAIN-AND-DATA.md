# 03 — Domain Model, SQLite Schema v2, Invariants & Gold Corpus

> **Lifecycle Phase:** Phase 2 — Elaboration
> **Goals Served:** `G2` (Cross-Source Truth & Honesty), `G3` (Measurable Parsing & OCR Reliability)

---

## 1. Entity-Relationship Model (v7.0)

```mermaid
erDiagram
    SEMESTER ||--o{ COURSE : contains
    COURSE ||--o{ SCHEDULE_SLOT : has
    SCHEDULE_SLOT ||--o{ SCHEDULE_EXCEPTION : overrides_on_date
    COURSE ||--o{ ASSESSMENT : tracks
    ASSESSMENT ||--o{ ASSESSMENT_EVIDENCE : backed_by
    ASSESSMENT ||--o| ASSESSMENT_OVERRIDE : user_edits
    ASSESSMENT ||--o{ CHECKLIST_ITEM : prep_steps
    COURSE ||--o{ GRADE_ITEM : grades
    COURSE ||--o{ FORUM_POST : announcements
    COURSE ||--o{ CHANGE_EVENT : emits
    SYNC_RUN ||--o{ CHANGE_EVENT : produces

    SEMESTER {
        string id PK
        string name
        string start_date_iso
        string end_date_iso
        string week_a_anchor_iso
        bool is_active
        bool is_archived
    }
    COURSE {
        string id PK
        string semester_id FK
        string name
        int moodle_id
        string aliases_json
        string student_section
        string color_hex
        double credits
        string instructor_name
        string instructor_email
    }
    SCHEDULE_SLOT {
        string id PK
        string course_id FK
        int day_index
        string start_time
        string end_time
        string room
        string slot_type
        string group_label
        string week_parity
        string instructor_override
    }
    SCHEDULE_EXCEPTION {
        string id PK
        string slot_id FK
        string date_iso
        string kind
        string new_start_time
        string new_end_time
        string new_room
        string reason
    }
    ASSESSMENT {
        string id PK
        string semester_id FK
        string course_id FK
        string canonical_key
        string title
        string type
        string lifecycle_state
        string confidence
        string date_iso
        string cutoff_iso
        string start_time
        string end_time
        string room
        string provenance_note
        string submission_status
        double raw_score
        double max_score
        double weight_percent
        bool is_pinned
    }
    ASSESSMENT_EVIDENCE {
        string id PK
        string assessment_id FK
        string source
        string external_id
        string extracted_date_iso
        string extracted_time
        string extracted_room
        string source_url
        string snippet
        string observed_at_iso
        bool is_conflicting
    }
    ASSESSMENT_OVERRIDE {
        string assessment_id PK
        string overridden_fields_json
        string user_notes
        string updated_at_iso
    }
    SYNC_RUN {
        string id PK
        string source
        string status
        string started_at_iso
        string finished_at_iso
        int items_fetched
        int changes_emitted
        string error_code
        string error_message
    }
```

### Key Domain Additions Over `v6.0.0`
1. **`Semester`:** Supports multi-semester history, archiving past terms cleanly, and an explicit `week_a_anchor_iso` so Week A/B rotation matches the student's actual university calendar instead of guessing odd/even ISO weeks.
2. **`Course.studentSection`:** Stores the student's enrolled group/section (e.g., `Group B`, `Lab 02`) so announcement parsing filters out other sections' quizzes and picks the right class slot automatically.
3. **`ScheduleException`:** Represents one-off date overrides (`cancelled`, `rescheduled`, `roomChanged`, `extraSession`) without mutating the recurring weekly timetable.
4. **`AssessmentEvidence` (Multi-Source Reconciliation):** Replaces v6's siloed `source|course|title|date` key. Multiple sources (Moodle + Gmail + ICS + Manual) attach as evidence records under one canonical `Assessment`. When sources disagree on date/time/room, `lifecycle_state` transitions to `conflicted` until resolved.
5. **`AssessmentOverride`:** Guarantees user edits (corrected room, personal notes, dismissed/completed state, custom reminder) **survive every future sync** and are never silently clobbered.
6. **`SyncRun`:** Persists recent sync diagnostics (duration, status, error code, item delta) so failures are transparent, inspectable, and retryable.

---

## 2. Formal Entity State Machines

### 2.1 Assessment Lifecycle State Machine
```mermaid
stateDiagram-v2
    [*] --> Detected: Ingested from Moodle / Gmail / ICS / OCR / Manual
    Detected --> Scheduled: Date confirmed or resolved from timetable
    Detected --> Undated: No date stated (dateIso = null, renders —)
    Undated --> Scheduled: Date arrives via follow-up sync or user edit
    Scheduled --> Conflicted: Second source reports different date/time/room
    Conflicted --> Scheduled: User picks winning evidence or sources converge
    Scheduled --> Submitted: Moodle submission = submitted or user marks done
    Submitted --> Graded: Score or feedback recorded
    Scheduled --> Graded: Score posted directly in gradebook
    Scheduled --> Dismissed: User explicitly dismisses false positive
    Undated --> Dismissed: User dismisses non-actionable notice
    Dismissed --> Scheduled: User restores from Dismissed view
    Graded --> Archived: Semester archived
    Submitted --> Archived: Semester archived
```

### 2.2 Sync Run Lifecycle State Machine
```mermaid
stateDiagram-v2
    [*] --> Idle
    Idle --> Queued: Manual tap, tray sync, or background timer
    Queued --> Running: Connectivity + token check passes
    Queued --> SkippedOffline: No network (quiet, non-destructive)
    Running --> Succeeded: All endpoints ok + diff persisted
    Running --> PartialSuccess: Some courses/messages failed; valid data kept
    Running --> AuthExpired: HTTP 401/403 or revoked OAuth token
    Running --> FailedTransient: Timeout / 5xx / DNS failure
    AuthExpired --> Idle: User reconnects in Settings
    FailedTransient --> Queued: Exponential backoff retry (capped)
    PartialSuccess --> Idle
    Succeeded --> Idle
    SkippedOffline --> Idle
```

---

## 3. SQLite Schema v2 / v3 & Migration Contract

- **Database file:** Keep the existing path (`quizradar_v6.db` or cleanly migrate on first open to `quizradar.db` with automatic backup copy `quizradar_v6.bak.db` before running DDL).
- **Schema version:** `kSchemaVersion = 3` (upgraded cleanly via `1 -> 2 -> 3` or `2 -> 3`).
- **Performance PRAGMAs (`LocalStore.open` `onConfigure`):**
  - `PRAGMA journal_mode = WAL;` (disk DBs only; in-memory DBs remain `MEMORY`), executed via `rawQuery` for Android `sqflite` compatibility.
  - `PRAGMA synchronous = NORMAL;` (safe under WAL, eliminates per-write fsync stalls).
  - `PRAGMA foreign_keys = ON;`
  - `PRAGMA busy_timeout = 5000;`
  - `PRAGMA temp_store = MEMORY;`
  - `PRAGMA cache_size = -16000;` (16 MB page cache).
- **New tables in v2:** `semesters`, `schedule_exceptions`, `assessment_evidence`, `assessment_overrides`, `checklist_items`, `sync_runs`.
- **Indexes required in v2:**
  - `idx_assessments_semester_date ON assessments(semester_id, date_iso)`
  - `idx_evidence_assessment ON assessment_evidence(assessment_id)`
  - `idx_slots_course_day ON slots(course_id, day_index)`
  - `idx_exceptions_slot_date ON schedule_exceptions(slot_id, date_iso)`
  - `idx_changes_seen_detected ON change_events(seen, detected_at DESC)`
  - `idx_sync_runs_source_started ON sync_runs(source, started_at_iso DESC)`
- **Schema v3 Additions (`lib/core/db/migration_v2_to_v3.dart`):**
  - Denormalized `course_id TEXT` column on `change_events` (backfilled from existing JSON rows during `migrateV2ToV3`) so course/semester cascades and merges query `WHERE course_id = ?` without full-table JSON scans.
  - Additional covering/foreign-key indexes:
    - `idx_courses_semester ON courses(semester_id)`
    - `idx_assessments_course ON assessments(course_id)`
    - `idx_grade_items_course ON grade_items(course_id)`
    - `idx_forum_posts_course_mod ON forum_posts(course_id, modified_epoch DESC)`
    - `idx_checklist_assessment_order ON checklist_items(assessment_id, sort_order)`
    - `idx_checklist_topic ON checklist_items(topic_key)`
    - `idx_checklist_done ON checklist_items(is_done)`
    - `idx_changes_detected ON change_events(detected_at DESC)`
    - `idx_changes_course ON change_events(course_id)`
- **Scoped Queries & Batched Transactions:**
  - `loadEvidence`, `loadOverrides`, `loadChecklistItems`, and `loadScheduleExceptions` accept optional `semesterId` for SQL-level scoping (with `InMemoryStore` parity).
  - Batch `saveSlots(List<ScheduleSlot>)` and `getConfigs(List<String>)` eliminate N+1 round-trips; multi-row mutations (`applyBackupRestoreSqlite`, `replaceAllSlots`, `archiveSemester`, `unarchiveSemester`, `runCourseMerge`, `setTopicDone`) commit via `txn.batch()`.
- **Lossless v1 → v2 → v3 Migration Invariants:**
  1. Wrap entire `onUpgrade` (`1 -> 2` and `2 -> 3`) in sqflite's single SQLite transaction.
  2. Create a default active `Semester` (`id = 'sem_default'`) and attach all existing v1 `courses` and `assessments` to it.
  3. Backfill one `AssessmentEvidence` row per existing v1 `Assessment` preserving `source`, `sourceUrl`, and `sourceSnippet`.
  4. Migrate `completed_topics` keys cleanly into `checklist_items` without losing a single user checkmark.
  5. Backfill `change_events.course_id` from JSON rows and create all v3 indexes idempotently.
  6. Verified by dedicated unit tests opening the real frozen `v6.0.0` SQLite fixture DB (`test/fixtures/db/v6_baseline.db`) and a synthetic v2 DB.

---

## 4. Honesty, Confidence & Reconciliation Invariants

Every piece of code in `lib/core/` must uphold these formal invariants:

| Invariant ID | Rule | Enforcement |
|---|---|---|
| **INV-01 (No Fabrication)** | Never invent a date, time, room, instructor, score, or weight. Unknown fields stay `null` in data and render as `—` in UI. | Unit + widget assertions across all models and screens. |
| **INV-02 (Explicit Provenance)** | Whenever `dateIso`, `startTime`, or `room` is inferred (e.g., "next Tuesday's lab" resolved against `ScheduleSlot`), `provenanceNote` **must** be non-empty and `confidence` must be `inferred` (never `verified`). | Constructor / service invariant tests. |
| **INV-03 (Confidence Tiers)** | Every `Assessment` carries one of: `verified` (structured Moodle/ICS), `corroborated` (2+ sources agree), `inferred` (parsed/resolved from text or OCR), `manual` (user-entered), `conflicted` (active unresolved disagreement). | Enum + UI provenance badge spec. |
| **INV-04 (User Override Precedence)** | A field present in `AssessmentOverride` is never overwritten by automated sync. If a sync returns a newer conflicting value, append it to `AssessmentEvidence` with `is_conflicting = true` and surface a non-destructive conflict badge. | Reconciliation unit tests. |
| **INV-05 (Subject Names First)** | Primary UI labels always display `Course.name` (e.g., `Software Engineering`); raw course codes (`CS312`) appear only as secondary metadata/chips. | Widget tests + 3-Specialist Review. |
| **INV-06 (Zero-Noise Baseline Sync)** | The very first sync for a newly connected source establishes a baseline snapshot and emits `0` `ChangeEvent` alerts. | `DiffEngine` unit tests. |

---

## 5. Privacy & Security Boundary Map

| Data Category | Storage Location | Exportable / Drive Sync? | Logged? |
|---|---|---|---|
| Moodle webservice token, Google OAuth access/refresh tokens, Gemini API key | OS Secure Storage (`flutter_secure_storage` — Windows Credential Manager / Android Keystore) | **NEVER** | **NEVER** |
| Courses, slots, exceptions, assessments, grades, notes, overrides, checklist | Local SQLite (`LocalStore`) | Yes — optional local encrypted JSON or user's Google Drive `appDataFolder` | Redacted counts only |
| Raw email bodies / forum post text | Local SQLite (truncated snippet + sanitized text) | Optional (user toggle; off by default for Drive backup) | **NEVER** |
| Local `gemini.key` dev file | Untracked, `.gitignore`d | **NEVER read, staged, or committed** | **NEVER** |

---

## 6. Gold Fixture Corpus Specification (`test/fixtures/corpus/`)

To move parsing and OCR from "seems to work" to **measurable engineering**, v7.0 maintains an anonymized **Gold Fixture Corpus** with expected JSON outputs:

```text
test/fixtures/corpus/
├── announcements/     # >= 20 fixtures: relative dates ("next Thursday"), multi-section notices,
│                      # reschedules, cancellations, bilingual English/Arabic snippets, noise/non-assessments
├── emails/            # >= 15 fixtures: professor Gmail threads, forwarded TA updates, grade releases,
│                      # grace-period extensions, false-positive newsletters (must emit 0 assessments)
├── ics/               # >= 10 fixtures: Moodle ICS, Google Calendar ICS, TZID/DST shifts, RRULEs,
│                      # malformed UIDs, all-day events
├── timetables/        # >= 10 fixtures: OCR bounding-box JSON + expected slots (dense grids, merged cells,
│                      # Week A/B markers, missing rooms, multi-group splits, rotated/noisy OCR tokens)
├── reconciliation/    # >= 10 scenarios: Moodle + Gmail agree, Gmail moves Moodle quiz, user override vs sync,
│                      # duplicate ICS + Moodle assignment, cancellation notice
└── db/                # Frozen v6.0.0 SQLite DB fixture for lossless v1 -> v2 migration testing
```

### Quantitative Corpus Exit Gate (`G3`)
- **Announcement & Email Extraction:** ≥ 95% F1 on assessment detection; ≥ 95% exact match on `dateIso` / `courseId` / `type`; **0% fabricated fields** (false positive on null fields = instant test failure).
- **Timetable OCR Parser:** ≥ 95% slot accuracy across the 10-fixture timetable suite, with low-confidence cells explicitly flagged for user review.
- **Reconciliation Engine:** 100% pass rate on all 10 multi-source conflict & override scenarios.
