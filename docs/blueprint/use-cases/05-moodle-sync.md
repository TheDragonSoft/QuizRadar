# UC-05 — Moodle Integration & Resilient Sync (6 Atomic Use Cases)

> **Subsystem:** Moodle LMS Connector
> **Goals Served:** `G2`, `G3`, `G4`
> **Owned Modules:** `lib/connectors/moodle/` (`moodle_client.dart`, `moodle_api_transport.dart`, `moodle_errors.dart`, `moodle_course_mapper.dart`, `moodle_mappers.dart`, `moodle_grade_mapper.dart`, `moodle_sync_tasks.dart`, `moodle_assignment_discovery.dart`, `moodle_incremental_waves.dart`, `moodle_enrichment.dart`, `moodle_sync_cache.dart`), `lib/core/diff/diff_engine.dart`, `lib/state/auth_notifier.dart`, `lib/state/sync_notifier.dart`

---

## UC-05.1 — Connect University Moodle Account & Validate Token (`P0`)
- **Actors:** Student (Primary), Moodle LMS (Secondary)
- **Trigger / Entry Points:** Onboarding Step 2 (`UC-01.1`) or Settings → Sources → **Connect Moodle**.
- **Inputs & Validation:**
  - `baseUrl`: required; trims whitespace, query strings/fragments, trailing slashes, and pasted Moodle sub-pages (`/my`, `/login/...`, `/course/...`, `/mod/...`, `/grade/...`, `/user/...`, `/calendar/...`, `/webservice/...`, `/index.php`) while preserving subdirectory installs (e.g., `/moodle` or `/my-moodle`); prepends `https://` if scheme omitted (allows `http://` only for `localhost` / private LAN).
  - Password login: non-empty `username` and `password` (masked with an accessible reveal toggle).
  - Security Key (SSO) login: required non-empty Moodle mobile webservice security key (masked with an accessible reveal toggle).
- **Main Success Scenario:**
  1. Student enters Moodle URL and credentials (or Security Key), with local pre-flight field validation before network requests.
  2. System exchanges password via `/login/token.php` (when using password login) and validates via `core_webservice_get_site_info` (15s timeout, token sent in POST body — never logged in debug output or URL query strings where avoidable).
  3. On valid JSON response, System writes `token` exclusively to OS `SecureStore` (`flutter_secure_storage`), saves non-secret `moodleUrl`, `moodleSiteName`, and `moodleUserId` in SQLite `kv`, and clears `kv['moodle_sync_cache']` so reconnects/account switches start with fresh delta watermarks and broken-gradebook probes. If connecting a different Moodle site or user account, clears prior `moodle_baseline_done` so the new account runs a zero-noise baseline sync.
  4. Immediately queues a **non-blocking** background Baseline Sync (`UC-05.3`) and reports honest status (`"Connected to <site>. Syncing in the background…"`) without blocking UI navigation.
- **Exception / Failure Paths:**
  - **E1 (Moodle rejects credentials or security key):** Renders a plain-language inline error banner at the top of the Moodle form card (both in Onboarding Step 2 and Settings, including mobile subpages) with zero raw exception prefixes (`"Incorrect username or password. Check your Moodle login and try again."` / `"Moodle rejected this security key. Generate a fresh key under Moodle Preferences → Security keys."`), highlights the credential inputs, clears automatically on edit, and does not save invalid tokens.
  - **E2 (Server returns HTML login/SSO/captive portal instead of JSON):** Detects non-JSON content-type/body; reports `"Moodle returned a web page instead of course data. Check your Moodle web address, or sign into university Wi-Fi or VPN."`
  - **E3 (TLS certificate error or network timeout):** Reports exact actionable cause inline without stack traces; never wipes existing local courses.
- **Postconditions & Invariants:** Token exists **only** in OS `SecureStore`, never in SQLite, backups, logs, or widget state.
- **Verification:** `test/connectors/moodle_auth_and_errors_test.dart`.

---

## UC-05.2 — Disconnect Moodle Safely (Keep vs Clear Cached Data) (`P0`)
- **Actors:** Student (Primary)
- **Trigger / Entry Points:** Settings → Sources → Moodle → **Disconnect**.
- **Main Success Scenario:**
  1. System opens confirmation dialog with two explicit choices:
     - **Keep synced courses, grades & history locally** (default, safe).
     - **Also remove Moodle-only items** (strictly preserves manual assessments, user overrides, and timetable slots!).
  2. Student confirms.
  3. System deletes Moodle token from OS `SecureStore`, clears `moodleConnected` state and `kv['moodle_sync_cache']`, cancels Moodle background sync participation, and applies the chosen data retention option atomically.
- **Postconditions & Invariants:** Token is zeroed/deleted from `SecureStore`; manual user data is never destroyed.
- **Verification:** `test/connectors/moodle_disconnect_test.dart`.

---

## UC-05.3 — Run First-Time Baseline Moodle Sync (Zero-Noise Guarantee) (`P0`)
- **Actors:** System (triggered by `UC-05.1`), Moodle LMS (Secondary)
- **Trigger / Entry Points:** First successful sync after connecting Moodle (`kv['moodleBaselineDone'] != 'true'`).
- **Main Success Scenario:**
  1. Executes full Moodle ingestion pipeline (`UC-05.4` steps 1–5) with `isBaseline = true`.
  2. Populates courses (auto-extracting clean subject name + code aliases), assignments, quizzes, grades, attendance, and recent forum posts into active `Semester`.
  3. `DiffEngine` strictly returns **0 `ChangeEvent`s** (`INV-06`) so onboarding never bombards the student with 40 historical grades/posts.
  4. Sets `kv['moodle_baseline_done'] = '1'` only once initial courses AND core discovery finish without transient errors (non-transient notes such as a disabled module or a course-level Moodle server gradebook bug still allow baseline completion cleanly, while transient discovery timeouts keep baseline pending so subsequent syncs never flood with historical diffs), and logs `SyncRun(status: succeeded | partialSuccess, changesEmitted: 0)`.
- **Verification:** `test/connectors/moodle_sync_pipeline_test.dart`.

---

## UC-05.4 — Run Incremental Moodle Sync (Assignments, Quizzes, Grades, Attendance & Forums) (`P0`)
- **Actors:** Student or OS Scheduler (Primary), Moodle LMS (Secondary)
- **Trigger / Entry Points:** Manual **Sync Now**, `Ctrl+R`, tray Sync, or Background Sync (`UC-10.1`).
- **Preconditions:** Moodle connected, token present in `SecureStore`, single-flight sync lock acquired.
- **Main Success Scenario:**
  1. Opens `SyncRun(source: 'moodle', status: running, startedAtIso)`.
  2. Fetches enrolled courses (`core_enrol_get_users_courses`), skipping any course in `ignored_moodle_courses` (`UC-02.3`). Extracts **all** distinct cross-listed course codes as aliases (matching existing timetable courses registered under any alias), cleans code prefixes/parenthetical code lists into Subject-Names-First display names for new courses, and respects `nameOverridden` (`UC-02.2`).
  3. Fetches in bounded concurrency (up to 8 concurrent requests with cooperative `CancelToken` abort and 1 bounded transient retry on read-only discovery calls), tolerating PHP empty-array `[]` JSON responses safely, and uses a non-secret delta watermark cache persisted in SQLite `kv['moodle_sync_cache']` (timestamps, IDs, discussion counts, and 24h-TTL broken-gradebook course IDs — never tokens or credentials):
     - **Wave 1 (Discovery + Gradebooks):** Batched `mod_assign_get_assignments` for healthy courses (`courseids[0..N]`) with automatic per-course isolation fallback if the batch throws a server error/timeout (and excluding courses with an active 24h broken-gradebook TTL on background syncs), `mod_quiz_get_quizzes_by_courses`, `mod_forum_get_forums_by_courses`, and per-course `gradereport_user_get_grade_items` (skipping courses with an active 24h broken-gradebook TTL on background syncs, matching `userid`, supporting locale comma decimals and non-zero `grademin`, skipping `course`/`category` totals, `gradeishidden` / `dropped` rows, and orphaned deleted-module ghosts without scores/feedback).
     - **Gradebook-First Pre-Enrichment:** Applies `wave1.grades` (`rawScore`, `maxScore`, `feedback`, and `graded` promotion) to discovered assignments and quizzes *before* Wave 2 so already-graded items short-circuit redundant submission-status and quiz-attempt RPCs.
     - **Wave 2 (Incremental Enrichment + Delta Forums):**
       - Per-assignment submission statuses (`mod_assign_get_submission_status`) pruned to undated, upcoming, or due within the last 60 days, short-circuiting assignments already graded in `wave1.grades`, assignments previously `graded` whose `timemodified` + `duedate` + `cutoffdate` watermarks are unchanged (preserving any cached `extensionduedate` cleanly), and any course flagged with a Moodle server-side gradebook bug (`ConnectorErrorKind.serverError`). Reads individual `submission` and group `teamsubmission`, plus `extensionduedate` with honest extension `provenanceNote` and stale-cutoff cleanup.
       - Per-quiz user attempts (`mod_quiz_get_user_attempts`, pruned to undated/upcoming/last 60 days) short-circuiting quizzes already graded in `wave1.grades`, previously `graded` with unchanged `timemodified`, or closed > 14 days ago with `submitted` status and unchanged `timemodified`; maps finished/in-progress/unattempted quizzes honestly (`graded` / `submitted` / `draft` / `notSubmitted`).
       - Recent forum discussions (`mod_forum_get_forum_discussions`, falling back to `created` when `timemodified` is absent, keeping full cleaned text for announcement parsing), skipping the RPC and reusing cached `ForumPost`s whenever `timemodified` and `numdiscussions` are unchanged and all cached post IDs exist locally.
  4. Normalizes timestamps and types honestly: Moodle `duedate == 0` or `cutoffdate == 0` maps strictly to `null` (`INV-01`, never `1970-01-01`). Multi-day open-window quizzes do not combine `timeopen` hour onto `timeclose` date. Portfolio / E-Portfolio upload slots classify as `assignment` (not `onlineQuiz`) and `"Final Lab"` / `"Final Project"` do not misclassify as `finalExam`. Course code extraction ignores semester/room words (`FALL 2026`, `ROOM 204`) and never hijacks an existing course owned by a different `moodleId`.
  5. Feeds full-text forum posts through Announcement Parser (`UC-08.1`) with forum discussion URLs preserved, deduplicating against authoritative Moodle assignments and quizzes in the same course so text announcements for an already-synced Moodle quiz/assignment never emit duplicate cards.
  6. Feeds all incoming Moodle assessments + parsed forum assessments through `ReconciliationEngine` (`UC-08.3`) so `AssessmentOverride` and `dismissed` flags are preserved and multi-source evidence merges cleanly.
  7. Runs `DiffEngine` against previous SQLite snapshot to emit honest `ChangeEvent`s (`gradeAdded`, `gradeChanged`, `attendanceChanged`, `assignmentAdded`, `deadlineExtended`, `submissionChanged`, `forumPost`).
  8. Commits snapshot + diffs + `SyncRun(status: succeeded)` atomically in SQLite; refreshes Reminders (`UC-09.3`), Grouped Alerts (`UC-09.5`), Tray (`UC-10.3`), and Android Widget (`UC-10.5`).
- **Postconditions & Invariants:** Running two identical syncs back-to-back emits **0** duplicate `ChangeEvent`s (strict idempotency).
- **Verification:** `test/connectors/moodle_sync_pipeline_test.dart`.

---

## UC-05.5 — Recover Cleanly from Expired Moodle Token (`AuthExpired`) (`P0`)
- **Actors:** System (Primary), Student (Recovery)
- **Trigger / Entry Points:** Any Moodle endpoint returns `invalidtoken` / `expiredtoken` / `tokennotfound` / `invalidlogin` / `requireloginerror` or HTTP 401 during foreground or background sync. (Non-auth HTTP 403 WAF/module blocks are treated as transient without locking out automatic sync.)
- **Main Success Scenario:**
  1. System immediately aborts remaining Moodle sub-calls for this run (avoiding university account lockouts) and logs `SyncRun(status: authExpired)` with `ChangeKind.authExpired` (never `ChangeKind.sourceConflict`).
  2. Pauses automatic background Moodle sync until Student reconnects.
  3. Leaves 100% of locally cached courses, grades, assessments, and schedule untouched.
  4. Shows a persistent, calm inline banner on Radar & Settings: `"Moodle session expired — Reconnect to resume syncing."`
  5. Sends at most **1** Sync Health OS notification per expiry incident (deduplicated until resolved).
  6. When Student enters a fresh token in Settings, validates (`UC-05.1`), clears the banner, and resumes incremental sync cleanly.
- **Verification:** `test/state/sync_recovery_test.dart`.

---

## UC-05.6 — Handle Partial Module Restriction, Offline State & Transient Errors (`P0`)
- **Actors:** System (Primary)
- **Trigger / Entry Points:** Individual Moodle API capability disabled by university IT (`accessexception` on `mod_quiz` or `gradereport`), single course timeout, HTTP 5xx, or offline device.
- **Main Success Scenario:**
  1. **Offline:** Immediately records `SyncRun(status: skippedOffline)` with zero scary error banners and zero battery waste.
  2. **Partial module disabled or course-level Moodle server PHP bug (e.g., university blocks `mod_quiz_get_quizzes_by_courses`, or Moodle 5.0 throws `Error: Attempt to modify property "grade_item" on bool` on one course):** Catches module/course errors without failing other courses, short-circuits remaining doomed submission-status requests for a broken-gradebook course, preserves cached submission statuses, emits a single deduplicated plain-language note in `SyncRun(status: partialSuccess)` (zero raw PHP stack/exception spam), and does **not** escalate transient exponential backoff for non-transient disabled-module or server-bug notes.
  3. **Transient 5xx / Timeout:** Records `SyncRun(status: failedTransient)`, preserves all cached data, and schedules bounded exponential backoff (5m → 15m → 60m cap) for background sync.
- **Verification:** `test/connectors/moodle_partial_failure_test.dart`, `test/state/sync_recovery_test.dart`.
